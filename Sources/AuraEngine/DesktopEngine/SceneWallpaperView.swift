import Foundation
import AppKit
import WebKit

/// Protocol implemented by all 4 wallpaper renderers (Scene, Web, Video, Application)
protocol WallpaperRendererView: NSView {
    func setPaused(_ paused: Bool)
    func setMuted(_ muted: Bool)
    func applySettings(_ settings: WallpaperSettings)
    func sendMouse(normX: Double, normY: Double, isDown: Bool, isClick: Bool)
    func sendAudio(level: Float, bands: [Float])
    func teardown()
}

/// Renders 2D & 3D Scene wallpapers using the GPU-accelerated SceneEngineHTML runtime.
final class SceneWallpaperView: NSView, WallpaperRendererView, WKNavigationDelegate {
    private var webView: WKWebView!
    private var sceneConfig: SceneConfig
    private var wallpaperSettings: WallpaperSettings
    private var isReady = false
    private var isPaused = false

    init(frame: NSRect, sceneConfig: SceneConfig, settings: WallpaperSettings) {
        self.sceneConfig = sceneConfig
        self.wallpaperSettings = settings
        super.init(frame: frame)
        setupWebView()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func setupWebView() {
        let cfg = WKWebViewConfiguration()
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        cfg.setValue(true, forKey: "allowUniversalAccessFromFileURLs")

        let wv = WKWebView(frame: bounds, configuration: cfg)
        wv.autoresizingMask = [.width, .height]
        wv.navigationDelegate = self
        wv.setValue(false, forKey: "drawsBackground")
        addSubview(wv)
        self.webView = wv

        // Write runtime HTML to AppSupport/AuraEngine so loadFileURL grants direct GPU texture access to all local scene layer PNGs!
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("AuraEngine", isDirectory: true)
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        let runtimeURL = appSupport.appendingPathComponent(".scene_runtime.html")
        if (try? SceneEngineHTML.runtimeHTML.write(to: runtimeURL, atomically: true, encoding: .utf8)) != nil {
            wv.loadFileURL(runtimeURL, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        } else {
            wv.loadHTMLString(SceneEngineHTML.runtimeHTML, baseURL: nil)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isReady = true
        pushConfigToJS()
        webView.evaluateJavaScript("window.auraScene && window.auraScene.setPaused(\(isPaused ? "true" : "false"));", completionHandler: nil)
    }

    func updateSceneConfig(_ newConfig: SceneConfig, settings: WallpaperSettings) {
        self.sceneConfig = newConfig
        self.wallpaperSettings = settings
        if isReady {
            pushConfigToJS()
        }
    }

    func applySettings(_ settings: WallpaperSettings) {
        self.wallpaperSettings = settings
        if isReady {
            pushConfigToJS()
        }
    }

    func setPaused(_ paused: Bool) {
        self.isPaused = paused
        guard isReady else { return }
        webView.evaluateJavaScript("window.auraScene && window.auraScene.setPaused(\(paused ? "true" : "false"));", completionHandler: nil)
    }

    func setMuted(_ muted: Bool) {
        // Scene renderer is visual-only; audio input analysis handled centrally
    }

    func sendMouse(normX: Double, normY: Double, isDown: Bool, isClick: Bool) {
        guard isReady, !isPaused, wallpaperSettings.mouseInteractive else { return }
        let js = String(format: "window.auraScene && window.auraScene.onMouse(%.4f,%.4f,%@,%@);",
                        normX, normY, isDown ? "true" : "false", isClick ? "true" : "false")
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func sendAudio(level: Float, bands: [Float]) {
        guard isReady, !isPaused, wallpaperSettings.audioReactive, sceneConfig.audioReactive else { return }
        let bandStr = bands.map { String(format: "%.3f", $0) }.joined(separator: ",")
        let js = String(format: "window.auraScene && window.auraScene.onAudio(%.3f,[%@]);", level, bandStr)
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func teardown() {
        webView.evaluateJavaScript("window.auraScene && window.auraScene.dispose();", completionHandler: nil)
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
        webView.removeFromSuperview()
    }

    private func pushConfigToJS() {
        var dict: [String: Any] = [
            "gradientColorA": sceneConfig.gradientColorA,
            "gradientColorB": sceneConfig.gradientColorB,
            "gradientColorC": sceneConfig.gradientColorC,
            "gradientAngle": sceneConfig.gradientAngle,
            "imageParallax": sceneConfig.imageParallax,
            "imageBreathing": sceneConfig.imageBreathing,
            "waterRipples": sceneConfig.waterRipples,
            "mode3D": sceneConfig.mode3D.rawValue,
            "primaryColor": sceneConfig.primaryColor,
            "secondaryColor": sceneConfig.secondaryColor,
            "accentColor": sceneConfig.accentColor,
            "speed3D": sceneConfig.speed3D * wallpaperSettings.playbackRate,
            "cameraParallax": sceneConfig.cameraParallax,
            "particlePreset": sceneConfig.particlePreset.rawValue,
            "particleCount": sceneConfig.particleCount,
            "particleSpeed": sceneConfig.particleSpeed * wallpaperSettings.playbackRate,
            "particleSize": sceneConfig.particleSize,
            "particleColor": sceneConfig.particleColor,
            "particleMouseForce": sceneConfig.particleMouseForce,
            "lightingEnabled": sceneConfig.lightingEnabled,
            "lightOrbCount": sceneConfig.lightOrbCount,
            "lightIntensity": sceneConfig.lightIntensity,
            "cursorGlowEnabled": sceneConfig.cursorGlowEnabled,
            "cursorGlowColor": sceneConfig.cursorGlowColor,
            "cursorGlowRadius": sceneConfig.cursorGlowRadius,
            "vignetteStrength": sceneConfig.vignetteStrength,
            "audioReactive": sceneConfig.audioReactive && wallpaperSettings.audioReactive,
            "audioSensitivity": sceneConfig.audioSensitivity,
            "visualizerStyle": sceneConfig.visualizerStyle.rawValue,
            "showClockWidget": sceneConfig.showClockWidget,
            "customScriptEnabled": sceneConfig.customScriptEnabled,
            "customScript": sceneConfig.customScript,
            "brightness": wallpaperSettings.brightness,
            "saturation": wallpaperSettings.saturation,
            "blurRadius": wallpaperSettings.blurRadius,
            "opacity": wallpaperSettings.opacity,
            "mouseInteractive": wallpaperSettings.mouseInteractive
        ]

        // Pass multi-layer Steam / custom scene layers via crisp file:// URLs (zero base64 bloat!)
        let allowSteamFX = wallpaperSettings.enableSteamEffects ?? true
        if let layers = sceneConfig.layers, !layers.isEmpty {
            let layerDicts: [[String: Any]] = layers.map { l in
                let effDicts: [[String: Any]] = allowSteamFX ? (l.effects ?? []).map { fx in
                    var d: [String: Any] = [
                        "kind": fx.kind,
                        "speed": fx.speed,
                        "strength": fx.strength,
                        "scale": fx.scale,
                        "scrollX": fx.scrollX,
                        "scrollY": fx.scrollY,
                        "boundsMin": fx.boundsMin,
                        "boundsMax": fx.boundsMax,
                        "direction": fx.direction,
                        "centerX": fx.centerX,
                        "centerY": fx.centerY,
                        "timeOffset": fx.timeOffset,
                        "noiseSpeed": fx.noiseSpeed
                    ]
                    if let mp = fx.maskPath, FileManager.default.fileExists(atPath: mp) {
                        d["maskUrl"] = URL(fileURLWithPath: mp).absoluteString
                    }
                    if let fp = fx.flowMapPath, FileManager.default.fileExists(atPath: fp) {
                        d["flowUrl"] = URL(fileURLWithPath: fp).absoluteString
                    }
                    if let col = fx.colorHex {
                        d["colorHex"] = col
                    }
                    return d
                } : []
                var ld: [String: Any] = [
                    "url": URL(fileURLWithPath: l.imagePath).absoluteString,
                    "centerX": l.centerX,
                    "centerY": l.centerY,
                    "widthRatio": l.widthRatio,
                    "heightRatio": l.heightRatio,
                    "rotationRad": l.rotationRad,
                    "alpha": l.alpha,
                    "blendMode": l.blendMode,
                    "parallaxX": l.parallaxX,
                    "parallaxY": l.parallaxY,
                    "scrollX": l.scrollX,
                    "scrollY": l.scrollY,
                    "swayAmount": l.swayAmount,
                    "pulseAmount": l.pulseAmount ?? 0.0,
                    "waveAmount": l.waveAmount ?? 0.0,
                    "pixelated": l.pixelated,
                    "isVideo": l.isVideo,
                    "effects": effDicts
                ]
                if let tint = l.tintColor {
                    ld["tintColor"] = tint
                }
                return ld
            }
            dict["layers"] = layerDicts
            dict["sceneAspectWidth"] = sceneConfig.sceneAspectWidth ?? 1920.0
            dict["sceneAspectHeight"] = sceneConfig.sceneAspectHeight ?? 1080.0
            dict["clearColor"] = sceneConfig.clearColor ?? "#000000"
            dict["backgroundImageDataURL"] = NSNull()
        } else {
            dict["layers"] = NSNull()
            // Single background image loaded via file:// URL (fast & full resolution)
            if let path = sceneConfig.backgroundImagePath, !path.isEmpty,
               FileManager.default.fileExists(atPath: path) {
                dict["backgroundImageDataURL"] = URL(fileURLWithPath: path).absoluteString
            } else {
                dict["backgroundImageDataURL"] = NSNull()
            }
        }

        // Pass real parsed Wallpaper Engine particle emitters (with decoded .tex sprites & physics)
        if allowSteamFX, let emitters = sceneConfig.steamParticles, !emitters.isEmpty {
            let emDicts: [[String: Any]] = emitters.map { em in
                var d: [String: Any] = [
                    "id": em.id,
                    "name": em.name,
                    "spriteShape": em.spriteShape,
                    "blendMode": em.blendMode,
                    "originX": em.originX,
                    "originY": em.originY,
                    "scaleX": em.scaleX,
                    "scaleY": em.scaleY,
                    "parallaxX": em.parallaxX,
                    "parallaxY": em.parallaxY,
                    "spawnMinX": em.spawnMinX,
                    "spawnMinY": em.spawnMinY,
                    "spawnMaxX": em.spawnMaxX,
                    "spawnMaxY": em.spawnMaxY,
                    "isSphereEmitter": em.isSphereEmitter,
                    "maxCount": em.maxCount,
                    "rate": em.rate,
                    "startTime": em.startTime,
                    "lifeMin": em.lifeMin,
                    "lifeMax": em.lifeMax,
                    "sizeMin": em.sizeMin,
                    "sizeMax": em.sizeMax,
                    "sizeEndScale": em.sizeEndScale,
                    "velMinX": em.velMinX,
                    "velMinY": em.velMinY,
                    "velMaxX": em.velMaxX,
                    "velMaxY": em.velMaxY,
                    "gravityX": em.gravityX,
                    "gravityY": em.gravityY,
                    "drag": em.drag,
                    "turbulenceScale": em.turbulenceScale,
                    "turbulenceSpeed": em.turbulenceSpeed,
                    "turbulenceStrength": em.turbulenceStrength,
                    "oscillateFreq": em.oscillateFreq,
                    "oscillateScale": em.oscillateScale,
                    "alphaMin": em.alphaMin,
                    "alphaMax": em.alphaMax,
                    "fadeInTime": em.fadeInTime,
                    "fadeOutTime": em.fadeOutTime,
                    "rotMin": em.rotMin,
                    "rotMax": em.rotMax,
                    "angVelMin": em.angVelMin,
                    "angVelMax": em.angVelMax,
                    "colorMinHex": em.colorMinHex,
                    "colorMaxHex": em.colorMaxHex,
                    "zOrder": em.zOrder
                ]
                if let sp = em.spritePath, FileManager.default.fileExists(atPath: sp) {
                    d["spriteUrl"] = URL(fileURLWithPath: sp).absoluteString
                }
                return d
            }
            dict["steamParticles"] = emDicts
        } else {
            dict["steamParticles"] = []
        }

        if let jsonData = try? JSONSerialization.data(withJSONObject: dict),
           let jsonString = String(data: jsonData, encoding: .utf8) {
            webView.evaluateJavaScript("window.auraScene && window.auraScene.applyConfig(\(jsonString));", completionHandler: nil)
            webView.evaluateJavaScript("window.auraScene && window.auraScene.setFPS(\(wallpaperSettings.fpsLimit));", completionHandler: nil)
        }
    }
}
