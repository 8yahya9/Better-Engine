import Foundation
import AppKit
import AVFoundation
import CoreGraphics

/// Parses a Wallpaper Engine `scene.pkg` (`PKGV00xx`) archive, reads `scene.json` + `models/*.json`
/// + `materials/*.json` + `particles/*.json`, decodes every visible `.tex` layer, painted effect mask,
/// flow map, and particle sprite at native resolution, and preserves authentic transforms, blend modes,
/// masked shader effects, and particle physics.
enum SteamSceneParser {
    static let currentParserVersion: Int = 4

    struct ParsedSteamScene {
        let orthoWidth: Double
        let orthoHeight: Double
        let clearColorHex: String
        let layers: [SceneLayer]
        let particleEmitters: [SteamParticleEmitter]
        let embeddedVideoURL: URL?
        let compositeThumbnailPath: String?
        let hasCameraParallax: Bool
        let parallaxAmount: Double
    }

    private struct PkgEntry {
        let name: String
        let lowerName: String
        let offset: Int
        let size: Int
    }

    static func parseScenePackage(pkgURL: URL, destDir: URL) -> ParsedSteamScene? {
        guard let pkgData = try? Data(contentsOf: pkgURL), pkgData.count > 16 else { return nil }

        // 1. Parse PKGV index table
        guard let (entriesByLower, dataStart) = parsePKGVIndex(pkgData) else { return nil }

        func readEntry(_ path: String) -> Data? {
            let norm = path.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard let e = entriesByLower[norm] else { return nil }
            let start = dataStart + e.offset
            let end = start + e.size
            guard start >= dataStart, end <= pkgData.count, e.size > 0 else { return nil }
            return pkgData.subdata(in: start..<end)
        }

        func readJSON(_ path: String) -> [String: Any]? {
            guard let d = readEntry(path) else { return nil }
            return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
        }

        // Clean destination dir so stale extractions don't linger
        let fm = FileManager.default
        try? fm.removeItem(at: destDir)
        try? fm.createDirectory(at: destDir, withIntermediateDirectories: true)

        // 2. Check if there's a standalone .mp4/.webm inside scene.pkg
        for (_, entry) in entriesByLower {
            let ext = URL(fileURLWithPath: entry.name).pathExtension.lowercased()
            if (ext == "mp4" || ext == "webm"), entry.size > 32_768, let blob = readEntry(entry.name) {
                let out = destDir.appendingPathComponent(URL(fileURLWithPath: entry.name).lastPathComponent.replacingOccurrences(of: "'", with: ""))
                if (try? blob.write(to: out)) != nil {
                    return ParsedSteamScene(orthoWidth: 1920, orthoHeight: 1080, clearColorHex: "#000000", layers: [], particleEmitters: [], embeddedVideoURL: out, compositeThumbnailPath: nil, hasCameraParallax: false, parallaxAmount: 0)
                }
            }
        }

        // 3. Parse scene.json
        guard let sceneJSON = readJSON("scene.json"),
              let rawObjects = sceneJSON["objects"] as? [[String: Any]] else {
            return nil
        }

        let general = sceneJSON["general"] as? [String: Any] ?? [:]
        let ortho = general["orthogonalprojection"] as? [String: Any] ?? [:]
        let orthoW = max(100.0, doubleVal(ortho["width"]) ?? 1920.0)
        let orthoH = max(100.0, doubleVal(ortho["height"]) ?? 1080.0)
        let clearVec = vec3Val(general["clearcolor"]) ?? (0.0, 0.0, 0.0)
        let clearHex = rgbToHex(clearVec.0, clearVec.1, clearVec.2)

        // Detect whether this Steam Scene natively enables camera mouse parallax!
        let cameraParallaxEnabled = (boolVal(general["cameraparallax"]) == true)
        let mouseInfluence = doubleVal(general["cameraparallaxmouseinfluence"]) ?? 1.0
        let rawParallaxAmt = doubleVal(general["cameraparallaxamount"]) ?? 0.5
        let hasMouseParallax = cameraParallaxEnabled && mouseInfluence > 0.01 && rawParallaxAmt > 0.01
        let computedParallaxPx = max(8.0, min(48.0, rawParallaxAmt * mouseInfluence * 32.0))

        // Index objects by id for parent transform lookups
        var objectsByID: [Int: [String: Any]] = [:]
        for obj in rawObjects {
            if let id = intVal(obj["id"]) {
                objectsByID[id] = obj
            }
        }

        // Shared decoded texture cache (layer textures, painted effect masks, flow maps, particle sprites)
        var decodedCache: [String: SteamTexDecoder.DecodedAsset] = [:]
        func decodeTexByName(_ rawName: String, prefix: String, opaqueMask: Bool = false) -> SteamTexDecoder.DecodedAsset? {
            guard let resolvedKey = resolveTexEntryKey(rawName, entriesByLower: entriesByLower) else {
                return nil
            }
            let cacheKey = opaqueMask ? "mask::\(resolvedKey)" : resolvedKey
            if let cached = decodedCache[cacheKey] {
                return cached
            }
            guard let texBlob = readEntry(resolvedKey) else { return nil }
            let cleanBase = URL(fileURLWithPath: resolvedKey).deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: "'", with: "")
                .replacingOccurrences(of: " ", with: "_")
            let safeBase = "\(prefix)_\(cleanBase)"
            guard let asset = SteamTexDecoder.decode(data: texBlob, baseName: safeBase, destDir: destDir, opaqueMask: opaqueMask) else {
                return nil
            }
            decodedCache[cacheKey] = asset
            return asset
        }

        var sceneLayers: [SceneLayer] = []
        var particleEmitters: [SteamParticleEmitter] = []
        var foundVideo: URL? = nil

