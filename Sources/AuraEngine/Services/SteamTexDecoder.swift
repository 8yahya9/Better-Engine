import Foundation
import AppKit
import AVFoundation
import Compression
import CoreGraphics
import CoreVideo

/// Native Swift decoder for Wallpaper Engine `.tex` files (`TEXV0005` / `TEXB0001..0004` / `TEXS0002..0003`).
/// Supports:
/// - Animated spritesheets (`TEXS0002` / `TEXS0003`, multi-atlas LZ4 up to 8192×8192) -> crisp H.264 MP4!
/// - Embedded PNG, JPEG, GIF, and MP4 payloads (`TEXB0003` / `TEXB0004`)
/// - LZ4 raw block decompression via Apple's native `Compression` framework (`COMPRESSION_LZ4_RAW`)
/// - Uncompressed GPU textures: `RGBA8888`, `DXT1` (BC1), `DXT3` (BC2), `DXT5` (BC3), `RG88`, `R8`
enum SteamTexDecoder {
    struct DecodedAsset {
        let outputURL: URL
        let width: Int
        let height: Int
        let isVideo: Bool
        let isPixelArt: Bool
    }

    struct TexHeader {
        let format: UInt32
        let flags: UInt32
        let texWidth: Int
        let texHeight: Int
        let imgWidth: Int
        let imgHeight: Int
        let texbVersion: Int
        let imageCount: Int
        let freeImageFormat: Int32
        let isVideoMp4: Bool
        let dataOffsetAfterHeader: Int

        /// Wallpaper Engine TEX flag bit 0 (1) = NoInterpolation (nearest-neighbor pixel art)
        var isPixelArt: Bool { (flags & 1) != 0 }
        /// Wallpaper Engine TEX flag bit 2 (4) = IsGif (animated spritesheet with TEXS footer)
        var isAnimatedSpritesheet: Bool { (flags & 4) != 0 }
    }

    private struct MipSlice {
        let width: Int
        let height: Int
        let isLZ4: Bool
        let decompressedSize: Int
        let dataOffset: Int
        let byteCount: Int
    }

    private struct SpriteFrame {
        let imageID: Int
        let frameTime: Double
        let x: Double
        let y: Double
        let w1: Double
        let w2: Double
        let h1: Double
        let h2: Double
    }

    /// Reads the lightweight `.tex` header so we can rank textures by real pixel resolution before decoding.
    static func peekHeader(data: Data) -> TexHeader? {
        var cursor = 0

        func readNullTerminatedString() -> String? {
            guard cursor < data.count else { return nil }
            let start = cursor
            while cursor < data.count && data[cursor] != 0 {
                cursor += 1
            }
            guard cursor < data.count else { return nil }
            let str = String(data: data.subdata(in: start..<cursor), encoding: .ascii)
            cursor += 1
            return str
        }

        func readUInt32() -> UInt32? {
            guard cursor + 4 <= data.count else { return nil }
            let val = data.subdata(in: cursor..<(cursor + 4)).withUnsafeBytes { $0.load(as: UInt32.self) }.littleEndian
            cursor += 4
            return val
        }

        func readInt32() -> Int32? {
            guard let u = readUInt32() else { return nil }
            return Int32(bitPattern: u)
        }

        guard let magic1 = readNullTerminatedString(), magic1.hasPrefix("TEXV") else { return nil }
        guard let magic2 = readNullTerminatedString(), magic2.hasPrefix("TEXI") else { return nil }

        guard let format = readUInt32(),
              let flags = readUInt32(),
              let texW = readInt32(),
              let texH = readInt32(),
              let imgW = readInt32(),
              let imgH = readInt32(),
              let _ = readUInt32()
        else { return nil }

        guard let magic3 = readNullTerminatedString(), magic3.hasPrefix("TEXB") else { return nil }
        let versionStr = String(magic3.dropFirst(4))
        let texbVersion = Int(versionStr) ?? 1

        guard let imageCount = readInt32(), imageCount >= 1 else { return nil }

        var freeImgFmt: Int32 = -1
        var isMp4 = false
        if texbVersion >= 3 {
            freeImgFmt = readInt32() ?? -1
        }
        if texbVersion >= 4 {
            let v = readInt32() ?? 0
            isMp4 = (v == 1)
        }

        return TexHeader(
            format: format,
            flags: flags,
            texWidth: max(1, Int(texW)),
            texHeight: max(1, Int(texH)),
            imgWidth: max(1, Int(imgW)),
            imgHeight: max(1, Int(imgH)),
            texbVersion: texbVersion,
            imageCount: Int(imageCount),
            freeImageFormat: freeImgFmt,
            isVideoMp4: isMp4,
            dataOffsetAfterHeader: cursor
        )
    }

