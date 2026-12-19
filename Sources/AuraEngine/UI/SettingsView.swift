import SwiftUI

struct SettingsView: View {
    @ObservedObject var library: LibraryManager
    @ObservedObject var powerMonitor = PowerAndFocusMonitor.shared
    @ObservedObject var audioAnalyzer = AudioAnalyzer.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Engine Settings & Performance")
                    .font(.title2.bold())

                // Displays
                settingsCard(title: "Displays & Multi-Monitor", icon: "display.2") {
                    Toggle("Clone same wallpaper across all displays", isOn: binding(\.cloneAcrossAllDisplays))
                    Toggle(
                        "Sync static macOS wallpaper across Spaces (tear-free Mission Control & swipes)",
                        isOn: Binding(
                            get: { library.settings.syncStaticWallpaperForMissionControl ?? true },
                            set: { newVal in
                                library.updateSettings { $0.syncStaticWallpaperForMissionControl = newVal }
                                if newVal, let active = library.wallpaper(for: library.settings.masterWallpaperID) {
                                    library.syncStaticDesktopBackdrop(for: active)
                                }
                            }
                        )
                    )
                    Text("Exports a crisp full-resolution still of your live wallpaper to each Desktop Space so 3-finger Space swipes and Mission Control thumbnails blend seamlessly.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if library.settings.originalSystemWallpaperPath != nil {
                        Button("Restore Original macOS Wallpaper") {
                            library.updateSettings { $0.syncStaticWallpaperForMissionControl = false }
                            library.restoreOriginalSystemWallpaper()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Text("Connected Displays: \(NSScreen.screens.count)")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(NSScreen.screens, id: \.auraDisplayID) { screen in
                        HStack {
                            Image(systemName: "desktopcomputer")
                            Text(screen.auraDisplayLabel)
                            Spacer()
                            if let wp = library.resolvedWallpaper(for: screen.auraDisplayID) {
                                Text(wp.name)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                // Smart Auto-Pause & Power
                settingsCard(title: "Smart Auto-Pause & Battery", icon: "bolt.shield") {
                    Picker("When another app is Fullscreen", selection: binding(\.onFullscreenApp)) {
                        ForEach(PauseBehavior.allCases) { b in Text(b.displayName).tag(b) }
                    }
                    Picker("When running on Battery Power", selection: binding(\.onBatteryPower)) {
                        ForEach(PauseBehavior.allCases) { b in Text(b.displayName).tag(b) }
                    }
                    Picker("When macOS Low Power Mode is On", selection: binding(\.onLowPowerMode)) {
                        ForEach(PauseBehavior.allCases) { b in Text(b.displayName).tag(b) }
                    }
                    Toggle("Pause automatically when screen sleeps or locks", isOn: binding(\.pauseWhenScreenLocked))
                    Toggle(
                        "Enable mouse tracking (only when active wallpaper uses it)",
                        isOn: Binding(
                            get: { library.settings.allowMouseTracking ?? true },
                            set: { newVal in library.updateSettings { $0.allowMouseTracking = newVal } }
                        )
                    )

                    Divider()
                    HStack(spacing: 16) {
                        statusPill("Power", powerMonitor.isOnBattery ? "Battery" : "AC Power", color: powerMonitor.isOnBattery ? .orange : .green)
                        statusPill("Low Power", powerMonitor.isLowPowerMode ? "Active" : "Off", color: powerMonitor.isLowPowerMode ? .yellow : .secondary)
                        statusPill("Engine", library.isAutoPaused ? (library.pauseReason ?? "Paused") : "Running", color: library.isAutoPaused ? .orange : .green)
                    }
                }

                // Audio Reactivity
                settingsCard(title: "Audio Reactivity Engine", icon: "waveform") {
                    Picker("Audio Source", selection: binding(\.audioInputMode)) {
                        ForEach(AudioInputMode.allCases) { m in Text(m.displayName).tag(m) }
                    }
                    Text("Tip: For reacting to system music on macOS (Spotify/Apple Music), install a free virtual loopback device like BlackHole 2ch and set it as input, or use Ambient Pulse for zero-setup motion.")
                        .font(.caption).foregroundStyle(.secondary)

                    if audioAnalyzer.permissionDenied && library.settings.audioInputMode == .liveInput {
                        Text("Microphone access was denied — falling back to Ambient Pulse. Enable in System Settings → Privacy & Security → Microphone.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }

                // Playlist Slideshow
                settingsCard(title: "Wallpaper Playlist / Slideshow", icon: "rectangle.stack.badge.play") {
                    Toggle("Automatically cycle through favorite wallpapers", isOn: binding(\.playlistEnabled))
                    if library.settings.playlistEnabled {
                        Picker("Switch Interval", selection: binding(\.playlistIntervalMinutes)) {
                            Text("Every 1 minute").tag(1.0)
                            Text("Every 5 minutes").tag(5.0)
                            Text("Every 15 minutes").tag(15.0)
                            Text("Every 30 minutes").tag(30.0)
                            Text("Every 60 minutes").tag(60.0)
                        }
                        Toggle("Shuffle order", isOn: binding(\.playlistShuffle))
                        Button("Skip to Next Wallpaper Now") {
                            library.advancePlaylist()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 720, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AuraTheme.windowBackground)
    }

    private func binding<T>(_ keyPath: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { library.settings[keyPath: keyPath] },
            set: { newValue in
                library.updateSettings { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    private func settingsCard<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(AuraTheme.textPrimary)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AuraTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AuraTheme.borderSubtle))
    }

    private func statusPill(_ title: String, _ value: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text("\(title):").font(.caption).foregroundStyle(.secondary)
            Text(value).font(.caption.bold())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.06))
        .clipShape(Capsule())
    }
}
