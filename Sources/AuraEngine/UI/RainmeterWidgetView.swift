import SwiftUI
import AppKit

/// Renders Rainmeter-style desktop widgets (clocks, dates, greetings, system telemetry, and audio bars)
/// with full macOS custom font support, 5 classic skins, 9-point placement, and live updates.
struct RainmeterDesktopOverlayView: View {
    @ObservedObject var library: LibraryManager
    @ObservedObject var stats = SystemStatsMonitor.shared
    @ObservedObject var audio = AudioAnalyzer.shared

    /// When true, renders scaled cleanly inside the Widgets Studio preview box
    var isPreview: Bool = false
    /// Display ID so multi-monitor independent wallpapers each show their own saved widget colors
    var screenID: String? = nil

    @State private var now: Date = Date()
    private let clockTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()

    private var cfg: WidgetConfig {
        library.settings.widgetConfig ?? WidgetConfig()
    }

    private var activeWallpaper: WallpaperItem? {
        if let sid = screenID {
            return library.resolvedWallpaper(for: sid)
        }
        return library.wallpaper(for: library.settings.masterWallpaperID)
    }

    private var effectiveTextColorHex: String {
        activeWallpaper?.settings.widgetTextColorHex ?? cfg.textColorHex
    }

    private var effectiveAccentColorHex: String {
        activeWallpaper?.settings.widgetAccentColorHex ?? cfg.accentColorHex
    }

    private var effectiveShadowStrength: Double {
        activeWallpaper?.settings.widgetShadowStrength ?? cfg.shadowStrength
    }

