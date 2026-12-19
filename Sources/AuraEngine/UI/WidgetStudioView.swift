import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Rainmeter-style Desktop Widget Studio for Better Engine.
/// Bundles authentic Rainmeter fonts (Quicksand, Major Mono Display, Syncopate, Montserrat,
/// Poppins, Raleway, Josefin Sans, Bebas Neue, Oswald, Orbitron, JetBrains Mono, Space Mono,
/// Playfair Display, Cinzel, Sacramento) plus custom `.ttf`/`.otf` import and all macOS fonts.
struct WidgetStudioView: View {
    @ObservedObject var library: LibraryManager
    @ObservedObject var fontRegistry = FontRegistry.shared

    @State private var importNotice: String? = nil

    private var allAvailableFonts: [String] {
        let bundled = FontRegistry.rainmeterDatabase.map(\.family)
        let custom = fontRegistry.userImportedFamilies
        let system = NSFontManager.shared.availableFontFamilies.sorted()
        var merged: [String] = []
        var seen = Set<String>()
        for f in (custom + bundled + ["System Rounded", "System Serif", "System Mono"] + system) {
            if !seen.contains(f) {
                seen.insert(f)
                merged.append(f)
            }
        }
        return merged
    }

    private var widget: WidgetConfig {
        library.settings.widgetConfig ?? WidgetConfig()
    }

    private func binding<T>(_ keyPath: WritableKeyPath<WidgetConfig, T>) -> Binding<T> {
        Binding(
            get: { (library.settings.widgetConfig ?? WidgetConfig())[keyPath: keyPath] },
            set: { newValue in
                library.updateSettings { s in
                    var cfg = s.widgetConfig ?? WidgetConfig()
                    cfg[keyPath: keyPath] = newValue
                    s.widgetConfig = cfg
                }
            }
        )
    }