        for (index, obj) in rawObjects.enumerated() {
            // Skip invisible objects (also check parent visibility)
            if !isObjectVisible(obj, objectsByID: objectsByID) { continue }

            // Parse authentic Wallpaper Engine particle emitter objects (`"particle": "particles/..."`)
            if let particlePath = obj["particle"] as? String, !particlePath.isEmpty {
                if particleEmitters.count < 4,
                   let emitter = parseSteamParticleObject(
                    obj: obj,
                    index: index,
                    zOrder: sceneLayers.count,
                    objectsByID: objectsByID,
                    orthoW: orthoW,
                    orthoH: orthoH,
                    particlePath: particlePath,
                    readJSON: readJSON,
                    decodeTex: { name, prefix in decodeTexByName(name, prefix: prefix, opaqueMask: false) }
                   ) {
                    particleEmitters.append(emitter)
                }
                continue
            }

            // Only process image/layer objects for visual layers
            guard let modelPath = obj["image"] as? String, !modelPath.isEmpty else { continue }
            let layerName = (obj["name"] as? String) ?? "Layer \(index)"
            let lowerLayerName = layerName.lowercased()

            // Skip internal compositing / fullscreen shader-only pass helpers
            if lowerLayerName.contains("audiobars") || lowerLayerName.contains("depthmap") { continue }

            // Skip green-screen chromakey layers cleanly so compressed green-screen videos never leave green boxes
            if let effects = obj["effects"] as? [[String: Any]] {
                let hasChromakey = effects.contains { eff in
                    if boolVal(eff["visible"]) == false { return false }
                    let f = ((eff["file"] as? String) ?? "").lowercased()
                    let n = ((eff["name"] as? String) ?? "").lowercased()
                    return f.contains("chromakey") || n.contains("chromakey") || f.contains("colorkey") || n.contains("chroma")
                }
                if hasChromakey { continue }
            }

            let alpha = doubleVal(obj["alpha"]) ?? 1.0
            if alpha <= 0.01 { continue }

            // Resolve model JSON -> material JSON -> texture path & blend mode
            let modelJSON = readJSON(modelPath)
            let materialPath = (modelJSON?["material"] as? String) ?? ""
            let matJSON = materialPath.isEmpty ? nil : readJSON(materialPath)
            let passes = (matJSON?["passes"] as? [[String: Any]]) ?? []
            let firstPass = passes.first

            // Check blending mode
            let rawBlend = ((firstPass?["blending"] as? String) ?? "translucent").lowercased()
            let cssBlend: String
            switch rawBlend {
            case "additive": cssBlend = "lighter"
            case "screen": cssBlend = "screen"
            case "multiply": cssBlend = "multiply"
            default: cssBlend = "normal"
            }

            // Find first texture reference across material passes (handling nulls in JSON arrays safely)
            var texName: String? = nil
            for pass in passes {
                if let rawTexArr = pass["textures"] as? [Any] {
                    if let firstTex = rawTexArr.compactMap({ $0 as? String }).first(where: { !$0.isEmpty }) {
                        texName = firstTex
                        break
                    }
                }
            }

            // Skip fullscreen post-process / shader-canvas solidlayers (e.g., white solidlayer used to host Windows HLSL effects!)
            if texName == nil {
                let isSolid = (boolVal(obj["solid"]) == true || modelPath.lowercased().contains("solidlayer"))
                let hasEffects = ((obj["effects"] as? [[String: Any]])?.isEmpty == false)
                let cVec = vec3Val(obj["color"]) ?? (1.0, 1.0, 1.0)
                let isPureWhite = (cVec.0 > 0.96 && cVec.1 > 0.96 && cVec.2 > 0.96)
                // Only keep a solidlayer if it's the very first backdrop, has NO HLSL shader effects, and is NOT pure white
                if isSolid && sceneLayers.isEmpty && !hasEffects && !isPureWhite {
                    let solidPath = destDir.appendingPathComponent("solid_\(index).png")
                    if writeSolidColorPNG(r: cVec.0, g: cVec.1, b: cVec.2, to: solidPath) {
                        let layer = buildLayer(
                            obj: obj, index: index, objectsByID: objectsByID, modelJSON: modelJSON,
                            imagePath: solidPath.path, decodedW: orthoW, decodedH: orthoH,
                            orthoW: orthoW, orthoH: orthoH, alpha: alpha, blendMode: cssBlend,
                            pixelated: false, isVideo: false, layerName: layerName,
                            effects: []
                        )
                        sceneLayers.append(layer)
                    }
                }
                continue
            }

            guard let decoded = decodeTexByName(texName!, prefix: "tex_\(index)") else {
                continue
            }

            let isMp4Video = decoded.isVideo && decoded.outputURL.pathExtension.lowercased() == "mp4"
            if isMp4Video {
                foundVideo = decoded.outputURL
            }

            // Parse authentic per-layer effects + decode their real painted masks & flow maps!
            let parsedEffects = parseLayerEffects(
                obj: obj,
                layerIndex: index,
                decodeTex: { name, prefix in decodeTexByName(name, prefix: prefix, opaqueMask: true) }
            )

            let layer = buildLayer(
                obj: obj,
                index: index,
                objectsByID: objectsByID,
                modelJSON: modelJSON,
                imagePath: decoded.outputURL.path,
                decodedW: Double(decoded.width),
                decodedH: Double(decoded.height),
                orthoW: orthoW,
                orthoH: orthoH,
                alpha: alpha,
                blendMode: cssBlend,
                pixelated: decoded.isPixelArt,
                isVideo: isMp4Video,
                layerName: layerName,
                effects: parsedEffects
            )
            sceneLayers.append(layer)
        }

        // If the ONLY meaningful content is a single embedded MP4 video (with no effects/particles), play natively as Video
        if let vid = foundVideo, sceneLayers.count <= 1, particleEmitters.isEmpty, (sceneLayers.first?.effects?.isEmpty ?? true) {
            return ParsedSteamScene(orthoWidth: orthoW, orthoHeight: orthoH, clearColorHex: clearHex, layers: [], particleEmitters: [], embeddedVideoURL: vid, compositeThumbnailPath: nil, hasCameraParallax: false, parallaxAmount: 0)
        }

        if sceneLayers.isEmpty {
            return nil
        }

        // 4. Render crisp composite preview thumbnail of all layers combined!
        let thumbPath = destDir.appendingPathComponent("composite_thumb.png").path
        let renderedThumb = renderCompositeThumbnail(
            layers: sceneLayers,
            orthoW: orthoW,
            orthoH: orthoH,
            clearColor: clearVec,
            to: thumbPath
        )