    var body: some View {
        GeometryReader { geo in
            if cfg.enabled || isPreview {
                let effectiveScale = isPreview ? (cfg.scale * min(0.55, geo.size.width / 1100.0)) : cfg.scale
                let offsetFactor = isPreview ? (geo.size.width / 1440.0) : 1.0

                ZStack(alignment: alignment(for: cfg.anchor)) {
                    Color.clear

                    skinContent
                        .scaleEffect(effectiveScale, anchor: unitPoint(for: cfg.anchor))
                        .opacity(cfg.opacity)
                        .shadow(
                            color: Color.black.opacity(min(0.95, effectiveShadowStrength * 0.78)),
                            radius: effectiveShadowStrength * 18,
                            x: 0,
                            y: effectiveShadowStrength * 6
                        )
                        .padding(isPreview ? 22 : 56)
                        .offset(x: cfg.offsetX * offsetFactor, y: cfg.offsetY * offsetFactor)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .allowsHitTesting(false)
        .onReceive(clockTimer) { date in
            now = date
        }
        .onAppear {
            now = Date()
            stats.setActive((cfg.enabled || isPreview) && cfg.showSystemStats)
        }
        .onChange(of: cfg.showSystemStats) { _, show in
            stats.setActive((cfg.enabled || isPreview) && show)
        }
        .onChange(of: cfg.enabled) { _, enabled in
            stats.setActive((enabled || isPreview) && cfg.showSystemStats)
        }
    }

    private var headerPt: CGFloat { CGFloat(cfg.headerSize ?? 56.0) }
    private var othersMul: CGFloat { CGFloat(cfg.othersScale ?? 1.15) }
    private var datePt: CGFloat { 19.0 * othersMul }
    private var timePt: CGFloat { 24.0 * othersMul }
    private var statsPt: CGFloat { 13.5 * othersMul }
    private var lineGap: CGFloat { CGFloat(cfg.lineSpacing ?? 10.0) }

    // MARK: - 5 Classic Rainmeter Skins

    @ViewBuilder
    private var skinContent: some View {
        let fg = Color(hex: effectiveTextColorHex)
        let accent = Color(hex: effectiveAccentColorHex)

        switch cfg.skin {
        case .mond:
            // Classic Rainmeter "Mond" layout: independent sizes for SATURDAY, date, time & stats
            VStack(spacing: lineGap) {
                if !cfg.customGreeting.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(cfg.customGreeting)
                        .font(resolveFont(size: max(11, datePt * 0.85), weightOverride: .medium))
                        .tracking(2)
                        .foregroundStyle(fg.opacity(0.84))
                }

                let headerFamily = (cfg.headerFontFamily?.isEmpty == false) ? cfg.headerFontFamily! : cfg.fontFamily
                let isScriptHeader = headerFamily == "Sacramento" || headerFamily == "Snell Roundhand"
                let isAnurati = headerFamily.caseInsensitiveCompare("Anurati") == .orderedSame
                Text(isScriptHeader ? weekdayString : weekdayString.uppercased())
                    .font(FontRegistry.resolveFont(family: headerFamily, size: isScriptHeader ? headerPt * 1.3 : headerPt, weight: cfg.fontWeight))
                    .tracking(isScriptHeader ? 1 : (isAnurati ? max(10, cfg.letterSpacing * 4.0) : max(6, cfg.letterSpacing * 3.5)))
                    .foregroundStyle(fg)

                if cfg.showDate {
                    Text("\(longDateString.uppercased()).")
                        .font(resolveFont(size: datePt, weightOverride: .semibold))
                        .tracking(max(2.0, cfg.letterSpacing * 1.0))
                        .foregroundStyle(fg.opacity(0.94))
                }

                Text("- \(timeString) -")
                    .font(resolveFont(size: timePt, weightOverride: .medium))
                    .tracking(max(1.5, cfg.letterSpacing * 0.7))
                    .foregroundStyle(fg.opacity(0.95))

                if cfg.showSystemStats {
                    systemStatsStrip(fg: fg, accent: accent)
                        .padding(.top, 2)
                }
                if cfg.showAudioVisualizer {
                    audioVisualizerBars(fg: fg, accent: accent, width: 320, height: 34)
                        .padding(.top, 4)
                }
            }
            .multilineTextAlignment(.center)

        case .minimal:
            // Ultra-clean editorial/macOS clock
            VStack(spacing: lineGap) {
                if !cfg.customGreeting.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(cfg.customGreeting)
                        .font(resolveFont(size: max(11, datePt * 0.85), weightOverride: .regular))
                        .foregroundStyle(fg.opacity(0.78))
                }

                Text(timeString)
                    .font(resolveFont(size: max(24, timePt * 1.6)))
                    .tracking(cfg.letterSpacing)
                    .foregroundStyle(fg)
                    .monospacedDigit()

                if cfg.showDate {
                    Text(fullDateLine)
                        .font(resolveFont(size: datePt, weightOverride: .regular))
                        .tracking(max(1.2, cfg.letterSpacing * 0.5))
                        .foregroundStyle(fg.opacity(0.86))
                }

                if cfg.showSystemStats {
                    systemStatsStrip(fg: fg, accent: accent)
                        .padding(.top, 4)
                }
                if cfg.showAudioVisualizer {
                    audioVisualizerBars(fg: fg, accent: accent, width: 280, height: 30)
                        .padding(.top, 4)
                }
            }
            .multilineTextAlignment(.center)

        case .glassCard:
            // Translucent frosted glass Rainmeter card
            VStack(spacing: lineGap) {
                if !cfg.customGreeting.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(cfg.customGreeting)
                        .font(resolveFont(size: max(11, datePt * 0.8), weightOverride: .medium))
                        .foregroundStyle(fg.opacity(0.78))
                }

                Text(timeString)
                    .font(resolveFont(size: max(24, timePt * 1.4)))
                    .tracking(cfg.letterSpacing)
                    .foregroundStyle(fg)
                    .monospacedDigit()

                if cfg.showDate {
                    Text(fullDateLine.uppercased())
                        .font(resolveFont(size: datePt, weightOverride: .medium))
                        .tracking(max(1.8, cfg.letterSpacing * 0.7))
                        .foregroundStyle(fg.opacity(0.84))
                }

                if cfg.showSystemStats {
                    Rectangle().fill(fg.opacity(0.14)).frame(height: 1)
                        .padding(.vertical, 2)
                    systemStatsStrip(fg: fg, accent: accent)
                }

                if cfg.showAudioVisualizer {
                    audioVisualizerBars(fg: fg, accent: accent, width: 260, height: 30)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 26)
            .background(Color.black.opacity(0.36))
            .background(.ultraThinMaterial)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(fg.opacity(0.18), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

        case .splitBold:
            // Oversized stacked Hours / Minutes with crisp vertical accent bar
            HStack(alignment: .center, spacing: 22) {
                VStack(alignment: .trailing, spacing: -10) {
                    Text(hoursString)
                        .font(resolveFont(size: max(28, timePt * 1.5)))
                        .tracking(cfg.letterSpacing)
                        .foregroundStyle(fg)
                        .monospacedDigit()
                    Text(minutesString)
                        .font(resolveFont(size: max(28, timePt * 1.5)))
                        .tracking(cfg.letterSpacing)
                        .foregroundStyle(accent)
                        .monospacedDigit()
                }

                RoundedRectangle(cornerRadius: 2)
                    .fill(fg.opacity(0.35))
                    .frame(width: 2.5, height: max(90, timePt * 2.4))

                VStack(alignment: .leading, spacing: max(4, lineGap * 0.6)) {
                    if !cfg.customGreeting.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text(cfg.customGreeting)
                            .font(resolveFont(size: max(11, datePt * 0.8), weightOverride: .medium))
                            .foregroundStyle(accent)
                    }
                    Text(weekdayString.uppercased())
                        .font(resolveFont(size: max(16, headerPt * 0.55), weightOverride: .semibold))
                        .tracking(max(2, cfg.letterSpacing))
                        .foregroundStyle(fg)
                    if cfg.showDate {
                        Text(longDateString)
                            .font(resolveFont(size: datePt, weightOverride: .regular))
                            .foregroundStyle(fg.opacity(0.84))
                    }
                    if cfg.showSeconds {
                        Text(":\(secondsString) \(amPmSuffix)")
                            .font(resolveFont(size: max(12, datePt * 0.9), weightOverride: .medium))
                            .foregroundStyle(fg.opacity(0.75))
                            .monospacedDigit()
                    } else if !cfg.use24Hour {
                        Text(amPmSuffix)
                            .font(resolveFont(size: max(12, datePt * 0.9), weightOverride: .medium))
                            .foregroundStyle(fg.opacity(0.75))
                    }
                    if cfg.showSystemStats {
                        systemStatsStrip(fg: fg, accent: accent)
                            .padding(.top, 4)
                    }
                    if cfg.showAudioVisualizer {
                        audioVisualizerBars(fg: fg, accent: accent, width: 190, height: 24)
                            .padding(.top, 4)
                    }
                }
            }

        case .cyberHUD:
            // Clean technical monospace HUD
            VStack(alignment: .leading, spacing: max(4, lineGap * 0.8)) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(timeString)
                        .font(resolveFont(size: max(22, timePt * 1.25)))
                        .tracking(cfg.letterSpacing)
                        .foregroundStyle(fg)
                        .monospacedDigit()
                    if !cfg.use24Hour {
                        Text(amPmSuffix)
                            .font(resolveFont(size: max(12, datePt * 0.9), weightOverride: .semibold))
                            .foregroundStyle(accent)
                    }
                }

                Rectangle()
                    .fill(accent.opacity(0.65))
                    .frame(width: 260, height: 1.5)

                if cfg.showDate {
                    Text(fullDateLine.uppercased())
                        .font(resolveFont(size: datePt, weightOverride: .medium))
                        .tracking(max(1.8, cfg.letterSpacing * 0.7))
                        .foregroundStyle(fg.opacity(0.86))
                }

                if !cfg.customGreeting.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text("// \(cfg.customGreeting)")
                        .font(resolveFont(size: max(11, statsPt), weightOverride: .regular))
                        .foregroundStyle(fg.opacity(0.7))
                }

                if cfg.showSystemStats {
                    HStack(spacing: 14) {
                        hudMeter(label: "CPU", value: "\(stats.cpuPercent)%", fraction: Double(stats.cpuPercent) / 100.0, fg: fg, accent: accent)
                        hudMeter(label: "RAM", value: "\(stats.memoryPercent)%", fraction: Double(stats.memoryPercent) / 100.0, fg: fg, accent: accent)
                        if let bat = stats.batteryPercent {
                            hudMeter(label: "PWR", value: "\(bat)%", fraction: Double(bat) / 100.0, fg: fg, accent: accent)
                        }
                    }
                    .padding(.top, 4)
                }

                if cfg.showAudioVisualizer {
                    audioVisualizerBars(fg: fg, accent: accent, width: 260, height: 26)
                        .padding(.top, 6)
                }
            }
            .padding(20)
            .background(Color.black.opacity(0.32))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(fg.opacity(0.15), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: - Modular Rainmeter Components

    private func systemStatsStrip(fg: Color, accent: Color) -> some View {
        HStack(spacing: 14) {
            statBadge(icon: "cpu", text: "CPU \(stats.cpuPercent)%", fg: fg, accent: accent)
            statBadge(icon: "memorychip", text: String(format: "%.1f GB", stats.memoryUsedGB), fg: fg, accent: accent)
            if let bat = stats.batteryPercent {
                statBadge(icon: stats.isCharging ? "battery.100.bolt" : "battery.75", text: "\(bat)%", fg: fg, accent: accent)
            }
        }
    }

    private func statBadge(icon: String, text: String, fg: Color, accent: Color) -> some View {
        HStack(spacing: max(4, statsPt * 0.35)) {
            Image(systemName: icon)
                .font(.system(size: max(10, statsPt * 0.92)))
                .foregroundStyle(accent)
            Text(text)
                .font(.system(size: statsPt, weight: .semibold, design: .monospaced))
                .foregroundStyle(fg.opacity(0.92))
        }
    }

    private func hudMeter(label: String, value: String, fraction: Double, fg: Color, accent: Color) -> some View {
        let sz = max(9, statsPt * 0.85)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(label).font(.system(size: sz, weight: .semibold, design: .monospaced)).foregroundStyle(fg.opacity(0.65))
                Text(value).font(.system(size: sz, weight: .semibold, design: .monospaced)).foregroundStyle(fg)
            }
            ZStack(alignment: .leading) {
                Capsule().fill(fg.opacity(0.16)).frame(width: max(64, sz * 6.8), height: max(3.5, sz * 0.35))
                Capsule().fill(accent).frame(width: max(3, max(64, sz * 6.8) * min(1, max(0, fraction))), height: max(3.5, sz * 0.35))
            }
        }
    }

    private func audioVisualizerBars(fg: Color, accent: Color, width: CGFloat, height: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: 3) {
            let count = 28
            ForEach(0..<count, id: \.self) { i in
                let raw = i < audio.bands.count ? CGFloat(audio.bands[i]) : 0.08
                let barH = max(3, min(height, height * (0.12 + raw * 1.15)))
                RoundedRectangle(cornerRadius: 2)
                    .fill(LinearGradient(colors: [accent, fg.opacity(0.85)], startPoint: .bottom, endPoint: .top))
                    .frame(maxWidth: .infinity)
                    .frame(height: barH)
            }
        }
        .frame(width: width, height: height, alignment: .bottom)
        .animation(.linear(duration: 0.06), value: audio.level)
    }

    // MARK: - macOS Font Resolution (Bundled Rainmeter Fonts + User Fonts + Installed System Fonts)

    private func resolveFont(size: CGFloat, weightOverride: WidgetFontWeight? = nil) -> Font {
        FontRegistry.resolveFont(
            family: cfg.fontFamily,
            size: size,
            weight: weightOverride ?? cfg.fontWeight
        )
    }

    // MARK: - Formatting & Positioning Helpers

    private var hoursString: String {
        let f = DateFormatter()
        f.dateFormat = cfg.use24Hour ? "HH" : "hh"
        return f.string(from: now)
    }

    private var minutesString: String {
        let f = DateFormatter()
        f.dateFormat = "mm"
        return f.string(from: now)
    }

    private var secondsString: String {
        let f = DateFormatter()
        f.dateFormat = "ss"
        return f.string(from: now)
    }

    private var amPmSuffix: String {
        let f = DateFormatter()
        f.dateFormat = "a"
        return f.string(from: now)
    }

    private var timeString: String {
        let f = DateFormatter()
        if cfg.use24Hour {
            f.dateFormat = cfg.showSeconds ? "HH:mm:ss" : "HH:mm"
        } else {
            f.dateFormat = cfg.showSeconds ? "h:mm:ss a" : "h:mm a"
        }
        return f.string(from: now)
    }

    private var weekdayString: String {
        let f = DateFormatter()
        f.dateFormat = "EEEE"
        return f.string(from: now)
    }

    private var longDateString: String {
        let f = DateFormatter()
        f.dateFormat = "d MMMM, yyyy"
        return f.string(from: now)
    }

    private var fullDateLine: String {
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMMM d"
        return f.string(from: now)
    }

    private func alignment(for anchor: WidgetAnchor) -> Alignment {
        switch anchor {
        case .topLeft: return .topLeading
        case .topCenter: return .top
        case .topRight: return .topTrailing
        case .middleLeft: return .leading
        case .center: return .center
        case .middleRight: return .trailing
        case .bottomLeft: return .bottomLeading
        case .bottomCenter: return .bottom
        case .bottomRight: return .bottomTrailing
        }
    }

    private func unitPoint(for anchor: WidgetAnchor) -> UnitPoint {
        switch anchor {
        case .topLeft: return .topLeading
        case .topCenter: return .top
        case .topRight: return .topTrailing
        case .middleLeft: return .leading
        case .center: return .center
        case .middleRight: return .trailing
        case .bottomLeft: return .bottomLeading
        case .bottomCenter: return .bottom
        case .bottomRight: return .bottomTrailing
        }
    }
}