    private var headerFontBinding: Binding<String> {
        Binding(
            get: { (library.settings.widgetConfig ?? WidgetConfig()).headerFontFamily ?? (library.settings.widgetConfig ?? WidgetConfig()).fontFamily },
            set: { newValue in
                library.updateSettings { s in
                    var cfg = s.widgetConfig ?? WidgetConfig()
                    cfg.headerFontFamily = newValue
                    s.widgetConfig = cfg
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Header Bar
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Desktop Widgets")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(AuraTheme.textPrimary)
                    Text("Rainmeter-style skins, bundled Rainmeter fonts, system telemetry & audio bars")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AuraTheme.textSecondary)
                }

                Spacer()

                Toggle("Show on Desktop", isOn: binding(\.enabled))
                    .toggleStyle(.switch)
                    .font(.system(size: 12.5, weight: .medium))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(AuraTheme.toolbarBackground)

            Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

            HStack(spacing: 0) {
                // Left Live Preview + Skin Presets
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ZStack {
                            previewBackdrop
                            RainmeterDesktopOverlayView(library: library, isPreview: true)
                        }
                        .frame(maxWidth: .infinity)
                        .aspectRatio(16.0 / 10.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AuraTheme.borderSubtle, lineWidth: 1))

                        VStack(alignment: .leading, spacing: 8) {
                            Text("RAINMETER SKINS")
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(AuraTheme.textTertiary)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135, maximum: 220), spacing: 10)], spacing: 10) {
                                ForEach(RainmeterSkinStyle.allCases) { skin in
                                    let selected = widget.skin == skin
                                    Button {
                                        applySkinPreset(skin)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack {
                                                Text(skin.displayName)
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(AuraTheme.textPrimary)
                                                    .lineLimit(1)
                                                Spacer()
                                                if selected {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(.system(size: 11.5))
                                                        .foregroundStyle(AuraTheme.accent)
                                                }
                                            }
                                            Text(skin.description)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(AuraTheme.textSecondary)
                                                .lineLimit(2)
                                        }
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(selected ? Color.white.opacity(0.09) : AuraTheme.cardBackground)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(selected ? AuraTheme.accent : AuraTheme.borderSubtle, lineWidth: selected ? 1.5 : 1)
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
                .background(AuraTheme.windowBackground)

                Rectangle().fill(AuraTheme.borderSubtle).frame(width: 1)

                // Right Controls Column
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Rainmeter Font Database Section
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                sectionHeader("Rainmeter Font Database")
                                Spacer()
                                Button {
                                    importCustomFontFile()
                                } label: {
                                    Label("Import .ttf/.otf", systemImage: "plus")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .buttonStyle(.link)
                            }

                            if let notice = importNotice {
                                Text(notice)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(AuraTheme.statusGreen)
                            }

                            // Dual-Font Weekday Header Picker for Mond Classic
                            if widget.skin == .mond {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("Mond Weekday Header Font")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(AuraTheme.textSecondary)
                                    HStack(spacing: 5) {
                                        ForEach(["Anurati", "Syncopate", "Major Mono Display", "Sacramento"], id: \.self) { hf in
                                            let active = headerFontBinding.wrappedValue == hf
                                            Button {
                                                headerFontBinding.wrappedValue = hf
                                            } label: {
                                                Text(hf == "Major Mono Display" ? "Major Mono" : hf)
                                                    .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                                    .foregroundStyle(active ? .white : AuraTheme.textSecondary)
                                                    .lineLimit(1)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 4.5)
                                                    .background(active ? AuraTheme.accent : AuraTheme.inputBackground)
                                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    Picker("", selection: headerFontBinding) {
                                        ForEach(allAvailableFonts, id: \.self) { fam in
                                            Text(fam).tag(fam)
                                        }
                                    }
                                    .labelsHidden()
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(9)
                                .background(AuraTheme.cardBackground)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }

                            // Curated Rainmeter Font Cards (each rendered in its real bundled font!)
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                                ForEach(FontRegistry.rainmeterDatabase) { entry in
                                    let isSel = widget.fontFamily == entry.family
                                    Button {
                                        binding(\.fontFamily).wrappedValue = entry.family
                                    } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.displayName)
                                                .font(FontRegistry.resolveFont(family: entry.family, size: 12.5, weight: .regular))
                                                .foregroundStyle(isSel ? .white : AuraTheme.textPrimary)
                                                .lineLimit(1)
                                            Text(entry.rainmeterOrigin)
                                                .font(.system(size: 9.5))
                                                .foregroundStyle(isSel ? Color.white.opacity(0.8) : AuraTheme.textTertiary)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 6)
                                        .background(isSel ? AuraTheme.accent : AuraTheme.inputBackground)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("All Bundled, Imported & System Fonts")
                                    .font(.system(size: 11))
                                    .foregroundStyle(AuraTheme.textSecondary)
                                Picker("", selection: binding(\.fontFamily)) {
                                    ForEach(allAvailableFonts, id: \.self) { fam in
                                        Text(fam).tag(fam)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Weight")
                                    .font(.system(size: 11))
                                    .foregroundStyle(AuraTheme.textSecondary)
                                Picker("", selection: binding(\.fontWeight)) {
                                    ForEach(WidgetFontWeight.allCases) { w in
                                        Text(w.rawValue).tag(w)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            sliderRow("Overall Scale", value: binding(\.scale), range: 0.5...2.0, format: "%.2fx")
                            sliderRow("Letter Spacing", value: binding(\.letterSpacing), range: -2.0...16.0, format: "%.1f pt")
                        }

                        Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

                        // Independent Element Sizes
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                sectionHeader("Sizes")
                                Spacer()
                                Button("Reset") {
                                    library.updateSettings { s in
                                        var c = s.widgetConfig ?? WidgetConfig()
                                        c.headerSize = 56.0
                                        c.othersScale = 1.15
                                        c.lineSpacing = 10.0
                                        s.widgetConfig = c
                                    }
                                }
                                .buttonStyle(.link)
                                .font(.system(size: 11))
                            }

                            if widget.skin == .mond || widget.skin == .splitBold {
                                sliderRow("Weekday (SATURDAY)", value: optBinding(\.headerSize, default: 56.0), range: 20...130, format: "%.0f pt")
                            }
                            sliderRow("Others (Date, Time & Stats)", value: optBinding(\.othersScale, default: 1.15), range: 0.5...2.8, format: "%.2fx")
                            sliderRow("Line Spacing", value: optBinding(\.lineSpacing, default: 10.0), range: 0...36, format: "%.0f px")
                        }

                        Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

                        // Placement
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                sectionHeader("Placement")
                                Spacer()
                                if abs(widget.offsetX) > 1 || abs(widget.offsetY) > 1 {
                                    Button("Reset Offset") {
                                        library.updateSettings { s in
                                            var c = s.widgetConfig ?? WidgetConfig()
                                            c.offsetX = 0
                                            c.offsetY = 0
                                            s.widgetConfig = c
                                        }
                                    }
                                    .buttonStyle(.link)
                                    .font(.system(size: 11))
                                }
                            }

                            let rows: [[WidgetAnchor]] = [
                                [.topLeft, .topCenter, .topRight],
                                [.middleLeft, .center, .middleRight],
                                [.bottomLeft, .bottomCenter, .bottomRight]
                            ]
                            VStack(spacing: 4) {
                                ForEach(0..<3, id: \.self) { r in
                                    HStack(spacing: 4) {
                                        ForEach(0..<3, id: \.self) { c in
                                            let anchor = rows[r][c]
                                            let active = widget.anchor == anchor
                                            Button {
                                                binding(\.anchor).wrappedValue = anchor
                                            } label: {
                                                RoundedRectangle(cornerRadius: 4)
                                                    .fill(active ? AuraTheme.accent : AuraTheme.inputBackground)
                                                    .overlay(
                                                        Circle()
                                                            .fill(active ? Color.white : AuraTheme.textTertiary)
                                                            .frame(width: 5, height: 5)
                                                    )
                                                    .frame(height: 24)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            .padding(6)
                            .background(AuraTheme.cardBackground)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 8))

                            sliderRow("Horizontal Offset", value: binding(\.offsetX), range: -450...450, format: "%.0f px")
                            sliderRow("Vertical Offset", value: binding(\.offsetY), range: -350...350, format: "%.0f px")
                        }

                        Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

                        // Modules & Format
                        VStack(alignment: .leading, spacing: 9) {
                            sectionHeader("Modules & Format")

                            Toggle("24-Hour Clock", isOn: binding(\.use24Hour)).font(.system(size: 12))
                            Toggle("Show Seconds", isOn: binding(\.showSeconds)).font(.system(size: 12))
                            Toggle("Show Date", isOn: binding(\.showDate)).font(.system(size: 12))
                            Toggle("System Telemetry (CPU / RAM / Battery)", isOn: binding(\.showSystemStats)).font(.system(size: 12))
                            Toggle("Live Audio Visualizer Bars", isOn: binding(\.showAudioVisualizer)).font(.system(size: 12))

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Custom Label / Greeting (optional)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(AuraTheme.textSecondary)
                                TextField("e.g. Welcome back", text: binding(\.customGreeting))
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(AuraTheme.inputBackground)
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }

                        Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

                        // Appearance (Saved per active wallpaper!)
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                sectionHeader("Appearance")
                                Spacer()
                                if let active = currentActiveWallpaper {
                                    Text("Saved for \(active.name)")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(AuraTheme.accent)
                                        .lineLimit(1)
                                }
                            }

                            // Quick White / Black presets for fast contrast matching
                            HStack(spacing: 6) {
                                Text("Quick Contrast")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(AuraTheme.textSecondary)
                                Spacer()
                                Button {
                                    perWallpaperTextColorBinding.wrappedValue = "#ffffff"
                                } label: {
                                    HStack(spacing: 4) {
                                        Circle().fill(.white).frame(width: 9, height: 9)
                                        Text("White").font(.system(size: 11, weight: .medium))
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(perWallpaperTextColorBinding.wrappedValue.lowercased() == "#ffffff" ? Color.white.opacity(0.16) : AuraTheme.inputBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    perWallpaperTextColorBinding.wrappedValue = "#111111"
                                } label: {
                                    HStack(spacing: 4) {
                                        Circle().fill(.black).overlay(Circle().stroke(Color.white.opacity(0.4), lineWidth: 1)).frame(width: 9, height: 9)
                                        Text("Black").font(.system(size: 11, weight: .medium))
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(perWallpaperTextColorBinding.wrappedValue.lowercased() == "#111111" || perWallpaperTextColorBinding.wrappedValue.lowercased() == "#000000" ? Color.white.opacity(0.16) : AuraTheme.inputBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                }
                                .buttonStyle(.plain)
                            }

                            colorRow("Text Color", hex: perWallpaperTextColorBinding)
                            colorRow("Accent Color", hex: perWallpaperAccentColorBinding)
                            sliderRow("Opacity", value: binding(\.opacity), range: 0.2...1.0, format: "%.0f%%", multiplier: 100)
                            sliderRow("Drop Shadow", value: perWallpaperShadowBinding, range: 0.0...1.2, format: "%.2f")
                        }
                    }
                    .padding(16)
                }
                .frame(width: 315)
                .background(AuraTheme.inspectorBackground)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .background(AuraTheme.windowBackground)
    }

    @ViewBuilder
    private var previewBackdrop: some View {
        GeometryReader { geo in
            if let active = library.wallpaper(for: library.settings.masterWallpaperID),
               let thumb = active.thumbnailPath,
               let img = NSImage(contentsOfFile: thumb) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            } else {
                LinearGradient(
                    colors: [Color(hex: "#1c212b"), Color(hex: "#111318")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private func applySkinPreset(_ skin: RainmeterSkinStyle) {
        library.updateSettings { s in
            var cfg = s.widgetConfig ?? WidgetConfig()
            cfg.enabled = true
            cfg.skin = skin
            // Authentic Rainmeter font pairings per skin!
            switch skin {
            case .mond:
                cfg.headerFontFamily = "Anurati"
                cfg.fontFamily = "Quicksand"
                cfg.fontWeight = .medium
                cfg.letterSpacing = 4.0
                cfg.headerSize = 56.0
                cfg.othersScale = 1.15
                cfg.lineSpacing = 10.0
            case .minimal:
                cfg.fontFamily = "Raleway"
                cfg.fontWeight = .ultraLight
                cfg.letterSpacing = 1.5
                cfg.othersScale = 1.35
            case .glassCard:
                cfg.fontFamily = "Poppins"
                cfg.fontWeight = .light
                cfg.letterSpacing = 1.0
                cfg.othersScale = 1.15
            case .splitBold:
                cfg.fontFamily = "Bebas Neue"
                cfg.fontWeight = .regular
                cfg.letterSpacing = 2.0
                cfg.headerSize = 48.0
                cfg.othersScale = 1.25
            case .cyberHUD:
                cfg.fontFamily = "Orbitron"
                cfg.fontWeight = .medium
                cfg.letterSpacing = 2.0
                cfg.othersScale = 1.15
                cfg.showSystemStats = true
            }
            s.widgetConfig = cfg
        }
    }

    private func importCustomFontFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.font]
        panel.allowsMultipleSelection = true
        panel.message = "Select .ttf or .otf font files (e.g. Anurati.otf) to add to Better Engine"
        if panel.runModal() == .OK {
            var lastFam: String? = nil
            for url in panel.urls {
                if let fam = FontRegistry.shared.importUserFont(from: url) {
                    lastFam = fam
                }
            }
            if let fam = lastFam {
                if widget.skin == .mond {
                    headerFontBinding.wrappedValue = fam
                } else {
                    binding(\.fontFamily).wrappedValue = fam
                }
                importNotice = "Loaded font: \(fam)"
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { importNotice = nil }
            }
        }
    }

    private var currentActiveWallpaper: WallpaperItem? {
        if let sid = library.selectedDisplayID, !library.settings.cloneAcrossAllDisplays {
            return library.resolvedWallpaper(for: sid)
        }
        return library.wallpaper(for: library.settings.masterWallpaperID)
    }

    private var perWallpaperTextColorBinding: Binding<String> {
        Binding(
            get: { currentActiveWallpaper?.settings.widgetTextColorHex ?? widget.textColorHex },
            set: { newHex in
                if var active = currentActiveWallpaper {
                    active.settings.widgetTextColorHex = newHex
                    library.updateWallpaper(active)
                } else {
                    binding(\.textColorHex).wrappedValue = newHex
                }
            }
        )
    }

    private var perWallpaperAccentColorBinding: Binding<String> {
        Binding(
            get: { currentActiveWallpaper?.settings.widgetAccentColorHex ?? widget.accentColorHex },
            set: { newHex in
                if var active = currentActiveWallpaper {
                    active.settings.widgetAccentColorHex = newHex
                    library.updateWallpaper(active)
                } else {
                    binding(\.accentColorHex).wrappedValue = newHex
                }
            }
        )
    }

    private var perWallpaperShadowBinding: Binding<Double> {
        Binding(
            get: { currentActiveWallpaper?.settings.widgetShadowStrength ?? widget.shadowStrength },
            set: { newVal in
                if var active = currentActiveWallpaper {
                    active.settings.widgetShadowStrength = newVal
                    library.updateWallpaper(active)
                } else {
                    binding(\.shadowStrength).wrappedValue = newVal
                }
            }
        )
    }

    private func optBinding(_ keyPath: WritableKeyPath<WidgetConfig, Double?>, default defaultValue: Double) -> Binding<Double> {
        Binding(
            get: { (library.settings.widgetConfig ?? WidgetConfig())[keyPath: keyPath] ?? defaultValue },
            set: { newValue in
                library.updateSettings { s in
                    var cfg = s.widgetConfig ?? WidgetConfig()
                    cfg[keyPath: keyPath] = newValue
                    s.widgetConfig = cfg
                }
            }
        )
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(AuraTheme.textTertiary)
    }

    private func colorRow(_ title: String, hex: Binding<String>) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).foregroundStyle(AuraTheme.textPrimary.opacity(0.9))
            Spacer()
            ColorPicker(
                "",
                selection: Binding(
                    get: { Color(hex: hex.wrappedValue) },
                    set: { hex.wrappedValue = $0.toHexString() }
                ),
                supportsOpacity: false
            )
            .labelsHidden()
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String, multiplier: Double = 1.0) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 12)).foregroundStyle(AuraTheme.textPrimary.opacity(0.9))
                Spacer()
                Text(String(format: format, value.wrappedValue * multiplier))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(AuraTheme.textSecondary)
            }
            Slider(value: value, in: range)
                .controlSize(.small)
        }
    }
}
