import SwiftUI

struct InspectorView: View {
    @ObservedObject var library: LibraryManager
    let onOpenSceneEditor: (WallpaperItem) -> Void

    private var selectedItem: WallpaperItem? {
        library.wallpaper(for: library.selectedWallpaperID)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let item = selectedItem {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Clean 16:10 Preview Box
                        VStack(alignment: .leading, spacing: 8) {
                            GeometryReader { geo in
                                if item.type == .scene, let cfg = item.sceneConfig {
                                    LiveScenePreviewWrapper(sceneConfig: cfg, settings: item.settings)
                                        .frame(width: geo.size.width, height: geo.size.height)
                                } else if let thumb = item.thumbnailPath, let img = NSImage(contentsOfFile: thumb) {
                                    Image(nsImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: geo.size.width, height: geo.size.height)
                                        .clipped()
                                } else {
                                    ZStack {
                                        Color(hex: "#202126")
                                        Image(systemName: item.type.iconName)
                                            .font(.system(size: 28, weight: .light))
                                            .foregroundStyle(AuraTheme.textTertiary)
                                    }
                                    .frame(width: geo.size.width, height: geo.size.height)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 148)
                            .clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(AuraTheme.borderSubtle, lineWidth: 1))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(AuraTheme.textPrimary)
                                    .lineLimit(2)
                                Text(item.subtitle.isEmpty ? item.type.displayName : item.subtitle)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(AuraTheme.textSecondary)
                                    .lineLimit(2)
                            }
                        }

                        // Primary Actions
                        VStack(spacing: 8) {
                            if !library.settings.cloneAcrossAllDisplays {
                                Picker("Display", selection: $library.selectedDisplayID) {
                                    Text("All Displays").tag(String?.none)
                                    ForEach(NSScreen.screens, id: \.auraDisplayID) { screen in
                                        Text(screen.auraDisplayLabel).tag(String?.some(screen.auraDisplayID))
                                    }
                                }
                                .pickerStyle(.menu)
                            }

                            Button {
                                library.applyWallpaper(item, toDisplayID: library.selectedDisplayID)
                            } label: {
                                Text("Apply to Desktop")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(AuraTheme.accent)
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)

                            if item.type == .scene {
                                Button {
                                    onOpenSceneEditor(item)
                                } label: {
                                    Label("Customize in Scene Editor", systemImage: "slider.horizontal.3")
                                        .font(.system(size: 12, weight: .medium))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(AuraTheme.inputBackground)
                                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                                        .clipShape(RoundedRectangle(cornerRadius: 7))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

                        // Playback & Display Controls
                        VStack(alignment: .leading, spacing: 11) {
                            sectionTitle("Playback")

                            if item.type == .video || item.type == .application {
                                Picker("Scaling", selection: binding(for: item, keyPath: \.scaling)) {
                                    ForEach(ScalingMode.allCases) { mode in
                                        Text(mode.displayName).tag(mode)
                                    }
                                }
                                .font(.system(size: 12))
                            }

                            if item.type == .video || item.type == .scene {
                                sliderRow(
                                    title: "Speed",
                                    value: binding(for: item, keyPath: \.playbackRate),
                                    range: 0.25...2.0,
                                    formatted: String(format: "%.2fx", item.settings.playbackRate)
                                )
                            }

                            if item.type == .video || item.type == .web {
                                Toggle("Mute Audio", isOn: binding(for: item, keyPath: \.isMuted))
                                    .font(.system(size: 12))
                                if !item.settings.isMuted {
                                    sliderRow(
                                        title: "Volume",
                                        value: binding(for: item, keyPath: \.volume),
                                        range: 0.0...1.0,
                                        formatted: "\(Int(item.settings.volume * 100))%"
                                    )
                                }
                            }

                            if item.type == .scene || item.type == .web {
                                VStack(alignment: .leading, spacing: 5) {
                                    // Clear native mouse support indicator
                                    let nativeSupport = item.hasNativeMouseTracking ?? false
                                    HStack(spacing: 6) {
                                        Image(systemName: nativeSupport ? "cursorarrow.motionlines" : "cursorarrow")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(nativeSupport ? AuraTheme.statusGreen : AuraTheme.textTertiary)
                                        Text(nativeSupport ? "Native mouse tracking detected" : "No native mouse tracking")
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(nativeSupport ? AuraTheme.statusGreen : AuraTheme.textTertiary)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(Color.white.opacity(0.04))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))

                                    Toggle("Mouse Tracking / Parallax", isOn: binding(for: item, keyPath: \.mouseInteractive))
                                        .font(.system(size: 12))
                                    Text(item.settings.mouseInteractive
                                         ? "Tracks cursor movement for this wallpaper."
                                         : "Off (0% cursor overhead). Turn on to force parallax.")
                                        .font(.system(size: 10))
                                        .foregroundStyle(AuraTheme.textTertiary)
                                }
                                if item.type == .scene,
                                   let cfg = item.sceneConfig,
                                   ((cfg.layers?.contains(where: { !($0.effects?.isEmpty ?? true) }) == true) || !(cfg.steamParticles?.isEmpty ?? true)) {
                                    Toggle("Steam Scene Effects & Particles", isOn: Binding(
                                        get: { item.settings.enableSteamEffects ?? true },
                                        set: { newVal in
                                            var copy = item
                                            copy.settings.enableSteamEffects = newVal
                                            library.updateWallpaper(copy)
                                        }
                                    ))
                                    .font(.system(size: 12))
                                }

                                Toggle("Audio Reactivity", isOn: binding(for: item, keyPath: \.audioReactive))
                                    .font(.system(size: 12))

                                Picker("Frame Rate", selection: binding(for: item, keyPath: \.fpsLimit)) {
                                    Text("15 FPS (Eco)").tag(15)
                                    Text("30 FPS (Balanced)").tag(30)
                                    Text("60 FPS (Smooth)").tag(60)
                                }
                                .font(.system(size: 12))
                            }
                        }

                        Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

                        // Appearance Adjustments
                        VStack(alignment: .leading, spacing: 11) {
                            sectionTitle("Appearance")

                            sliderRow(
                                title: "Brightness",
                                value: binding(for: item, keyPath: \.brightness),
                                range: 0.25...1.6,
                                formatted: "\(Int(item.settings.brightness * 100))%"
                            )
                            sliderRow(
                                title: "Saturation",
                                value: binding(for: item, keyPath: \.saturation),
                                range: 0.0...2.0,
                                formatted: "\(Int(item.settings.saturation * 100))%"
                            )
                            sliderRow(
                                title: "Blur",
                                value: binding(for: item, keyPath: \.blurRadius),
                                range: 0.0...20.0,
                                formatted: String(format: "%.0f px", item.settings.blurRadius)
                            )
                            sliderRow(
                                title: "Opacity",
                                value: binding(for: item, keyPath: \.opacity),
                                range: 0.2...1.0,
                                formatted: "\(Int(item.settings.opacity * 100))%"
                            )

                            Button("Reset Adjustments") {
                                var copy = item
                                copy.settings = WallpaperSettings()
                                library.updateWallpaper(copy)
                            }
                            .buttonStyle(.link)
                            .font(.system(size: 11.5))
                        }

                        if !item.isBuiltIn {
                            Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)
                            Button {
                                library.deleteWallpaper(item)
                            } label: {
                                Label("Remove Wallpaper", systemImage: "trash")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color(hex: "#f87171"))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(Color.white.opacity(0.04))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(AuraTheme.textTertiary)
                    Text("Select a wallpaper")
                        .font(.system(size: 12.5))
                        .foregroundStyle(AuraTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 275)
        .background(AuraTheme.inspectorBackground)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(AuraTheme.textTertiary)
    }

    private func binding<T>(for item: WallpaperItem, keyPath: WritableKeyPath<WallpaperSettings, T>) -> Binding<T> {
        Binding(
            get: { item.settings[keyPath: keyPath] },
            set: { newValue in
                var copy = item
                copy.settings[keyPath: keyPath] = newValue
                library.updateWallpaper(copy)
            }
        )
    }

    private func sliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>, formatted: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(AuraTheme.textPrimary.opacity(0.9))
                Spacer()
                Text(formatted)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(AuraTheme.textSecondary)
            }
            Slider(value: value, in: range)
                .controlSize(.small)
        }
    }
}