    /// Decodes a `.tex` binary blob into a full-resolution `.png`, `.jpg`, `.gif`, or `.mp4` inside `destDir`.
    /// When `opaqueMask` is true (used for `masks/*.tex` and flow maps), R8/RG88 channels are written with alpha=255
    /// so macOS/WebKit PNG premultiplication never zeroes or squares out painted mask weights or flow vectors.
    static func decode(data: Data, baseName: String, destDir: URL, opaqueMask: Bool = false) -> DecodedAsset? {
        guard let header = peekHeader(data: data) else { return nil }
        var cursor = header.dataOffsetAfterHeader

        func readInt32() -> Int32? {
            guard cursor + 4 <= data.count else { return nil }
            let u = data.subdata(in: cursor..<(cursor + 4)).withUnsafeBytes { $0.load(as: UInt32.self) }.littleEndian
            cursor += 4
            return Int32(bitPattern: u)
        }

        func readFloat32() -> Float? {
            guard cursor + 4 <= data.count else { return nil }
            let u = data.subdata(in: cursor..<(cursor + 4)).withUnsafeBytes { $0.load(as: UInt32.self) }.littleEndian
            cursor += 4
            return Float(bitPattern: u)
        }

        func readNullTerminatedString() -> String? {
            guard cursor < data.count else { return nil }
            let start = cursor
            while cursor < data.count && data[cursor] != 0 { cursor += 1 }
            guard cursor < data.count else { return nil }
            let str = String(data: data.subdata(in: start..<cursor), encoding: .ascii)
            cursor += 1
            return str
        }

        let safeBase = baseName
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\"", with: "")

        let startAfterHeader = cursor
        func fallbackScanEmbeddedMedia() -> DecodedAsset? {
            guard startAfterHeader < data.count else { return nil }
            let tail = data.subdata(in: startAfterHeader..<data.count)
            try? FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

            if let ftypRange = tail.range(of: Data([0x66, 0x74, 0x79, 0x70])), ftypRange.lowerBound >= 4 {
                let mp4Data = tail.subdata(in: (ftypRange.lowerBound - 4)..<tail.count)
                let out = destDir.appendingPathComponent("\(safeBase).mp4")
                if (try? mp4Data.write(to: out)) != nil {
                    return DecodedAsset(outputURL: out, width: header.imgWidth, height: header.imgHeight, isVideo: true, isPixelArt: false)
                }
            }
            if let pngRange = tail.range(of: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
                let pngData = tail.subdata(in: pngRange.lowerBound..<tail.count)
                let out = destDir.appendingPathComponent("\(safeBase).png")
                if (try? pngData.write(to: out)) != nil {
                    return DecodedAsset(outputURL: out, width: header.imgWidth, height: header.imgHeight, isVideo: false, isPixelArt: header.isPixelArt)
                }
            }
            if let jpgRange = tail.range(of: Data([0xFF, 0xD8, 0xFF])) {
                let jpgData = tail.subdata(in: jpgRange.lowerBound..<tail.count)
                let out = destDir.appendingPathComponent("\(safeBase).jpg")
                if (try? jpgData.write(to: out)) != nil {
                    return DecodedAsset(outputURL: out, width: header.imgWidth, height: header.imgHeight, isVideo: false, isPixelArt: header.isPixelArt)
                }
            }
            return nil
        }

        if header.isVideoMp4, let scanned = fallbackScanEmbeddedMedia() {
            return scanned
        }