        return ParsedSteamScene(
            orthoWidth: orthoW,
            orthoHeight: orthoH,
            clearColorHex: clearHex,
            layers: sceneLayers,
            particleEmitters: particleEmitters,
            embeddedVideoURL: foundVideo,
            compositeThumbnailPath: renderedThumb ? thumbPath : nil,
            hasCameraParallax: hasMouseParallax,
            parallaxAmount: hasMouseParallax ? computedParallaxPx : 16.0
        )
    }

    // MARK: - Authentic Per-Layer Masked Shader Effect Parser

    private static func parseLayerEffects(
        obj: [String: Any],
        layerIndex: Int,
        decodeTex: (String, String) -> SteamTexDecoder.DecodedAsset?
    ) -> [SceneLayerEffect] {
        guard let rawEffects = obj["effects"] as? [[String: Any]] else { return [] }
        var result: [SceneLayerEffect] = []

        for (effIdx, eff) in rawEffects.enumerated() {
            if boolVal(eff["visible"]) == false { continue }
            let eFile = ((eff["file"] as? String) ?? "").lowercased()
            let eName = ((eff["name"] as? String) ?? "").lowercased()

            // Identify authentic Wallpaper Engine effect strictly from its effect file/type
            let kind: String
            if eFile.contains("/shake/") || eFile.hasSuffix("shake.json") || eName == "shake" {
                kind = "shake"
            } else if eFile.contains("/foliagesway/") || eFile.contains("foliage") || eName == "foliage sway" {
                kind = "foliagesway"
            } else if eFile.contains("/waterwaves/") || eName == "water waves" {
                kind = "waterwaves"
            } else if eFile.contains("/waterripple/") || eName == "water ripple" {
                kind = "waterripple"
            } else if eFile.contains("/waterflow/") || eName == "water flow" {
                kind = "waterflow"
            } else if eFile.contains("/scroll/") || eName == "scroll" {
                kind = "scroll"
            } else if eFile.contains("/pulse/") || eFile.contains("/twinkle/") || eName == "pulse" || eName == "twinkle" {
                kind = "pulse"
            } else if eFile.contains("/spin/") || eName == "spin" {
                kind = "spin"
            } else {
                // Unknown or Windows-only custom HLSL shader -> skip cleanly rather than corrupting the layer!
                continue
            }

            // Merge shader uniforms & find ONLY genuine painted mask (`masks/...`) and flowmap textures
            var consts: [String: Any] = [:]
            var maskTexName: String? = nil
            var flowTexName: String? = nil

            if let passes = eff["passes"] as? [[String: Any]] {
                for pass in passes {
                    if let c = pass["constantshadervalues"] as? [String: Any] {
                        for (k, v) in c {
                            consts[k.lowercased()] = v
                        }
                    }
                    if let rawTex = pass["textures"] as? [Any] {
                        for slotIdx in 1..<rawTex.count {
                            guard let tStr = rawTex[slotIdx] as? String, !tStr.isEmpty else { continue }
                            let tl = tStr.lowercased()
                            if tl.contains("flow") {
                                if flowTexName == nil { flowTexName = tStr }
                            } else if tl.contains("masks/") || tl.contains("_mask") {
                                if maskTexName == nil { maskTexName = tStr }
                            }
                        }
                    }
                }
            }

            // Decode painted mask texture (`masks/...`) and optional flow map
            var maskPath: String? = nil
            if let mName = maskTexName {
                maskPath = decodeTex(mName, "mask_\(layerIndex)_\(effIdx)")?.outputURL.path
            }

            // Require a genuine decoded painted mask for displacement/pulse effects so they NEVER warp or flash the whole wallpaper!
            let requiresMask = (kind == "shake" || kind == "foliagesway" || kind == "waterwaves" || kind == "waterripple" || kind == "waterflow" || kind == "pulse")
            if requiresMask && maskPath == nil {
                continue
            }

            var flowMapPath: String? = nil
            if let fName = flowTexName {
                flowMapPath = decodeTex(fName, "flow_\(layerIndex)_\(effIdx)")?.outputURL.path
            }
            if kind == "waterflow" && flowMapPath == nil {
                continue
            }

            var fx = SceneLayerEffect(kind: kind, maskPath: maskPath, flowMapPath: flowMapPath)

            switch kind {
            case "shake":
                fx.speed = doubleVal(consts["speed"]) ?? 1.0
                fx.strength = doubleVal(consts["strength"]) ?? doubleVal(consts["amount"]) ?? doubleVal(consts["power"]) ?? 0.12
                fx.timeOffset = doubleVal(consts["timeoffset"]) ?? 0.0
                fx.noiseSpeed = doubleVal(consts["noisespeed"]) ?? 1.0
                if let b = vec2Val(consts["bounds"]) {
                    fx.boundsMin = b.0
                    fx.boundsMax = b.1
                }
                if let dirVec = vec2Val(consts["direction"]) {
                    fx.direction = atan2(-dirVec.1, dirVec.0)
                } else if let dirAngle = doubleVal(consts["direction"]) {
                    fx.direction = dirAngle
                }

            case "foliagesway":
                fx.speed = doubleVal(consts["speed"]) ?? 1.2
                fx.strength = doubleVal(consts["strength"]) ?? doubleVal(consts["amount"]) ?? doubleVal(consts["power"]) ?? 0.16
                fx.scale = doubleVal(consts["scale"]) ?? doubleVal(consts["frequency"]) ?? 1.0
                fx.timeOffset = doubleVal(consts["phase"]) ?? doubleVal(consts["timeoffset"]) ?? 0.0
                if let dirAngle = doubleVal(consts["direction"]) {
                    fx.direction = dirAngle
                }

            case "waterwaves":
                fx.speed = doubleVal(consts["speed"]) ?? 2.0
                fx.scale = doubleVal(consts["scale"]) ?? 20.0
                fx.strength = doubleVal(consts["strength"]) ?? doubleVal(consts["amount"]) ?? 0.08
                fx.direction = doubleVal(consts["direction"]) ?? 0.0

            case "waterripple":
                fx.speed = doubleVal(consts["speed"]) ?? 1.6
                fx.scale = doubleVal(consts["scale"]) ?? 12.0
                fx.strength = doubleVal(consts["strength"]) ?? doubleVal(consts["amount"]) ?? 0.06
                fx.scrollX = doubleVal(consts["scrollspeed"]) ?? 0.25

            case "waterflow":
                fx.speed = doubleVal(consts["speed"]) ?? 0.6
                fx.strength = doubleVal(consts["strength"]) ?? doubleVal(consts["amount"]) ?? 0.45
                fx.scale = doubleVal(consts["scale"]) ?? 1.0

            case "scroll":
                if let spd = vec2Val(consts["speed"]) ?? vec2Val(consts["scrollspeed"]) {
                    fx.scrollX = spd.0
                    fx.scrollY = -spd.1 // Flip Y from WE Y-up to WebGL Y-down UV
                } else {
                    fx.scrollX = doubleVal(consts["speed"]) ?? 0.05
                    fx.scrollY = 0.0
                }

            case "pulse":
                fx.speed = doubleVal(consts["speed"]) ?? 2.0
                fx.strength = doubleVal(consts["amount"]) ?? doubleVal(consts["strength"]) ?? doubleVal(consts["power"]) ?? 0.6
                fx.timeOffset = doubleVal(consts["timeoffset"]) ?? 0.0
                if let b = vec2Val(consts["bounds"]) {
                    fx.boundsMin = b.0
                    fx.boundsMax = b.1
                }
                if let c = normalizedRGB(consts["tint"] ?? consts["color"]) {
                    fx.colorHex = rgbToHex(c.0, c.1, c.2)
                }

            case "godrays":
                fx.speed = doubleVal(consts["speed"]) ?? doubleVal(consts["noisespeed"]) ?? 0.6
                fx.strength = doubleVal(consts["intensity"]) ?? doubleVal(consts["strength"]) ?? 0.55
                fx.scale = doubleVal(consts["raylength"]) ?? doubleVal(consts["scale"]) ?? 0.6
                if let ctr = vec2Val(consts["center"]) {
                    fx.centerX = ctr.0
                    fx.centerY = 1.0 - ctr.1
                }
                if let c = normalizedRGB(consts["color"]) {
                    fx.colorHex = rgbToHex(c.0, c.1, c.2)
                }

            case "spin":
                fx.speed = doubleVal(consts["speed"]) ?? 0.5
                if let ctr = vec2Val(consts["center"]) {
                    fx.centerX = ctr.0
                    fx.centerY = 1.0 - ctr.1
                }

            case "chromakey":
                if let c = normalizedRGB(consts["keycolor"] ?? consts["color"]) {
                    fx.colorHex = rgbToHex(c.0, c.1, c.2)
                } else {
                    fx.colorHex = "#00ff00"
                }
                fx.strength = doubleVal(consts["tolerance"]) ?? doubleVal(consts["threshold"]) ?? 0.34
                fx.scale = doubleVal(consts["smoothness"]) ?? doubleVal(consts["feather"]) ?? 0.14

            case "tint":
                if let c = normalizedRGB(consts["color"]) {
                    fx.colorHex = rgbToHex(c.0, c.1, c.2)
                }
                fx.strength = doubleVal(consts["alpha"]) ?? doubleVal(consts["strength"]) ?? 0.5

            case "blur":
                fx.strength = doubleVal(consts["scale"]) ?? doubleVal(consts["amount"]) ?? doubleVal(consts["strength"]) ?? 0.3

            default:
                break
            }

            result.append(fx)
        }
        return result
    }

    // MARK: - Authentic Wallpaper Engine Particle System Parser

    private static func parseSteamParticleObject(
        obj: [String: Any],
        index: Int,
        zOrder: Int,
        objectsByID: [Int: [String: Any]],
        orthoW: Double,
        orthoH: Double,
        particlePath: String,
        readJSON: (String) -> [String: Any]?,
        decodeTex: (String, String) -> SteamTexDecoder.DecodedAsset?
    ) -> SteamParticleEmitter? {
        let objName = (obj["name"] as? String) ?? "Particles \(index)"
        let combinedLower = "\(objName) \(particlePath)".lowercased()

        // Skip mouse cursor trails (these are meant to spawn only at the live cursor, not statically)
        if combinedLower.contains("cursor") || combinedLower.contains("mouse_trail") || combinedLower.contains("mousetrail") {
            return nil
        }

        let (worldX, worldY, worldScaleX, worldScaleY, _) = resolveWorldTransform(obj, objectsByID: objectsByID)
        let normOriginX = worldX / orthoW
        let normOriginY = 1.0 - (worldY / orthoH)
        let pDepth = vec2Val(obj["parallaxDepth"]) ?? (1.0, 1.0)
        let overrides = obj["instanceoverride"] as? [String: Any] ?? [:]

        let countMul = max(0.1, min(3.0, doubleVal(overrides["count"]) ?? 1.0))
        let rateMul = max(0.05, min(4.0, doubleVal(overrides["rate"]) ?? 1.0))
        let lifeMul = max(0.15, min(4.0, doubleVal(overrides["lifetime"]) ?? 1.0))
        let sizeMul = max(0.15, min(3.0, doubleVal(overrides["size"]) ?? 1.0))
        let speedMul = max(0.1, min(4.0, doubleVal(overrides["speed"]) ?? 1.0))
        let objAlpha = doubleVal(obj["alpha"]) ?? 1.0
        let alphaMul = max(0.0, min(1.5, (doubleVal(overrides["alpha"]) ?? 1.0) * objAlpha))
        let overrideColor = normalizedRGB(overrides["colorn"] ?? overrides["color"] ?? obj["color"])

        if alphaMul <= 0.02 { return nil }

        // Skip giant volumetric haze/fog/cloud/flare/lens/smoke emitters that rely on Windows HDR shaders/stock textures
        let blobKeywords = ["fog", "cloud", "mist", "smoke", "steam", "haze", "flare", "lens", "sun", "ray", "bokeh", "halo", "aura", "dust_cloud", "nebula"]
        let looksLikeVolumetricBlob = blobKeywords.contains { combinedLower.contains($0) }

        guard let pJSON = readJSON(particlePath) else {
            if looksLikeVolumetricBlob { return nil }
            // Particle file references a Windows built-in stock preset outside scene.pkg:
            // Only honor unambiguous crisp weather/nature presets — NEVER invent blobs!
            return buildKnownStockParticleEmitter(
                name: objName,
                particlePath: particlePath,
                originX: normOriginX,
                originY: normOriginY,
                scaleX: abs(worldScaleX),
                scaleY: abs(worldScaleY),
                parallaxX: pDepth.0,
                parallaxY: pDepth.1,
                countMul: countMul,
                sizeMul: sizeMul,
                speedMul: speedMul,
                alphaMul: alphaMul,
                overrideColor: overrideColor,
                zOrder: zOrder
            )
        }

        // Skip cursor-only / controlpoint-locked / ribbon-trail / animated-spritesheet emitters
        if let flags = intVal(pJSON["flags"]), (flags & 1) != 0, combinedLower.contains("trail") {
            return nil
        }
        if let renderers = pJSON["renderer"] as? [[String: Any]] {
            let hasUnsupportedRenderer = renderers.contains { r in
                let rn = ((r["name"] as? String) ?? "").lowercased()
                return rn.contains("rope") || rn.contains("trail")
            }
            if hasUnsupportedRenderer { return nil }
        }
        if pJSON["animationmode"] != nil { return nil }

        var emitter = SteamParticleEmitter(
            name: objName,
            originX: normOriginX,
            originY: normOriginY,
            scaleX: abs(worldScaleX),
            scaleY: abs(worldScaleY),
            parallaxX: pDepth.0,
            parallaxY: pDepth.1,
            zOrder: zOrder
        )

        let rawMax = intVal(pJSON["maxcount"]) ?? 100
        if rawMax <= 0 { return nil }
        emitter.maxCount = max(1, min(220, Int(round(Double(rawMax) * countMul))))
        emitter.startTime = max(0.0, min(15.0, doubleVal(pJSON["starttime"]) ?? 4.0))

        // 1. Resolve Material -> real .tex particle sprite + blend mode
        let matPath = (pJSON["material"] as? String) ?? ""
        let matLower = matPath.lowercased()
        let matJSON = matPath.isEmpty ? nil : readJSON(matPath)
        let matPasses = (matJSON?["passes"] as? [[String: Any]]) ?? []
        var texHint = "\(matPath) \(objName)"
        if let firstPass = matPasses.first {
            // Skip spritesheet materials (multi-frame atlas grids look broken without UV frame slicing)
            if let combos = firstPass["combos"] as? [String: Any],
               let ss = intVal(combos["SPRITESHEET"]) ?? intVal(combos["spritesheet"]), ss > 0 {
                return nil
            }
            let rawBlend = ((firstPass["blending"] as? String) ?? "translucent").lowercased()
            switch rawBlend {
            case "additive": emitter.blendMode = "lighter"
            case "screen": emitter.blendMode = "screen"
            default: emitter.blendMode = "normal"
            }
            if let rawTex = firstPass["textures"] as? [Any],
               let texStr = rawTex.compactMap({ $0 as? String }).first(where: { !$0.isEmpty }) {
                texHint = "\(texStr) \(matPath) \(objName)"
                if let decodedSprite = decodeTex(texStr, "psprite_\(index)"), !decodedSprite.isVideo {
                    emitter.spritePath = decodedSprite.outputURL.path
                }
                emitter.spriteShape = inferFallbackSpriteShape(from: texHint)
            } else {
                emitter.spriteShape = inferFallbackSpriteShape(from: texHint)
            }
        } else {
            emitter.spriteShape = inferFallbackSpriteShape(from: texHint)
            if combinedLower.contains("ember") || combinedLower.contains("spark") || combinedLower.contains("fire") || combinedLower.contains("glow") {
                emitter.blendMode = "lighter"
            }
        }

        // If the sprite texture is missing (Windows stock asset) and this is a cloud/fog/flare/glow emitter, skip cleanly!
        let texLower = texHint.lowercased()
        if emitter.spritePath == nil && (looksLikeVolumetricBlob || blobKeywords.contains(where: { texLower.contains($0) || matLower.contains($0) })) {
            return nil
        }

        // 2. Parse Emitter array (`boxrandom` / `sphererandom`)
        if let emittersArr = pJSON["emitter"] as? [[String: Any]], let firstEm = emittersArr.first {
            let emName = ((firstEm["name"] as? String) ?? "").lowercased()
            emitter.isSphereEmitter = emName.contains("sphere")
            let rawRate = doubleVal(firstEm["rate"]) ?? 10.0
            let instant = doubleVal(firstEm["instantaneous"]) ?? 0.0
            if rawRate <= 0.001 && instant > 0 {
                emitter.rate = max(2.0, instant / 2.0)
            } else {
                emitter.rate = max(0.5, min(120.0, rawRate * rateMul))
            }

            if let emOrigin = vec3Val(firstEm["origin"]) {
                emitter.originX += (emOrigin.0 * worldScaleX) / orthoW
                emitter.originY -= (emOrigin.1 * worldScaleY) / orthoH
            }

            let dMin = vec3Val(firstEm["distancemin"]) ?? (0.0, 0.0, 0.0)
            let dMax = vec3Val(firstEm["distancemax"]) ?? (doubleVal(firstEm["distancemax"]) ?? 256.0, doubleVal(firstEm["distancemax"]) ?? 256.0, 0.0)
            let dirs = vec3Val(firstEm["directions"]) ?? (1.0, 1.0, 0.0)

            emitter.spawnMinX = abs(dMin.0 * dirs.0 * worldScaleX) / orthoW
            emitter.spawnMinY = abs(dMin.1 * dirs.1 * worldScaleY) / orthoH
            emitter.spawnMaxX = abs(dMax.0 * dirs.0 * worldScaleX) / orthoW
            emitter.spawnMaxY = abs(dMax.1 * dirs.1 * worldScaleY) / orthoH
        } else {
            emitter.rate = max(2.0, Double(emitter.maxCount) / 4.0) * rateMul
            emitter.spawnMaxX = 0.5
            emitter.spawnMaxY = 0.5
        }

        // 3. Parse Initializers
        var hasExplicitColor = false
        var hasExplicitAlpha = false
        var colorMin = (1.0, 1.0, 1.0)
        var colorMax = (1.0, 1.0, 1.0)
        let avgScale = max(0.25, min(2.0, (abs(worldScaleX) + abs(worldScaleY)) * 0.5))

        if let initializers = pJSON["initializer"] as? [[String: Any]] {
            for initObj in initializers {
                let iName = ((initObj["name"] as? String) ?? "").lowercased()
                switch iName {
                case "lifetimerandom":
                    let mn = doubleVal(initObj["min"]) ?? 2.0
                    let mx = doubleVal(initObj["max"]) ?? max(mn, 5.0)
                    emitter.lifeMin = max(0.25, mn * lifeMul)
                    emitter.lifeMax = max(emitter.lifeMin, mx * lifeMul)

                case "sizerandom":
                    // Do NOT multiply by large emitter worldScale (that blows up 15px snow into 250px blobs!)
                    let mn = doubleVal(initObj["min"]) ?? 8.0
                    let mx = doubleVal(initObj["max"]) ?? max(mn, 20.0)
                    emitter.sizeMin = max(1.5, mn * sizeMul)
                    emitter.sizeMax = max(emitter.sizeMin, mx * sizeMul)

                case "velocityrandom":
                    if let mn = vec3Val(initObj["min"]), let mx = vec3Val(initObj["max"]) {
                        // Flip Y from WE Y-up to canvas Y-down!
                        let vx1 = mn.0 * speedMul * avgScale
                        let vx2 = mx.0 * speedMul * avgScale
                        let vy1 = -mx.1 * speedMul * avgScale
                        let vy2 = -mn.1 * speedMul * avgScale
                        emitter.velMinX = min(vx1, vx2)
                        emitter.velMaxX = max(vx1, vx2)
                        emitter.velMinY = min(vy1, vy2)
                        emitter.velMaxY = max(vy1, vy2)
                    }

                case "turbulentvelocityrandom":
                    let spMin = doubleVal(initObj["speedmin"]) ?? 20.0
                    let spMax = doubleVal(initObj["speedmax"]) ?? 80.0
                    let fwd = vec3Val(initObj["forward"]) ?? (0.0, -1.0, 0.0)
                    let mag = max(0.001, hypot(fwd.0, fwd.1))
                    let nx = fwd.0 / mag
                    let ny = -fwd.1 / mag // Flip Y
                    let mid = (spMin + spMax) * 0.5 * speedMul * avgScale
                    let spread = max(15.0, (spMax - spMin) * 0.55 * speedMul * avgScale)
                    emitter.velMinX = nx * mid - spread
                    emitter.velMaxX = nx * mid + spread
                    emitter.velMinY = ny * mid - spread
                    emitter.velMaxY = ny * mid + spread

                case "alpharandom":
                    let mn = doubleVal(initObj["min"]) ?? 0.5
                    let mx = doubleVal(initObj["max"]) ?? 0.9
                    emitter.alphaMin = max(0.0, min(1.0, mn * alphaMul))
                    emitter.alphaMax = max(emitter.alphaMin, min(1.0, mx * alphaMul))
                    hasExplicitAlpha = true

                case "colorrandom":
                    if let mn = normalizedRGB(initObj["min"]), let mx = normalizedRGB(initObj["max"]) {
                        colorMin = mn
                        colorMax = mx
                        hasExplicitColor = true
                    }

                case "rotationrandom":
                    if let mn = vec3Val(initObj["min"]), let mx = vec3Val(initObj["max"]) {
                        emitter.rotMin = -mx.2
                        emitter.rotMax = -mn.2
                    }

                case "angularvelocityrandom":
                    if let mn = vec3Val(initObj["min"]), let mx = vec3Val(initObj["max"]) {
                        emitter.angVelMin = -mx.2 * speedMul
                        emitter.angVelMax = -mn.2 * speedMul
                    }

                default:
                    break
                }
            }
        }

        if !hasExplicitAlpha {
            emitter.alphaMin = max(0.0, min(1.0, 0.45 * alphaMul))
            emitter.alphaMax = max(emitter.alphaMin, min(1.0, 0.85 * alphaMul))
        }

        // Guard against giant untextured blobs (e.g. 200px+ fog/bokeh/flare particles missing their Windows texture)
        if emitter.spritePath == nil && emitter.sizeMax > 36.0 {
            return nil
        }
        if emitter.sizeMax > 85.0 {
            return nil
        }
        // Guard against dark/muddy opaque dots on light backgrounds when untextured
        if emitter.spritePath == nil && emitter.blendMode == "normal" {
            let minLum = min(colorMin.0 * 0.299 + colorMin.1 * 0.587 + colorMin.2 * 0.114,
                             colorMax.0 * 0.299 + colorMax.1 * 0.587 + colorMax.2 * 0.114)
            if minLum < 0.35 && emitter.spriteShape == "softCircle" {
                return nil
            }
        }

        // Apply color override (instanceoverride.colorn multiplies or tints the initializer color)
        if let ov = overrideColor {
            if hasExplicitColor {
                colorMin = (colorMin.0 * ov.0, colorMin.1 * ov.1, colorMin.2 * ov.2)
                colorMax = (colorMax.0 * ov.0, colorMax.1 * ov.1, colorMax.2 * ov.2)
            } else {
                colorMin = ov
                colorMax = ov
            }
        }
        emitter.colorMinHex = rgbToHex(colorMin.0, colorMin.1, colorMin.2)
        emitter.colorMaxHex = rgbToHex(colorMax.0, colorMax.1, colorMax.2)

        // 4. Parse Operators (physics, fade, turbulence, size change, oscillation)
        if let operators = pJSON["operator"] as? [[String: Any]] {
            for op in operators {
                let opName = ((op["name"] as? String) ?? "").lowercased()
                switch opName {
                case "movement":
                    if let g = vec3Val(op["gravity"]) {
                        emitter.gravityX = g.0 * speedMul * abs(worldScaleX)
                        emitter.gravityY = -g.1 * speedMul * abs(worldScaleY) // Flip Y!
                    }
                    emitter.drag = max(0.0, min(10.0, doubleVal(op["drag"]) ?? 0.0))

                case "alphafade":
                    emitter.fadeInTime = max(0.0, min(0.95, doubleVal(op["fadeintime"]) ?? 0.15))
                    emitter.fadeOutTime = max(emitter.fadeInTime, min(1.0, doubleVal(op["fadeouttime"]) ?? 0.85))

                case "sizechange":
                    emitter.sizeEndScale = max(0.05, min(4.0, doubleVal(op["endvalue"]) ?? 1.0))

                case "turbulence":
                    emitter.turbulenceScale = max(0.001, min(0.1, doubleVal(op["scale"]) ?? 0.008))
                    emitter.turbulenceSpeed = max(0.1, min(6.0, doubleVal(op["timescale"]) ?? 1.0)) * speedMul
                    emitter.turbulenceStrength = max(0.0, min(400.0, (doubleVal(op["speed"]) ?? 45.0) * speedMul * avgScale))

                case "oscillateposition":
                    let fMin = doubleVal(op["frequencymin"]) ?? 0.6
                    let fMax = doubleVal(op["frequencymax"]) ?? 1.4
                    let sMin = doubleVal(op["scalemin"]) ?? 10.0
                    let sMax = doubleVal(op["scalemax"]) ?? 25.0
                    emitter.oscillateFreq = ((fMin + fMax) * 0.5) * speedMul
                    emitter.oscillateScale = ((sMin + sMax) * 0.5) * avgScale

                default:
                    break
                }
            }
        }

        return emitter
    }

    private static func inferFallbackSpriteShape(from hint: String) -> String {
        let lower = hint.lowercased()
        if lower.contains("snow") || lower.contains("flake") { return "flake" }
        if lower.contains("petal") || lower.contains("sakura") || lower.contains("leaf") || lower.contains("leaves") { return "petal" }
        if lower.contains("rain") || lower.contains("streak") || lower.contains("drop") { return "streak" }
        if lower.contains("spark") || lower.contains("star") || lower.contains("ember") { return "spark" }
        return "softCircle"
    }

    private static func buildKnownStockParticleEmitter(
        name: String,
        particlePath: String,
        originX: Double,
        originY: Double,
        scaleX: Double,
        scaleY: Double,
        parallaxX: Double,
        parallaxY: Double,
        countMul: Double,
        sizeMul: Double,
        speedMul: Double,
        alphaMul: Double,
        overrideColor: (Double, Double, Double)?,
        zOrder: Int
    ) -> SteamParticleEmitter? {
        let lower = "\(name) \(particlePath)".lowercased()
        var em = SteamParticleEmitter(
            name: name,
            originX: originX,
            originY: originY,
            scaleX: scaleX,
            scaleY: scaleY,
            parallaxX: parallaxX,
            parallaxY: parallaxY,
            zOrder: zOrder
        )

        if lower.contains("snow") || lower.contains("blizzard") || lower.contains("flake") {
            em.spriteShape = "flake"
            em.blendMode = "normal"
            em.spawnMaxX = 0.58 * max(0.5, scaleX)
            em.spawnMaxY = 0.58 * max(0.5, scaleY)
            em.maxCount = max(20, min(220, Int(round(110.0 * countMul))))
            em.rate = 22.0 * countMul
            em.lifeMin = 5.0; em.lifeMax = 9.0
            em.sizeMin = 3.5 * sizeMul; em.sizeMax = 10.5 * sizeMul
            em.velMinX = -26.0 * speedMul; em.velMaxX = 26.0 * speedMul
            em.velMinY = 38.0 * speedMul; em.velMaxY = 95.0 * speedMul
            em.oscillateFreq = 1.2 * speedMul; em.oscillateScale = 22.0
            em.alphaMin = 0.35 * alphaMul; em.alphaMax = min(1.0, 0.85 * alphaMul)
            let c = overrideColor ?? (0.94, 0.97, 1.0)
            em.colorMinHex = rgbToHex(c.0, c.1, c.2)
            em.colorMaxHex = "#ffffff"
            return em
        } else if lower.contains("rain") || lower.contains("drizzle") {
            em.spriteShape = "streak"
            em.blendMode = "screen"
            em.spawnMaxX = 0.58 * max(0.5, scaleX)
            em.spawnMaxY = 0.55 * max(0.5, scaleY)
            em.maxCount = max(30, min(240, Int(round(130.0 * countMul))))
            em.rate = 75.0 * countMul
            em.lifeMin = 1.2; em.lifeMax = 2.2
            em.sizeMin = 14.0 * sizeMul; em.sizeMax = 26.0 * sizeMul
            em.velMinX = -45.0 * speedMul; em.velMaxX = -25.0 * speedMul
            em.velMinY = 480.0 * speedMul; em.velMaxY = 720.0 * speedMul
            em.alphaMin = 0.25 * alphaMul; em.alphaMax = min(1.0, 0.58 * alphaMul)
            let c = overrideColor ?? (0.76, 0.89, 1.0)
            em.colorMinHex = rgbToHex(c.0, c.1, c.2)
            em.colorMaxHex = "#e8f4ff"
            return em
        } else if lower.contains("sakura") || lower.contains("petal") || lower.contains("leaf") || lower.contains("leaves") {
            em.spriteShape = "petal"
            em.blendMode = "normal"
            em.spawnMaxX = 0.56 * max(0.5, scaleX)
            em.spawnMaxY = 0.55 * max(0.5, scaleY)
            em.maxCount = max(18, min(140, Int(round(65.0 * countMul))))
            em.rate = 12.0 * countMul
            em.lifeMin = 5.5; em.lifeMax = 10.0
            em.sizeMin = 8.0 * sizeMul; em.sizeMax = 16.0 * sizeMul
            em.velMinX = 25.0 * speedMul; em.velMaxX = 70.0 * speedMul
            em.velMinY = 35.0 * speedMul; em.velMaxY = 85.0 * speedMul
            em.rotMin = -3.14; em.rotMax = 3.14
            em.angVelMin = -1.6; em.angVelMax = 1.6
            em.oscillateFreq = 1.4 * speedMul; em.oscillateScale = 28.0
            em.alphaMin = 0.55 * alphaMul; em.alphaMax = min(1.0, 0.92 * alphaMul)
            let defaultCol = (lower.contains("leaf") || lower.contains("autumn")) ? (0.94, 0.56, 0.14) : (0.98, 0.78, 0.88)
            let c = overrideColor ?? defaultCol
            em.colorMinHex = rgbToHex(c.0, c.1, c.2)
            em.colorMaxHex = rgbToHex(min(1, c.0 + 0.08), min(1, c.1 + 0.08), min(1, c.2 + 0.08))
            return em
        } else if lower.contains("ember") || lower.contains("spark") || lower.contains("fire") {
            em.spriteShape = "spark"
            em.blendMode = "lighter"
            em.spawnMaxX = 0.52 * max(0.5, scaleX)
            em.spawnMaxY = 0.50 * max(0.5, scaleY)
            em.maxCount = max(18, min(160, Int(round(75.0 * countMul))))
            em.rate = 18.0 * countMul
            em.lifeMin = 2.5; em.lifeMax = 5.5
            em.sizeMin = 3.0 * sizeMul; em.sizeMax = 8.0 * sizeMul
            em.velMinX = -28.0 * speedMul; em.velMaxX = 28.0 * speedMul
            em.velMinY = -95.0 * speedMul; em.velMaxY = -32.0 * speedMul
            em.turbulenceStrength = 45.0 * speedMul
            em.alphaMin = 0.45 * alphaMul; em.alphaMax = min(1.0, 0.95 * alphaMul)
            let c = overrideColor ?? (1.0, 0.58, 0.22)
            em.colorMinHex = rgbToHex(c.0, c.1, c.2)
            em.colorMaxHex = "#ffe08a"
            return em
        }

        // Unknown external preset -> do NOT invent random bokeh!
        return nil
    }

    private static func normalizedRGB(_ any: Any?) -> (Double, Double, Double)? {
        guard let v = vec3Val(any) else { return nil }
        let is255 = v.0 > 1.5 || v.1 > 1.5 || v.2 > 1.5
        let r = max(0.0, min(1.0, is255 ? v.0 / 255.0 : v.0))
        let g = max(0.0, min(1.0, is255 ? v.1 / 255.0 : v.1))
        let b = max(0.0, min(1.0, is255 ? v.2 / 255.0 : v.2))
        return (r, g, b)
    }

    // MARK: - Transform & Layer Builder

    private static func buildLayer(
        obj: [String: Any],
        index: Int,
        objectsByID: [Int: [String: Any]],
        modelJSON: [String: Any]?,
        imagePath: String,
        decodedW: Double,
        decodedH: Double,
        orthoW: Double,
        orthoH: Double,
        alpha: Double,
        blendMode: String,
        pixelated: Bool,
        isVideo: Bool,
        layerName: String,
        effects: [SceneLayerEffect]
    ) -> SceneLayer {
        // Resolve world origin & scale by walking parent chain
        let (worldX, worldY, worldScaleX, worldScaleY, worldRot) = resolveWorldTransform(obj, objectsByID: objectsByID)

        // Base size: obj.size > model.width/height > decoded image dimensions
        let sizeVec = vec2Val(obj["size"])
        let modelW = doubleVal(modelJSON?["width"])
        let modelH = doubleVal(modelJSON?["height"])
        let baseW = sizeVec?.0 ?? modelW ?? decodedW
        let baseH = sizeVec?.1 ?? modelH ?? decodedH

        let finalW = abs(baseW * worldScaleX)
        let finalH = abs(baseH * worldScaleY)

        // Wallpaper Engine ortho Y=0 is bottom-left; convert to CSS/Canvas Y=0 at top-left!
        let normCenterX = worldX / orthoW
        let normCenterY = 1.0 - (worldY / orthoH)
        let widthRatio = finalW / orthoW
        let heightRatio = finalH / orthoH

        let pDepth = vec2Val(obj["parallaxDepth"]) ?? (1.0, 1.0)

        // Heuristic: preserve crisp pixel art if a small texture is upscaled > 1.8x (e.g. Yoshi's Island)
        let autoPixelArt = pixelated || (decodedW <= 640 && decodedH <= 480 && (abs(worldScaleX) >= 1.8 || finalW / max(1, decodedW) >= 1.8))

        var finalAlpha = max(0.0, min(1.0, alpha))
        let lower = layerName.lowercased()
        if (lower.contains("scanline") || lower.contains("crt")) && finalAlpha > 0.45 {
            finalAlpha = 0.28
        }

        // Layer color tint if non-white
        var tintHex: String? = nil
        if let col = normalizedRGB(obj["color"]), !(col.0 > 0.98 && col.1 > 0.98 && col.2 > 0.98) {
            tintHex = rgbToHex(col.0, col.1, col.2)
        }

        return SceneLayer(
            name: layerName,
            imagePath: imagePath,
            centerX: normCenterX,
            centerY: normCenterY,
            widthRatio: widthRatio,
            heightRatio: heightRatio,
            rotationRad: -worldRot, // Flip Z rotation for Y-down canvas
            alpha: finalAlpha,
            blendMode: blendMode,
            parallaxX: pDepth.0,
            parallaxY: pDepth.1,
            scrollX: 0.0,
            scrollY: 0.0,
            swayAmount: 0.0,
            pulseAmount: nil,
            waveAmount: nil,
            tintColor: tintHex,
            pixelated: autoPixelArt,
            isVideo: isVideo,
            effects: effects.isEmpty ? nil : effects
        )
    }

    private static func resolveWorldTransform(_ obj: [String: Any], objectsByID: [Int: [String: Any]], depth: Int = 0) -> (Double, Double, Double, Double, Double) {
        let origin = vec3Val(obj["origin"]) ?? (0.0, 0.0, 0.0)
        let scale = vec3Val(obj["scale"]) ?? (1.0, 1.0, 1.0)
        let angles = vec3Val(obj["angles"]) ?? (0.0, 0.0, 0.0)

        if depth < 8, let parentID = intVal(obj["parent"]), let parent = objectsByID[parentID] {
            let (px, py, psx, psy, prot) = resolveWorldTransform(parent, objectsByID: objectsByID, depth: depth + 1)
            let cosR = cos(prot), sinR = sin(prot)
            let lx = origin.0 * psx
            let ly = origin.1 * psy
            let wx = px + lx * cosR - ly * sinR
            let wy = py + lx * sinR + ly * cosR
            return (wx, wy, psx * scale.0, psy * scale.1, prot + angles.2)
        }
        return (origin.0, origin.1, scale.0, scale.1, angles.2)
    }

    private static func isObjectVisible(_ obj: [String: Any], objectsByID: [Int: [String: Any]], depth: Int = 0) -> Bool {
        if boolVal(obj["visible"]) == false { return false }
        if depth < 8, let parentID = intVal(obj["parent"]), let parent = objectsByID[parentID] {
            return isObjectVisible(parent, objectsByID: objectsByID, depth: depth + 1)
        }
        return true
    }

    private static func resolveTexEntryKey(_ texName: String, entriesByLower: [String: PkgEntry]) -> String? {
        let clean = texName.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let candidates = [
            "materials/\(clean).tex",
            "\(clean).tex",
            "materials/\(clean)",
            clean
        ]
        for c in candidates {
            if entriesByLower[c] != nil { return c }
        }
        // Fuzzy fallback: match by basename
        let base = URL(fileURLWithPath: clean).deletingPathExtension().lastPathComponent
        return entriesByLower.keys.first { key in
            key.hasSuffix(".tex") && URL(fileURLWithPath: key).deletingPathExtension().lastPathComponent == base
        }
    }

    // MARK: - PKGV Binary Index Parser

    private static func parsePKGVIndex(_ data: Data) -> ([String: PkgEntry], Int)? {
        func readUInt32(at offset: Int) -> UInt32? {
            guard offset + 4 <= data.count else { return nil }
            return data.subdata(in: offset..<(offset + 4)).withUnsafeBytes { $0.load(as: UInt32.self) }.littleEndian
        }

        var cursor = 0
        guard let magicLen = readUInt32(at: cursor), magicLen > 0, magicLen < 32 else { return nil }
        cursor += 4
        guard cursor + Int(magicLen) <= data.count else { return nil }
        let magic = String(data: data.subdata(in: cursor..<(cursor + Int(magicLen))), encoding: .utf8) ?? ""
        guard magic.hasPrefix("PKGV") else { return nil }
        cursor += Int(magicLen)

        guard let entryCount = readUInt32(at: cursor), entryCount > 0, entryCount < 20000 else { return nil }
        cursor += 4

        var map: [String: PkgEntry] = [:]
        for _ in 0..<entryCount {
            guard let nameLen = readUInt32(at: cursor), nameLen > 0, nameLen < 512 else { return nil }
            cursor += 4
            guard cursor + Int(nameLen) + 8 <= data.count else { return nil }
            let name = String(data: data.subdata(in: cursor..<(cursor + Int(nameLen))), encoding: .utf8) ?? ""
            cursor += Int(nameLen)
            guard let relOffset = readUInt32(at: cursor), let size = readUInt32(at: cursor + 4) else { return nil }
            cursor += 8
            let lower = name.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            map[lower] = PkgEntry(name: name, lowerName: lower, offset: Int(relOffset), size: Int(size))
        }
        return (map, cursor)
    }

    /// Renders a composite PNG of all scene layers at the requested width (used for both thumbnails and crisp full-res Mission Control static backdrops).
    @discardableResult
    static func renderCompositeImage(
        layers: [SceneLayer],
        orthoW: Double,
        orthoH: Double,
        clearColor: (Double, Double, Double),
        targetWidth: Int,
        to path: String
    ) -> Bool {
        let thumbW = max(320, targetWidth)
        let thumbH = max(200, Int(round(Double(thumbW) * (orthoH / max(1, orthoW)))))

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: thumbW, pixelsHigh: thumbH,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return false }
        rep.size = NSSize(width: thumbW, height: thumbH)

        NSGraphicsContext.saveGraphicsState()
        guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else { return false }
        NSGraphicsContext.current = nsCtx
        let cg = nsCtx.cgContext

        cg.setFillColor(red: CGFloat(clearColor.0), green: CGFloat(clearColor.1), blue: CGFloat(clearColor.2), alpha: 1.0)
        cg.fill(CGRect(x: 0, y: 0, width: thumbW, height: thumbH))

        for layer in layers {
            let cgImg: CGImage?
            if layer.isVideo {
                let asset = AVURLAsset(url: URL(fileURLWithPath: layer.imagePath))
                let gen = AVAssetImageGenerator(asset: asset)
                gen.appliesPreferredTrackTransform = true
                cgImg = try? gen.copyCGImage(at: CMTime(seconds: 0.2, preferredTimescale: 600), actualTime: nil)
            } else {
                cgImg = NSImage(contentsOfFile: layer.imagePath)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
            guard let drawnImg = cgImg else { continue }

            let w = layer.widthRatio * Double(thumbW)
            let h = layer.heightRatio * Double(thumbH)
            let cx = layer.centerX * Double(thumbW)
            let cy = (1.0 - layer.centerY) * Double(thumbH)

            cg.saveGState()
            cg.setAlpha(CGFloat(layer.alpha))
            cg.interpolationQuality = layer.pixelated ? .none : .high
            switch layer.blendMode {
            case "lighter": cg.setBlendMode(.plusLighter)
            case "screen": cg.setBlendMode(.screen)
            case "multiply": cg.setBlendMode(.multiply)
            default: cg.setBlendMode(.normal)
            }
            cg.translateBy(x: CGFloat(cx), y: CGFloat(cy))
            cg.rotate(by: CGFloat(-layer.rotationRad))
            cg.draw(drawnImg, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
            cg.restoreGState()
        }

        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }

    // MARK: - Composite Thumbnail Renderer

    private static func renderCompositeThumbnail(
        layers: [SceneLayer],
        orthoW: Double,
        orthoH: Double,
        clearColor: (Double, Double, Double),
        to path: String
    ) -> Bool {
        renderCompositeImage(layers: layers, orthoW: orthoW, orthoH: orthoH, clearColor: clearColor, targetWidth: 640, to: path)
    }

    private static func writeSolidColorPNG(r: Double, g: Double, b: Double, to url: URL) -> Bool {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(calibratedRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1.0).setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: url)) != nil
    }

    // MARK: - Flexible Wallpaper Engine JSON Value Extractors

    private static func unwrap(_ any: Any?) -> Any? {
        if let dict = any as? [String: Any], let val = dict["value"] {
            return val
        }
        return any
    }

    private static func boolVal(_ any: Any?) -> Bool? {
        guard let v = unwrap(any) else { return nil }
        if let b = v as? Bool { return b }
        if let n = v as? NSNumber { return n.boolValue }
        if let s = v as? String { return s.lowercased() == "true" || s == "1" }
        return nil
    }

    private static func intVal(_ any: Any?) -> Int? {
        guard let v = unwrap(any) else { return nil }
        if let i = v as? Int { return i }
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s) }
        return nil
    }

    private static func doubleVal(_ any: Any?) -> Double? {
        guard let v = unwrap(any) else { return nil }
        if let d = v as? Double { return d }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    private static func vec2Val(_ any: Any?) -> (Double, Double)? {
        guard let s = unwrap(any) as? String else { return nil }
        let parts = s.split(separator: " ").compactMap { Double($0) }
        guard parts.count >= 2 else { return nil }
        return (parts[0], parts[1])
    }

    private static func vec3Val(_ any: Any?) -> (Double, Double, Double)? {
        guard let s = unwrap(any) as? String else { return nil }
        let parts = s.split(separator: " ").compactMap { Double($0) }
        guard parts.count >= 3 else { return nil }
        return (parts[0], parts[1], parts[2])
    }

    private static func rgbToHex(_ r: Double, _ g: Double, _ b: Double) -> String {
        let ri = max(0, min(255, Int(round(r * 255))))
        let gi = max(0, min(255, Int(round(g * 255))))
        let bi = max(0, min(255, Int(round(b * 255))))
        return String(format: "#%02x%02x%02x", ri, gi, bi)
    }
}
