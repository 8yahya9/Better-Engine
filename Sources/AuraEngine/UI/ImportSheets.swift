import SwiftUI
import AppKit

/// Sheet for adding a Web Wallpaper (Online URL or Local HTML/CSS/JS/WebGL folder).
struct AddWebWallpaperSheet: View {
    @ObservedObject var library: LibraryManager
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Int = 0 // 0 = Online URL, 1 = Local HTML / Folder
    @State private var name: String = ""
    @State private var urlString: String = "https://"
    @State private var selectedLocalURL: URL? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "globe")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AuraTheme.textSecondary)
                Text("Add Web Wallpaper")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }

            Picker("Source", selection: $mode) {
                Text("Online URL").tag(0)
                Text("Local HTML / Folder").tag(1)
            }
            .pickerStyle(.segmented)

            TextField("Wallpaper Name (optional)", text: $name)
                .textFieldStyle(.roundedBorder)

            if mode == 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Webpage URL (HTML5, WebGL, Clock, Shadertoy, Dashboard)")
                        .font(.caption).foregroundStyle(.secondary)
                    TextField("https://example.com/live-scene", text: $urlString)
                        .textFieldStyle(.roundedBorder)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Choose a local `.html` file or a folder containing `index.html` (supports Wallpaper Engine web folders).")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("Choose HTML File or Folder…") {
                            let panel = NSOpenPanel()
                            panel.canChooseFiles = true
                            panel.canChooseDirectories = true
                            panel.allowsMultipleSelection = false
                            if panel.runModal() == .OK {
                                selectedLocalURL = panel.url
                                if name.isEmpty, let u = panel.url {
                                    name = u.deletingPathExtension().lastPathComponent
                                }
                            }
                        }
                        .buttonStyle(.bordered)

                        if let url = selectedLocalURL {
                            Text(url.lastPathComponent)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }

            Spacer()

            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Add & Apply") {
                    if mode == 0 {
                        let item = library.importWebURL(name: name, urlString: urlString)
                        library.applyWallpaper(item, toDisplayID: library.selectedDisplayID)
                    } else if let u = selectedLocalURL {
                        let item = library.importLocalWeb(url: u, name: name.isEmpty ? nil : name)
                        library.applyWallpaper(item, toDisplayID: library.selectedDisplayID)
                    }
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(mode == 0 ? urlString.count < 8 : selectedLocalURL == nil)
            }
        }
        .padding(20)
        .frame(width: 460, height: 270)
    }
}

/// Sheet for adding a macOS Application Wallpaper (Live App Window Mirror via ScreenCaptureKit OR Executable/Local Web App Process).
struct AddApplicationWallpaperSheet: View {
    @ObservedObject var library: LibraryManager
    @Environment(\.dismiss) private var dismiss

    @State private var mode: ApplicationSourceMode = .windowMirror
    @State private var name: String = ""

    // Window Mirror state
    @State private var windows: [AvailableAppWindow] = []
    @State private var selectedWindowID: UInt32? = nil
    @State private var permissionDenied: Bool = false
    @State private var isLoading: Bool = false

    // Process Runner state
    @State private var executablePath: String = ""
    @State private var arguments: String = ""
    @State private var webPreviewURL: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "macwindow")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AuraTheme.textSecondary)
                Text("Add Application Wallpaper")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }

            Picker("Mode", selection: $mode) {
                ForEach(ApplicationSourceMode.allCases) { m in
                    Text(m.displayName).tag(m)
                }
            }
            .pickerStyle(.segmented)

            TextField("Wallpaper Name (optional)", text: $name)
                .textFieldStyle(.roundedBorder)

            if mode == .windowMirror {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Mirror any open macOS app window onto your desktop via ScreenCaptureKit.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            loadWindows()
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                    }

                    if permissionDenied {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Screen Recording permission is needed to mirror live app windows.")
                                .font(.caption).foregroundStyle(.orange)
                            Button("Open Screen Recording Settings") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(10)
                        .background(Color.orange.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else if isLoading {
                        ProgressView("Scanning open windows…")
                            .frame(maxWidth: .infinity, minHeight: 140)
                    } else if windows.isEmpty {
                        Text("No open windows found. Open an app and click Refresh.")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 140)
                    } else {
                        List(windows, selection: $selectedWindowID) { win in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(win.appName).font(.subheadline.bold())
                                    Text(win.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text("\(win.width)×\(win.height)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .tag(win.id)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedWindowID = win.id
                                if name.isEmpty { name = "\(win.appName) Live" }
                            }
                        }
                        .frame(height: 165)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Run a macOS executable, script, or local app server on your desktop.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        TextField("Executable, script, or .app path (e.g. /usr/bin/top)", text: $executablePath)
                            .textFieldStyle(.roundedBorder)
                        Button("Browse…") {
                            let panel = NSOpenPanel()
                            panel.canChooseFiles = true
                            panel.canChooseDirectories = false
                            if panel.runModal() == .OK, let u = panel.url {
                                executablePath = u.path
                                if name.isEmpty { name = u.deletingPathExtension().lastPathComponent }
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                    TextField("Arguments (optional, e.g. -l 0)", text: $arguments)
                        .textFieldStyle(.roundedBorder)
                    TextField("Optional Local Web UI URL served by app (e.g. http://localhost:3000)", text: $webPreviewURL)
                        .textFieldStyle(.roundedBorder)
                }
            }

            Spacer()

            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Add & Apply") {
                    var cfg = ApplicationConfig(mode: mode)
                    if mode == .windowMirror, let win = windows.first(where: { $0.id == selectedWindowID }) {
                        cfg.targetAppName = win.appName
                        cfg.targetAppBundleID = win.bundleID
                        cfg.targetWindowTitle = win.title
                        cfg.targetWindowID = win.id
                    } else if mode == .localCommand {
                        cfg.executablePath = executablePath
                        cfg.arguments = arguments
                        cfg.webPreviewURL = webPreviewURL
                    }
                    let item = library.importApplicationWallpaper(name: name, config: cfg)
                    library.applyWallpaper(item, toDisplayID: library.selectedDisplayID)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(mode == .windowMirror ? selectedWindowID == nil : executablePath.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520, height: 390)
        .onAppear { loadWindows() }
    }

    private func loadWindows() {
        isLoading = true
        Task {
            let res = await WindowDiscoveryService.fetchAvailableWindows()
            await MainActor.run {
                self.windows = res.windows
                self.permissionDenied = res.permissionDenied
                self.isLoading = false
                if self.selectedWindowID == nil {
                    self.selectedWindowID = res.windows.first?.id
                }
            }
        }
    }
}