        // Parse Mipmap 0 descriptors for ALL images in the `.tex` (supports multi-atlas animated spritesheets!)
        var imageMip0s: [MipSlice] = []
        for _ in 0..<header.imageCount {
            guard let mipCount = readInt32(), mipCount >= 1 else {
                return imageMip0s.isEmpty ? fallbackScanEmbeddedMedia() : nil
            }
            for m in 0..<Int(mipCount) {
                guard let mw = readInt32(), let mh = readInt32(), mw > 0, mh > 0 else {
                    return imageMip0s.isEmpty ? fallbackScanEmbeddedMedia() : nil
                }
                var isLZ4 = false
                var decompSize = 0
                if header.texbVersion >= 2 {
                    guard let lz4Flag = readInt32(), let decomp = readInt32() else {
                        return imageMip0s.isEmpty ? fallbackScanEmbeddedMedia() : nil
                    }
                    isLZ4 = (lz4Flag == 1)
                    decompSize = Int(decomp)
                }
                guard let bsz32 = readInt32(), bsz32 > 0 else {
                    return imageMip0s.isEmpty ? fallbackScanEmbeddedMedia() : nil
                }
                let bsz = Int(bsz32)
                guard cursor + bsz <= data.count else {
                    return imageMip0s.isEmpty ? fallbackScanEmbeddedMedia() : nil
                }
                if m == 0 {
                    imageMip0s.append(MipSlice(
                        width: Int(mw), height: Int(mh),
                        isLZ4: isLZ4, decompressedSize: decompSize,
                        dataOffset: cursor, byteCount: bsz
                    ))
                }
                cursor += bsz
            }
        }

        guard let firstMip = imageMip0s.first else { return fallbackScanEmbeddedMedia() }

        // Check for TEXS0002 / TEXS0003 animated spritesheet footer!
        if header.isAnimatedSpritesheet || (cursor + 8 < data.count && data[cursor] == 0x54 && data[cursor + 1] == 0x45 && data[cursor + 2] == 0x58 && data[cursor + 3] == 0x53) {
            if let texsMagic = readNullTerminatedString(), texsMagic.hasPrefix("TEXS"),
               let frameCount32 = readInt32(), frameCount32 > 1, frameCount32 < 4000 {
                let isV3 = texsMagic == "TEXS0003"
                var gifW = 0
                var gifH = 0
                if isV3 {
                    gifW = Int(readInt32() ?? 0)
                    gifH = Int(readInt32() ?? 0)
                }
                var frames: [SpriteFrame] = []
                frames.reserveCapacity(Int(frameCount32))
                for _ in 0..<Int(frameCount32) {
                    guard let iid = readInt32(),
                          let dt = readFloat32(),
                          let x = readFloat32(), let y = readFloat32(),
                          let w1 = readFloat32(), let w2 = readFloat32(),
                          let h1 = readFloat32(), let h2 = readFloat32() else { break }
                    frames.append(SpriteFrame(
                        imageID: Int(iid),
                        frameTime: max(0.016, Double(dt)),
                        x: Double(x), y: Double(y),
                        w1: Double(w1), w2: Double(w2),
                        h1: Double(h1), h2: Double(h2)
                    ))
                }
                if frames.count > 1 {
                    let frameW = gifW > 0 ? gifW : max(1, Int(round(hypot(frames[0].w1, frames[0].w2))))
                    let frameH = gifH > 0 ? gifH : max(1, Int(round(hypot(frames[0].h1, frames[0].h2))))
                    try? FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
                    let mp4URL = destDir.appendingPathComponent("\(safeBase)_anim.mp4")
                    if encodeSpritesheetToMP4(
                        data: data,
                        header: header,
                        atlases: imageMip0s,
                        frames: frames,
                        frameW: frameW,
                        frameH: frameH,
                        to: mp4URL
                    ) {
                        return DecodedAsset(outputURL: mp4URL, width: frameW, height: frameH, isVideo: true, isPixelArt: header.isPixelArt)
                    }
                }
            }
        }

        // Single-image decode (Image 0, Mipmap 0)
        guard let payload = extractMipPayload(data: data, mip: firstMip) else {
            return fallbackScanEmbeddedMedia()
        }

