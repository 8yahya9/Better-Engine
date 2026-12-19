import SwiftUI
import AppKit

/// Clean, native macOS neutral graphite design palette (no garish neon/AI gradients).
enum AuraTheme {
    static let windowBackground = Color(hex: "#141416")
    static let sidebarBackground = Color(hex: "#19191c")
    static let toolbarBackground = Color(hex: "#18181b")
    static let cardBackground = Color(hex: "#1e1e22")
    static let cardHoverBackground = Color(hex: "#25252a")
    static let inspectorBackground = Color(hex: "#18181b")
    static let inputBackground = Color(hex: "#232328")
    static let borderSubtle = Color.white.opacity(0.08)
    static let borderHover = Color.white.opacity(0.18)
    static let textPrimary = Color(hex: "#f3f4f6")
    static let textSecondary = Color(hex: "#9ca3af")
    static let textTertiary = Color(hex: "#6b7280")
    static let accent = Color(hex: "#3b82f6")       // Clean macOS blue
    static let statusGreen = Color(hex: "#22c55e")
    static let statusAmber = Color(hex: "#f59e0b")
}

/// Displays Better Engine's bundled custom AppLogo.png squircle cleanly in Sidebar & Menu Bar popover.
struct AuraBrandLogo: View {
    var size: CGFloat = 28

    private static let cachedLogo: NSImage? = {
        if let url = Bundle.main.url(forResource: "AppLogo", withExtension: "png") {
            return NSImage(contentsOf: url)
        }
        return nil
    }()

    var body: some View {
        if let img = Self.cachedLogo {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
                .fill(Color(hex: "#24252b"))
                .frame(width: size, height: size)
        }
    }
}

/// Clean monochrome Steam-inspired geometric crank-arm vector glyph.
struct SteamMarkIcon: View {
    var size: CGFloat = 14
    var color: Color = .secondary

    var body: some View {
        Canvas { ctx, sz in
            let w = sz.width
            let h = sz.height
            let outer = Path(ellipseIn: CGRect(x: w * 0.06, y: h * 0.06, width: w * 0.88, height: h * 0.88))
            ctx.stroke(outer, with: .color(color), lineWidth: max(1.1, w * 0.09))

            // Upper-right wheel
            let r1 = w * 0.16
            let c1 = CGPoint(x: w * 0.63, y: h * 0.37)
            ctx.stroke(
                Path(ellipseIn: CGRect(x: c1.x - r1, y: c1.y - r1, width: r1 * 2, height: r1 * 2)),
                with: .color(color),
                lineWidth: max(1.1, w * 0.085)
            )

            // Lower-left hub
            let r2 = w * 0.11
            let c2 = CGPoint(x: w * 0.40, y: h * 0.66)
            ctx.fill(
                Path(ellipseIn: CGRect(x: c2.x - r2, y: c2.y - r2, width: r2 * 2, height: r2 * 2)),
                with: .color(color)
            )

            // Connecting rod
            var arm = Path()
            arm.move(to: CGPoint(x: w * 0.10, y: h * 0.53))
            arm.addLine(to: c2)
            arm.addLine(to: c1)
            ctx.stroke(arm, with: .color(color), style: StrokeStyle(lineWidth: max(1.2, w * 0.10), lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
    }
}

/// Crisp monochrome menu bar template NSImage matching the tilted dual-layer card silhouette of Better Engine's logo.
enum AuraMenuBarIcon {
    static func makeTemplateImage() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Back tilted card (subtle top-left offset)
            let back = NSBezierPath()
            back.move(to: NSPoint(x: 2.2, y: 6.0))
            back.line(to: NSPoint(x: 3.4, y: 12.2))
            back.line(to: NSPoint(x: 13.6, y: 14.3))
            back.line(to: NSPoint(x: 13.9, y: 12.7))
            back.lineWidth = 1.25
            back.lineCapStyle = .round
            back.lineJoinStyle = .round
            back.stroke()

            // Front tilted display card matching the custom logo
            let front = NSBezierPath()
            front.move(to: NSPoint(x: 3.6, y: 4.3))
            front.line(to: NSPoint(x: 5.0, y: 11.1))
            front.line(to: NSPoint(x: 15.8, y: 12.9))
            front.line(to: NSPoint(x: 14.4, y: 5.9))
            front.close()
            front.lineWidth = 1.45
            front.lineJoinStyle = .round
            front.stroke()

            // Subtle wave horizon inside front card
            let wave = NSBezierPath()
            wave.move(to: NSPoint(x: 4.3, y: 6.2))
            wave.curve(
                to: NSPoint(x: 14.9, y: 9.0),
                controlPoint1: NSPoint(x: 8.2, y: 7.4),
                controlPoint2: NSPoint(x: 11.4, y: 9.8)
            )
            wave.lineWidth = 1.15
            wave.lineCapStyle = .round
            wave.stroke()

            return true
        }
        img.isTemplate = true
        return img
    }
}

extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let r, g, b: UInt64
        switch clean.count {
        case 3:
            (r, g, b) = ((int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (r, g, b) = (int >> 16, int >> 8 & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (32, 32, 36)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: 1)
    }

    func toHexString() -> String {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.systemBlue
        let r = Int(round(ns.redComponent * 255))
        let g = Int(round(ns.greenComponent * 255))
        let b = Int(round(ns.blueComponent * 255))
        return String(format: "#%02x%02x%02x", r, g, b)
    }
}

struct LiveScenePreviewWrapper: NSViewRepresentable {
    var sceneConfig: SceneConfig
    var settings: WallpaperSettings

    func makeNSView(context: Context) -> SceneWallpaperView {
        SceneWallpaperView(frame: .zero, sceneConfig: sceneConfig, settings: settings)
    }

    func updateNSView(_ nsView: SceneWallpaperView, context: Context) {
        nsView.updateSceneConfig(sceneConfig, settings: settings)
    }

    static func dismantleNSView(_ nsView: SceneWallpaperView, coordinator: ()) {
        nsView.teardown()
    }
}
