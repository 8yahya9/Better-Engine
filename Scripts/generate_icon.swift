import AppKit
import Foundation
import CoreGraphics

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: generate_icon.swift <source_image_path> <output_icns_path> [output_logo_png_path]\n", stderr)
    exit(1)
}

let sourcePath = CommandLine.arguments[1]
let outputICNS = CommandLine.arguments[2]
let outputLogoPNG = CommandLine.arguments.count >= 4 ? CommandLine.arguments[3] : nil

guard let srcImg = NSImage(contentsOfFile: sourcePath),
      let srcCG = srcImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load source logo at \(sourcePath)\n", stderr)
    exit(1)
}

// Auto-detect exact non-black squircle bounds inside the source image so there is zero black halo
let sw = srcCG.width
let sh = srcCG.height
let srcRep = NSBitmapImageRep(cgImage: srcCG)
var minX = sw, maxX = 0, minY = sh, maxY = 0
for y in 0..<sh {
    for x in 0..<sw {
        if let c = srcRep.colorAt(x: x, y: y),
           (c.redComponent > 0.03 || c.greenComponent > 0.03 || c.blueComponent > 0.03) {
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
        }
    }
}

let cropRect: CGRect
if maxX > minX + 50 && maxY > minY + 50 {
    // Inset by 2px to eliminate any dark JPEG compression fringe on the outer curve
    let pad = 2
    let side = min(maxX - minX - pad * 2, maxY - minY - pad * 2)
    let cx = (minX + maxX) / 2
    let cy = (minY + maxY) / 2
    cropRect = CGRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)
} else {
    cropRect = CGRect(x: 0, y: 0, width: sw, height: sh)
}

guard let croppedCG = srcCG.cropping(to: cropRect) else {
    fputs("Failed to crop source logo\n", stderr)
    exit(1)
}

func renderIconPNG(px: Int, insetFraction: CGFloat) -> Data? {
    let s = CGFloat(px)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()
    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = nsCtx
    let cg = nsCtx.cgContext
    cg.clear(CGRect(x: 0, y: 0, width: s, height: s))
    cg.interpolationQuality = .high

    let inset = s * insetFraction
    let targetRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = targetRect.width * 0.2237 // Exact macOS HIG icon squircle curvature

    let squircle = NSBezierPath(roundedRect: targetRect, xRadius: cornerRadius, yRadius: cornerRadius)

    // Subtle native macOS drop shadow for Dock icon (when inset > 0)
    if insetFraction > 0.01 && px >= 64 {
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.032, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
        NSColor.black.setFill()
        squircle.fill()
        cg.restoreGState()
    }

    cg.saveGState()
    squircle.addClip()
    cg.draw(croppedCG, in: targetRect)
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

// 1. Build multi-resolution Apple ICNS (standard macOS 9.7% inset so it matches Finder/Safari/Settings size in the Dock)
let chunks: [(Int, String)] = [
    (16, "icp4"),
    (32, "icp5"),
    (64, "ic12"),
    (128, "ic07"),
    (256, "ic08"),
    (512, "ic09"),
    (1024, "ic10")
]

var body = Data()
for (px, fourCC) in chunks {
    guard let png = renderIconPNG(px: px, insetFraction: 0.095) else { continue }
    let chunkSize = UInt32(8 + png.count).bigEndian
    body.append(fourCC.data(using: .ascii)!)
    withUnsafeBytes(of: chunkSize) { body.append(contentsOf: $0) }
    body.append(png)
}

var icns = Data()
icns.append("icns".data(using: .ascii)!)
let totalSize = UInt32(8 + body.count).bigEndian
withUnsafeBytes(of: totalSize) { icns.append(contentsOf: $0) }
icns.append(body)

try icns.write(to: URL(fileURLWithPath: outputICNS))
print("Generated custom AppIcon.icns (\(icns.count) bytes)")

// 2. Also write crisp edge-to-edge transparent squircle PNG for in-app Sidebar & Menu Bar Popover
if let outPNG = outputLogoPNG, let png256 = renderIconPNG(px: 256, insetFraction: 0.0) {
    try png256.write(to: URL(fileURLWithPath: outPNG))
    print("Generated crisp in-app AppLogo.png (\(png256.count) bytes)")
}