        try? FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

        // 1. Check if payload is already a standard encoded image or MP4 video!
        if payload.count > 12 {
            let b0 = payload[0], b1 = payload[1], b2 = payload[2], b3 = payload[3]
            if b0 == 0x89 && b1 == 0x50 && b2 == 0x4E && b3 == 0x47 {
                let out = destDir.appendingPathComponent("\(safeBase).png")
                if (try? payload.write(to: out)) != nil {
                    return DecodedAsset(outputURL: out, width: header.imgWidth, height: header.imgHeight, isVideo: false, isPixelArt: header.isPixelArt)
                }
            }
            if b0 == 0xFF && b1 == 0xD8 && b2 == 0xFF {
                let out = destDir.appendingPathComponent("\(safeBase).jpg")
                if (try? payload.write(to: out)) != nil {
                    return DecodedAsset(outputURL: out, width: header.imgWidth, height: header.imgHeight, isVideo: false, isPixelArt: header.isPixelArt)
                }
            }
            if b0 == 0x47 && b1 == 0x49 && b2 == 0x46 && b3 == 0x38 {
                let out = destDir.appendingPathComponent("\(safeBase).gif")
                if (try? payload.write(to: out)) != nil {
                    return DecodedAsset(outputURL: out, width: header.imgWidth, height: header.imgHeight, isVideo: true, isPixelArt: header.isPixelArt)
                }
            }
            if (payload[4] == 0x66 && payload[5] == 0x74 && payload[6] == 0x79 && payload[7] == 0x70) || header.isVideoMp4 {
                let out = destDir.appendingPathComponent("\(safeBase).mp4")
                if (try? payload.write(to: out)) != nil {
                    return DecodedAsset(outputURL: out, width: header.imgWidth, height: header.imgHeight, isVideo: true, isPixelArt: false)
                }
            }
        }

        // 2. Decode GPU Pixel Format into RGBA8888
        guard let pixels = decodePixelBuffer(payload: payload, format: header.format, width: firstMip.width, height: firstMip.height, opaqueMask: opaqueMask) else {
            return nil
        }

