import SwiftUI
import AppKit

/// Interactive 2D & 3D Scene Editor allowing users to layer custom images,
/// 3D WebGL shaders/geometry, particle systems, volumetric lighting, audio visualizers,
/// and custom JavaScript frame scripts with real-time preview.
struct SceneEditorView: View {
    @ObservedObject var library: LibraryManager
    @State var editingWallpaperID: UUID?
    @State var sceneName: String
    @State var sceneSubtitle: String
    @State var config: SceneConfig
    @State var previewSettings: WallpaperSettings
    let onClose: () -> Void

    enum EditorTab: String, CaseIterable, Identifiable {
        case backdrop = "Backdrop"
        case layer3D = "3D"
        case particles = "Particles"
        case lighting = "Lighting"
        case script = "Script"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .backdrop: return "photo"
            case .layer3D: return "cube"
            case .particles: return "aqi.medium"
            case .lighting: return "sun.max"
            case .script: return "chevron.left.forwardslash.chevron.right"
            }
        }
    }

    @State private var activeTab: EditorTab = .backdrop
    @State private var savedBanner: String? = nil

    private var hasMultiLayers: Bool {
        (config.layers?.isEmpty == false)
    }

    init(library: LibraryManager, sourceItem: WallpaperItem?, onClose: @escaping () -> Void) {
        self.library = library
        self.onClose = onClose
        if let item = sourceItem, item.type == .scene {
            _editingWallpaperID = State(initialValue: item.isBuiltIn ? nil : item.id)
            _sceneName = State(initialValue: item.isBuiltIn ? "\(item.name) Copy" : item.name)
            _sceneSubtitle = State(initialValue: item.subtitle)
            _config = State(initialValue: item.sceneConfig ?? SceneConfig())
            _previewSettings = State(initialValue: item.settings)
        } else {
            _editingWallpaperID = State(initialValue: nil)
            _sceneName = State(initialValue: "My Custom Scene")
            _sceneSubtitle = State(initialValue: "Custom 2D & 3D Interactive Scene")
            _config = State(initialValue: SceneConfig())
            _previewSettings = State(initialValue: WallpaperSettings())
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Toolbar
            HStack(spacing: 10) {
                Button(action: onClose) {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Library")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(AuraTheme.inputBackground)
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)

                TextField("Scene Name", text: $sceneName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(AuraTheme.inputBackground)
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .frame(maxWidth: 240)

                if let msg = savedBanner {
                    Text(msg)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(AuraTheme.statusGreen)
                        .transition(.opacity)
                }

                Spacer()

                Button {
                    let saved = library.saveSceneWallpaper(
                        name: sceneName,
                        subtitle: sceneSubtitle,
                        config: config,
                        existingID: editingWallpaperID
                    )
                    editingWallpaperID = saved.id
                    showBanner("Saved")
                } label: {
                    Text("Save")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5.5)
                        .background(AuraTheme.inputBackground)
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)

                Button {
                    let saved = library.saveSceneWallpaper(
                        name: sceneName,
                        subtitle: sceneSubtitle,
                        config: config,
                        existingID: editingWallpaperID
                    )
                    editingWallpaperID = saved.id
                    library.applyWallpaper(saved, toDisplayID: library.selectedDisplayID)
                    showBanner("Applied to Desktop")
                } label: {
                    Text("Save & Apply")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5.5)
                        .background(AuraTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AuraTheme.toolbarBackground)

            Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

            // Split Workspace: Live Interactive Preview + Controls Panel
            HStack(spacing: 0) {
                // Live Interactive Canvas Preview
                ZStack(alignment: .bottomLeading) {
                    LiveScenePreviewWrapper(sceneConfig: config, settings: previewSettings)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    HStack(spacing: 7) {
                        Image(systemName: "cursorarrow")
                            .font(.system(size: 10.5))
                        Text("Live Preview — move or click to test parallax & effects")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(Color.white.opacity(0.88))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.62))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .padding(12)
                }

                Rectangle().fill(AuraTheme.borderSubtle).frame(width: 1)

                // Right Controls Column
                VStack(spacing: 0) {
                    // Clean Custom 5-Tab Bar (never squishes or clips labels!)
                    HStack(spacing: 4) {
                        ForEach(EditorTab.allCases) { tab in
                            let selected = activeTab == tab
                            Button {
                                activeTab = tab
                            } label: {
                                VStack(spacing: 3) {
                                    Image(systemName: tab.icon)
                                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                    Text(tab.rawValue)
                                        .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(selected ? AuraTheme.textPrimary : AuraTheme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(selected ? Color.white.opacity(0.11) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                .contentShape(RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                    .background(AuraTheme.toolbarBackground)

                    Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            switch activeTab {
                            case .backdrop:
                                backdropControls
                            case .layer3D:
                                layer3DControls
                            case .particles:
                                particleControls
                            case .lighting:
                                lightingAndAudioControls
                            case .script:
                                scriptControls
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(width: 340)
                .background(AuraTheme.inspectorBackground)
            }
        }
        .background(AuraTheme.windowBackground)
    }

    // MARK: - Tab 1: Backdrop

    private var backdropControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            if hasMultiLayers, let layers = config.layers {
                sectionHeader("Multi-Layer Scene")
                VStack(alignment: .leading, spacing: 8) {
                    Text("This scene uses \(layers.count) imported layers with per-layer depth parallax.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AuraTheme.textSecondary)

                    editorSlider("Mouse Parallax Depth", value: $config.imageParallax, range: 0...60, unit: " px")

                    Button {
                        config.layers = nil
                    } label: {
                        Text("Switch to Single Image / Gradient")
                            .font(.system(size: 11.5, weight: .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(AuraTheme.inputBackground)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(AuraTheme.cardBackground)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            sectionHeader("Custom Image")

            HStack(spacing: 8) {
                Button {
                    pickBackgroundImage()
                } label: {
                    Label("Choose Image…", systemImage: "photo.badge.plus")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AuraTheme.inputBackground)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                if config.backgroundImagePath != nil {
                    Button {
                        config.backgroundImagePath = nil
                    } label: {
                        Text("Clear")
                            .font(.system(size: 12))
                            .foregroundStyle(AuraTheme.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(AuraTheme.inputBackground)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }

            if let path = config.backgroundImagePath {
                Text(URL(fileURLWithPath: path).lastPathComponent)
                    .font(.system(size: 11))
                    .foregroundStyle(AuraTheme.textSecondary)
                    .lineLimit(1)
                editorSlider("Mouse Parallax Depth", value: $config.imageParallax, range: 0...65, unit: " px")
                editorSlider("Ambient Breathing", value: $config.imageBreathing, range: 0...0.06, unit: "")
            }

            Toggle("Interactive Water Ripples", isOn: $config.waterRipples)
                .font(.system(size: 12))

            Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

            sectionHeader("Gradient Backdrop")
            if hasMultiLayers || config.backgroundImagePath != nil {
                Text("Clear the image or multi-layer backdrop above to reveal the gradient.")
                    .font(.system(size: 11))
                    .foregroundStyle(AuraTheme.textTertiary)
            }

            hexColorPicker("Color A", hex: $config.gradientColorA)
            hexColorPicker("Color B", hex: $config.gradientColorB)
            hexColorPicker("Color C", hex: $config.gradientColorC)
            editorSlider("Gradient Angle", value: $config.gradientAngle, range: 0...360, unit: "°")
        }
    }

    // MARK: - Tab 2: 3D Engine

    private var layer3DControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("3D Scene Mode")

            // Clean full-width selectable mode list (zero dropdown clipping!)
            VStack(spacing: 4) {
                ForEach(Scene3DMode.allCases) { mode in
                    let isSelected = config.mode3D == mode
                    Button {
                        config.mode3D = mode
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 12))
                                .foregroundStyle(isSelected ? AuraTheme.accent : AuraTheme.textTertiary)
                            Text(mode.displayName)
                                .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                                .foregroundStyle(isSelected ? AuraTheme.textPrimary : AuraTheme.textSecondary)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6.5)
                        .background(isSelected ? Color.white.opacity(0.08) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
            .background(AuraTheme.cardBackground)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AuraTheme.borderSubtle, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            if config.mode3D != .none {
                Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)
                sectionHeader("3D Appearance & Motion")

                hexColorPicker("Primary Color", hex: $config.primaryColor)
                hexColorPicker("Secondary Color", hex: $config.secondaryColor)
                hexColorPicker("Accent Color", hex: $config.accentColor)

                editorSlider("Animation Speed", value: $config.speed3D, range: 0.1...2.5, unit: "x")
                editorSlider("Camera Parallax", value: $config.cameraParallax, range: 0.0...1.5, unit: "")
            }

            Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

            Toggle("Show Clock Overlay", isOn: $config.showClockWidget)
                .font(.system(size: 12))
        }
    }

    // MARK: - Tab 3: Particles

    private var particleControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Particle System")

            VStack(alignment: .leading, spacing: 5) {
                Text("Preset")
                    .font(.system(size: 11.5))
                    .foregroundStyle(AuraTheme.textSecondary)
                Picker("", selection: $config.particlePreset) {
                    ForEach(ParticlePreset.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if config.particlePreset != .none {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Count").font(.system(size: 12))
                        Spacer()
                        Text("\(config.particleCount)")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(AuraTheme.textSecondary)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(config.particleCount) },
                            set: { config.particleCount = Int($0) }
                        ),
                        in: 10...300, step: 5
                    )
                    .controlSize(.small)
                }

                hexColorPicker("Particle Color", hex: $config.particleColor)
                editorSlider("Speed", value: $config.particleSpeed, range: 0.2...2.5, unit: "x")
                editorSlider("Size", value: $config.particleSize, range: 0.4...2.4, unit: "x")
                editorSlider("Mouse Force", value: $config.particleMouseForce, range: 0.0...1.5, unit: "")
            }
        }
    }

    // MARK: - Tab 4: Lighting & Audio

    private var lightingAndAudioControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Dynamic Lighting")

            Toggle("Ambient Light Orbs", isOn: $config.lightingEnabled)
                .font(.system(size: 12))
            if config.lightingEnabled {
                Stepper("Light Orbs: \(config.lightOrbCount)", value: $config.lightOrbCount, in: 0...6)
                    .font(.system(size: 12))
                editorSlider("Intensity", value: $config.lightIntensity, range: 0.1...1.2, unit: "")
            }

            Toggle("Cursor Glow", isOn: $config.cursorGlowEnabled)
                .font(.system(size: 12))
            if config.cursorGlowEnabled {
                hexColorPicker("Glow Color", hex: $config.cursorGlowColor)
                editorSlider("Glow Radius", value: $config.cursorGlowRadius, range: 80...500, unit: " px")
            }

            editorSlider("Edge Vignette", value: $config.vignetteStrength, range: 0.0...0.9, unit: "")

            Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

            sectionHeader("Audio Reactivity")

            Toggle("Audio Reactive Motion & Glow", isOn: $config.audioReactive)
                .font(.system(size: 12))
            if config.audioReactive {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Visualizer Style")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AuraTheme.textSecondary)
                    Picker("", selection: $config.visualizerStyle) {
                        ForEach(AudioVisualizerStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                editorSlider("Sensitivity", value: $config.audioSensitivity, range: 0.2...2.5, unit: "x")
            }
        }
    }

    // MARK: - Tab 5: Custom Script

    private var scriptControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Custom JavaScript Layer")
            Toggle("Enable Frame Script", isOn: $config.customScriptEnabled)
                .font(.system(size: 12))
            Text("Runs every frame with `ctx` (Canvas 2D) and `state` (`time`, `dt`, `width`, `height`, `mouse`, `audioLevel`, `bands`).")
                .font(.system(size: 11))
                .foregroundStyle(AuraTheme.textSecondary)

            TextEditor(text: $config.customScript)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(minHeight: 280)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(AuraTheme.inputBackground)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(AuraTheme.borderSubtle))
        }
    }

    // MARK: - Helpers

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(AuraTheme.textTertiary)
    }

    private func hexColorPicker(_ label: String, hex: Binding<String>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(AuraTheme.textPrimary.opacity(0.9))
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

    private func editorSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(AuraTheme.textPrimary.opacity(0.9))
                Spacer()
                Text(String(format: "%.2f%@", value.wrappedValue, unit))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(AuraTheme.textSecondary)
            }
            Slider(value: value, in: range)
                .controlSize(.small)
        }
    }

    private func pickBackgroundImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            config.layers = nil // Switch from multi-layer Steam scene so the chosen custom image is shown!
            config.backgroundImagePath = url.path
        }
    }

    private func showBanner(_ text: String) {
        withAnimation { savedBanner = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { savedBanner = nil }
        }
    }
}