        let outW = min(firstMip.width, header.imgWidth)
        let outH = min(firstMip.height, header.imgHeight)
        // Cap non-pixel-art GPU texture size cleanly on disk in Swift (zero WebKit SecurityError, 4x-22x less GPU RAM!)
        let maxDim: Int = opaqueMask ? 768 : (header.isPixelArt ? 0 : 2048)
        let outURL = destDir.appendingPathComponent("\(safeBase).png")
        guard writeRGBAToPNG(pixels: pixels, srcWidth: firstMip.width, cropWidth: outW, cropHeight: outH, maxDim: maxDim, to: outURL) else {
            return nil
        }
        return DecodedAsset(outputURL: outURL, width: outW, height: outH, isVideo: false, isPixelArt: header.isPixelArt)
    }

    // MARK: - Animated Spritesheet (TEXS0002/TEXS0003) -> Crisp H.264 MP4 Encoder

    private static func encodeSpritesheetToMP4(
        data: Data,
        header: TexHeader,
        atlases: [MipSlice],
        frames: [SpriteFrame],
        frameW: Int,
        frameH: Int,
        to outputURL: URL
    ) -> Bool {
        try? FileManager.default.removeItem(at: outputURL)

        // Integer nearest-neighbor upscaling for crisp retro pixel art (e.g., 768x432 -> 2304x1296 3x!)
        let intScale: Int
        if header.isPixelArt && frameW <= 960 && frameH <= 600 {
            intScale = frameW <= 640 ? 3 : 2
        } else {
            intScale = 1
        }
        // H.264 requires even dimensions
        let outW = ((frameW * intScale) / 2) * 2
        let outH = ((frameH * intScale) / 2) * 2
        guard outW >= 16, outH >= 16 else { return false }

        guard let writer = try? AVAssetWriter(outputURL: outputURL, fileType: .mp4) else { return false }
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: outW,
            AVVideoHeightKey: outH,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 16_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: outW,
            kCVPixelBufferHeightKey as String: outH
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
        guard writer.canAdd(input) else { return false }
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        // Keep only ONE decompressed atlas in RAM at a time!
        var loadedAtlasID: Int = -1
        var loadedAtlasRGBA: [UInt8] = []
        var loadedAtlasW: Int = 0
        var loadedAtlasH: Int = 0

        var currentPTS: Double = 0.0
        let timescale: CMTimeScale = 600

        for frame in frames {
            guard frame.imageID >= 0 && frame.imageID < atlases.count else { continue }
            if frame.imageID != loadedAtlasID {
                loadedAtlasRGBA = [] // Free previous atlas before allocating next!
                let mip = atlases[frame.imageID]
                guard let payload = extractMipPayload(data: data, mip: mip),
                      let rgba = decodePixelBuffer(payload: payload, format: header.format, width: mip.width, height: mip.height) else {
                    continue
                }
                loadedAtlasID = frame.imageID
                loadedAtlasRGBA = rgba
                loadedAtlasW = mip.width
                loadedAtlasH = mip.height
            }

            while !input.isReadyForMoreMediaData {
                Thread.sleep(forTimeInterval: 0.002)
            }

            var pbOut: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbOut) == kCVReturnSuccess,
                  let pb = pbOut else { continue }

            CVPixelBufferLockBaseAddress(pb, [])
            if let baseAddr = CVPixelBufferGetBaseAddress(pb) {
                let dstPtr = baseAddr.assumingMemoryBound(to: UInt8.self)
                let dstStride = CVPixelBufferGetBytesPerRow(pb)
                let fx = Int(round(frame.x))
                let fy = Int(round(frame.y))
                let rotated = abs(frame.w2) > abs(frame.w1)

                loadedAtlasRGBA.withUnsafeBufferPointer { srcBuf in
                    guard let src = srcBuf.baseAddress else { return }
                    for dy in 0..<outH {
                        let syLocal = dy / intScale
                        let dstRow = dstPtr + dy * dstStride
                        for dx in 0..<outW {
                            let sxLocal = dx / intScale
                            let ax: Int
                            let ay: Int
                            if !rotated {
                                ax = fx + sxLocal
                                ay = fy + syLocal
                            } else {
                                ax = fx + (frame.h1 >= 0 ? syLocal : -syLocal)
                                ay = fy + (frame.w2 >= 0 ? sxLocal : -sxLocal)
                            }
                            let dstOff = dx * 4
                            if ax >= 0 && ax < loadedAtlasW && ay >= 0 && ay < loadedAtlasH {
                                let srcOff = (ay * loadedAtlasW + ax) * 4
                                // RGBA -> BGRA
                                dstRow[dstOff] = src[srcOff + 2]
                                dstRow[dstOff + 1] = src[srcOff + 1]
                                dstRow[dstOff + 2] = src[srcOff]
                                dstRow[dstOff + 3] = 255
                            } else {
                                dstRow[dstOff] = 0; dstRow[dstOff + 1] = 0; dstRow[dstOff + 2] = 0; dstRow[dstOff + 3] = 255
                            }
                        }
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])

            let pts = CMTime(value: CMTimeValue(round(currentPTS * Double(timescale))), timescale: timescale)
            adaptor.append(pb, withPresentationTime: pts)
            currentPTS += frame.frameTime
        }

        // Release atlas memory before finalizing MP4
        loadedAtlasRGBA = []
        input.markAsFinished()
        let sem = DispatchSemaphore(value: 0)
        writer.finishWriting { sem.signal() }
        sem.wait()
        return writer.status == .completed
    }

    // MARK: - Mipmap Payload & Pixel Format Helpers

    private static func extractMipPayload(data: Data, mip: MipSlice) -> Data? {
        guard mip.dataOffset + mip.byteCount <= data.count else { return nil }
        let rawSlice = data.subdata(in: mip.dataOffset..<(mip.dataOffset + mip.byteCount))
        // Allow up to 512MB uncompressed (handles 8192×8192×4 = 268,435,456 byte spritesheet atlases!)
        if mip.isLZ4 && mip.decompressedSize > 0 && mip.decompressedSize <= 512 * 1024 * 1024 {
            return decompressLZ4Raw(rawSlice, expectedSize: mip.decompressedSize)
        }
        return rawSlice
    }

    private static func decodePixelBuffer(payload: Data, format: UInt32, width: Int, height: Int, opaqueMask: Bool = false) -> [UInt8]? {
        switch format {
        case 0: // RGBA8888
            guard payload.count >= width * height * 4 else { return nil }
            var out = Array(payload.prefix(width * height * 4))
            if opaqueMask {
                for i in 0..<(width * height) { out[i * 4 + 3] = 255 }
            }
            return out
        case 7: // DXT1 (BC1)
            return decodeDXT1(data: payload, width: width, height: height)
        case 6: // DXT3 (BC2)
            return decodeDXT3(data: payload, width: width, height: height)
        case 4: // DXT5 (BC3)
            return decodeDXT5(data: payload, width: width, height: height)
        case 8: // RG88
            guard payload.count >= width * height * 2 else { return nil }
            var expanded = [UInt8](repeating: 255, count: width * height * 4)
            if opaqueMask {
                // Preserve exact R & G channels with alpha=255 for painted masks & flow maps
                for i in 0..<(width * height) {
                    expanded[i * 4] = payload[i * 2]
                    expanded[i * 4 + 1] = payload[i * 2 + 1]
                    expanded[i * 4 + 2] = 0
                    expanded[i * 4 + 3] = 255
                }
            } else {
                for i in 0..<(width * height) {
                    let v = payload[i * 2]
                    let a = payload[i * 2 + 1]
                    expanded[i * 4] = v; expanded[i * 4 + 1] = v; expanded[i * 4 + 2] = v; expanded[i * 4 + 3] = a
                }
            }
            return expanded
        case 9: // R8
            guard payload.count >= width * height else { return nil }
            var expanded = [UInt8](repeating: 255, count: width * height * 4)
            if opaqueMask {
                // Opaque grayscale so WebKit premultiplication never squares v -> v^2
                for i in 0..<(width * height) {
                    let v = payload[i]
                    expanded[i * 4] = v; expanded[i * 4 + 1] = v; expanded[i * 4 + 2] = v; expanded[i * 4 + 3] = 255
                }
            } else {
                for i in 0..<(width * height) {
                    let v = payload[i]
                    expanded[i * 4] = v; expanded[i * 4 + 1] = v; expanded[i * 4 + 2] = v; expanded[i * 4 + 3] = v
                }
            }
            return expanded
        default:
            return nil
        }
    }

    // MARK: - LZ4 Raw Block Decompression

    private static func decompressLZ4Raw(_ input: Data, expectedSize: Int) -> Data? {
        var dst = Data(count: expectedSize)
        let decodedCount = dst.withUnsafeMutableBytes { dstPtr in
            input.withUnsafeBytes { srcPtr in
                compression_decode_buffer(
                    dstPtr.bindMemory(to: UInt8.self).baseAddress!,
                    expectedSize,
                    srcPtr.bindMemory(to: UInt8.self).baseAddress!,
                    input.count,
                    nil,
                    COMPRESSION_LZ4_RAW
                )
            }
        }
        guard decodedCount > 0 else { return nil }
        return decodedCount == expectedSize ? dst : dst.prefix(decodedCount)
    }

    // MARK: - DXT1 / DXT3 / DXT5 Software Block Decoders

    private static func decodeRGB565(_ c: UInt16) -> (UInt8, UInt8, UInt8) {
        let r = UInt8(((Int(c >> 11) & 0x1F) * 255 + 15) / 31)
        let g = UInt8(((Int(c >> 5) & 0x3F) * 255 + 31) / 63)
        let b = UInt8(((Int(c) & 0x1F) * 255 + 15) / 31)
        return (r, g, b)
    }

    private static func decodeDXTColorBlock(bytes: UnsafePointer<UInt8>, colors: inout [(UInt8, UInt8, UInt8, UInt8)], allowTransparent: Bool) {
        let c0 = UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
        let c1 = UInt16(bytes[2]) | (UInt16(bytes[3]) << 8)
        let (r0, g0, b0) = decodeRGB565(c0)
        let (r1, g1, b1) = decodeRGB565(c1)

        colors[0] = (r0, g0, b0, 255)
        colors[1] = (r1, g1, b1, 255)
        if c0 > c1 || !allowTransparent {
            colors[2] = (UInt8((2 * Int(r0) + Int(r1)) / 3), UInt8((2 * Int(g0) + Int(g1)) / 3), UInt8((2 * Int(b0) + Int(b1)) / 3), 255)
            colors[3] = (UInt8((Int(r0) + 2 * Int(r1)) / 3), UInt8((Int(g0) + 2 * Int(g1)) / 3), UInt8((Int(b0) + 2 * Int(b1)) / 3), 255)
        } else {
            colors[2] = (UInt8((Int(r0) + Int(r1)) / 2), UInt8((Int(g0) + Int(g1)) / 2), UInt8((Int(b0) + Int(b1)) / 2), 255)
            colors[3] = (0, 0, 0, 0)
        }
    }

    private static func decodeDXT1(data: Data, width: Int, height: Int) -> [UInt8]? {
        let blocksX = max(1, (width + 3) / 4)
        let blocksY = max(1, (height + 3) / 4)
        guard data.count >= blocksX * blocksY * 8 else { return nil }

        var out = [UInt8](repeating: 255, count: width * height * 4)
        var palette = [(UInt8, UInt8, UInt8, UInt8)](repeating: (0, 0, 0, 255), count: 4)

        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var offset = 0
            for by in 0..<blocksY {
                for bx in 0..<blocksX {
                    let block = base + offset
                    offset += 8
                    decodeDXTColorBlock(bytes: block, colors: &palette, allowTransparent: true)
                    let idxBits = UInt32(block[4]) | (UInt32(block[5]) << 8) | (UInt32(block[6]) << 16) | (UInt32(block[7]) << 24)
                    for py in 0..<4 {
                        let y = by * 4 + py
                        if y >= height { continue }
                        for px in 0..<4 {
                            let x = bx * 4 + px
                            if x >= width { continue }
                            let idx = Int((idxBits >> ((py * 4 + px) * 2)) & 0x3)
                            let c = palette[idx]
                            let dst = (y * width + x) * 4
                            out[dst] = c.0; out[dst + 1] = c.1; out[dst + 2] = c.2; out[dst + 3] = c.3
                        }
                    }
                }
            }
        }
        return out
    }

    private static func decodeDXT3(data: Data, width: Int, height: Int) -> [UInt8]? {
        let blocksX = max(1, (width + 3) / 4)
        let blocksY = max(1, (height + 3) / 4)
        guard data.count >= blocksX * blocksY * 16 else { return nil }

        var out = [UInt8](repeating: 255, count: width * height * 4)
        var palette = [(UInt8, UInt8, UInt8, UInt8)](repeating: (0, 0, 0, 255), count: 4)

        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var offset = 0
            for by in 0..<blocksY {
                for bx in 0..<blocksX {
                    let alphaBlock = base + offset
                    let colorBlock = base + offset + 8
                    offset += 16
                    decodeDXTColorBlock(bytes: colorBlock, colors: &palette, allowTransparent: false)
                    let idxBits = UInt32(colorBlock[4]) | (UInt32(colorBlock[5]) << 8) | (UInt32(colorBlock[6]) << 16) | (UInt32(colorBlock[7]) << 24)
                    for py in 0..<4 {
                        let y = by * 4 + py
                        if y >= height { continue }
                        let alphaRow = UInt16(alphaBlock[py * 2]) | (UInt16(alphaBlock[py * 2 + 1]) << 8)
                        for px in 0..<4 {
                            let x = bx * 4 + px
                            if x >= width { continue }
                            let idx = Int((idxBits >> ((py * 4 + px) * 2)) & 0x3)
                            let a4 = UInt8((alphaRow >> (px * 4)) & 0xF)
                            let c = palette[idx]
                            let dst = (y * width + x) * 4
                            out[dst] = c.0; out[dst + 1] = c.1; out[dst + 2] = c.2; out[dst + 3] = a4 | (a4 << 4)
                        }
                    }
                }
            }
        }
        return out
    }

    private static func decodeDXT5(data: Data, width: Int, height: Int) -> [UInt8]? {
        let blocksX = max(1, (width + 3) / 4)
        let blocksY = max(1, (height + 3) / 4)
        guard data.count >= blocksX * blocksY * 16 else { return nil }

        var out = [UInt8](repeating: 255, count: width * height * 4)
        var palette = [(UInt8, UInt8, UInt8, UInt8)](repeating: (0, 0, 0, 255), count: 4)
        var alphas = [UInt8](repeating: 255, count: 8)

        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var offset = 0
            for by in 0..<blocksY {
                for bx in 0..<blocksX {
                    let alphaBlock = base + offset
                    let colorBlock = base + offset + 8
                    offset += 16

                    let a0 = Int(alphaBlock[0])
                    let a1 = Int(alphaBlock[1])
                    alphas[0] = UInt8(a0)
                    alphas[1] = UInt8(a1)
                    if a0 > a1 {
                        for k in 1...6 { alphas[k + 1] = UInt8(((7 - k) * a0 + k * a1) / 7) }
                    } else {
                        for k in 1...4 { alphas[k + 1] = UInt8(((5 - k) * a0 + k * a1) / 5) }
                        alphas[6] = 0
                        alphas[7] = 255
                    }

                    var alphaBits: UInt64 = 0
                    for i in 0..<6 {
                        alphaBits |= UInt64(alphaBlock[2 + i]) << (i * 8)
                    }

                    decodeDXTColorBlock(bytes: colorBlock, colors: &palette, allowTransparent: false)
                    let idxBits = UInt32(colorBlock[4]) | (UInt32(colorBlock[5]) << 8) | (UInt32(colorBlock[6]) << 16) | (UInt32(colorBlock[7]) << 24)

                    for py in 0..<4 {
                        let y = by * 4 + py
                        if y >= height { continue }
                        for px in 0..<4 {
                            let x = bx * 4 + px
                            if x >= width { continue }
                            let bitPos = py * 4 + px
                            let idx = Int((idxBits >> (bitPos * 2)) & 0x3)
                            let aIdx = Int((alphaBits >> (bitPos * 3)) & 0x7)
                            let c = palette[idx]
                            let dst = (y * width + x) * 4
                            out[dst] = c.0; out[dst + 1] = c.1; out[dst + 2] = c.2; out[dst + 3] = alphas[aIdx]
                        }
                    }
                }
            }
        }
        return out
    }

    // MARK: - PNG Writer

    private static func writeRGBAToPNG(pixels: [UInt8], srcWidth: Int, cropWidth: Int, cropHeight: Int, maxDim: Int = 0, to url: URL) -> Bool {
        var cropped = [UInt8](repeating: 0, count: cropWidth * cropHeight * 4)
        for y in 0..<cropHeight {
            let srcRow = y * srcWidth * 4
            let dstRow = y * cropWidth * 4
            cropped.replaceSubrange(dstRow..<(dstRow + cropWidth * 4), with: pixels[srcRow..<(srcRow + cropWidth * 4)])
        }

        let cs = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue)
        guard let provider = CGDataProvider(data: Data(cropped) as CFData),
              let cgImage = CGImage(
                width: cropWidth,
                height: cropHeight,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: cropWidth * 4,
                space: cs,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else { return false }

        let finalImage: CGImage
        if maxDim > 0 && max(cropWidth, cropHeight) > maxDim {
            let ratio = Double(maxDim) / Double(max(cropWidth, cropHeight))
            let dstW = max(16, Int(round(Double(cropWidth) * ratio)))
            let dstH = max(16, Int(round(Double(cropHeight) * ratio)))
            if let ctx = CGContext(
                data: nil,
                width: dstW,
                height: dstH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                ctx.interpolationQuality = .high
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
                finalImage = ctx.makeImage() ?? cgImage
            } else {
                finalImage = cgImage
            }
        } else {
            finalImage = cgImage
        }

        let rep = NSBitmapImageRep(cgImage: finalImage)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: url)) != nil
    }
}
