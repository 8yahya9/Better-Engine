import Foundation
import AppKit
import ScreenCaptureKit
import CoreMedia
import CoreVideo
import WebKit

/// Renders Application Wallpapers on macOS via two native modes:
/// 1. Live Window Mirror (`ScreenCaptureKit` `SCStream`): Mirrors any running macOS application window directly onto the desktop background.
/// 2. Executable / Local Web App Process: Launches a local macOS executable/script/app and optionally displays its web UI or live output on the desktop.
final class AppWallpaperView: NSView, WallpaperRendererView, SCStreamOutput, SCStreamDelegate {
    private let appConfig: ApplicationConfig
    private var wallpaperSettings: WallpaperSettings
    private var isPaused = false

    // ScreenCaptureKit Window Mirror
    private var stream: SCStream?
    private let videoSampleQueue = DispatchQueue(label: "com.auraengine.appmirror.queue", qos: .userInteractive)
    private let mirrorLayer = CALayer()
    private var statusLabel: NSTextField?

    // Local Process Runner
    private var runningProcess: Process?
    private var webPreview: WKWebView?
    private var terminalOutputView: NSTextView?

    init(frame: NSRect, appConfig: ApplicationConfig, settings: WallpaperSettings) {
        self.appConfig = appConfig
        self.wallpaperSettings = settings
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.12, alpha: 1.0).cgColor

        switch appConfig.mode {
        case .windowMirror:
            setupMirrorLayer()
            startWindowCapture()
        case .localCommand:
            startLocalProcess()
        }
        applySettings(settings)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mirrorLayer.frame = bounds
        CATransaction.commit()
    }

    private func setupMirrorLayer() {
        mirrorLayer.frame = bounds
        mirrorLayer.contentsGravity = .resizeAspectFill
        layer?.addSublayer(mirrorLayer)
    }

    private func showStatusOverlay(_ text: String) {
        DispatchQueue.main.async {
            if self.statusLabel == nil {
                let lbl = NSTextField(labelWithString: text)
                lbl.textColor = NSColor.white.withAlphaComponent(0.75)
                lbl.font = NSFont.systemFont(ofSize: 18, weight: .medium)
                lbl.alignment = .center
                lbl.lineBreakMode = .byWordWrapping
                lbl.maximumNumberOfLines = 4
                lbl.translatesAutoresizingMaskIntoConstraints = false
                self.addSubview(lbl)
                NSLayoutConstraint.activate([
                    lbl.centerXAnchor.constraint(equalTo: self.centerXAnchor),
                    lbl.centerYAnchor.constraint(equalTo: self.centerYAnchor),
                    lbl.widthAnchor.constraint(lessThanOrEqualTo: self.widthAnchor, multiplier: 0.7)
                ])
                self.statusLabel = lbl
            } else {
                self.statusLabel?.stringValue = text
                self.statusLabel?.isHidden = false
            }
        }
    }

    private func hideStatusOverlay() {
        DispatchQueue.main.async {
            self.statusLabel?.isHidden = true
        }
    }

    private func startWindowCapture() {
        Task { [weak self] in
            guard let self = self else { return }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                // Match by windowID first, then fallback to app bundle ID / name
                let targetWindow = content.windows.first(where: { $0.windowID == self.appConfig.targetWindowID })
                    ?? content.windows.first(where: {
                        if !self.appConfig.targetAppBundleID.isEmpty {
                            return $0.owningApplication?.bundleIdentifier == self.appConfig.targetAppBundleID && ($0.frame.width > 120)
                        }
                        return $0.owningApplication?.applicationName == self.appConfig.targetAppName && ($0.frame.width > 120)
                    })

                guard let win = targetWindow else {
                    self.showStatusOverlay("Waiting for application window:\n\(self.appConfig.targetAppName.isEmpty ? "Selected App" : self.appConfig.targetAppName)\nOpen the app to mirror it on your desktop.")
                    return
                }

                let filter = SCContentFilter(desktopIndependentWindow: win)
                let cfg = SCStreamConfiguration()
                cfg.width = max(640, Int(win.frame.width * 2))
                cfg.height = max(360, Int(win.frame.height * 2))
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(15, self.wallpaperSettings.fpsLimit)))
                cfg.showsCursor = false
                cfg.queueDepth = 3

                let newStream = SCStream(filter: filter, configuration: cfg, delegate: self)
                try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.videoSampleQueue)
                try await newStream.startCapture()
                self.stream = newStream
                self.hideStatusOverlay()
            } catch {
                self.showStatusOverlay("Screen Recording permission required for Live App Window Mirror.\nGrant permission in System Settings → Privacy & Security → Screen Recording.")
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, !isPaused, sampleBuffer.isValid else { return }
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // IOSurface-backed CVPixelBuffer renders directly on CALayer with zero CPU copy!
        if let surface = CVPixelBufferGetIOSurface(imageBuffer)?.takeUnretainedValue() {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.mirrorLayer.contents = surface
                CATransaction.commit()
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        showStatusOverlay("Application window closed or capture stopped.")
    }

    private func startLocalProcess() {
        let exec = appConfig.executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !exec.isEmpty {
            let proc = Process()
            if exec.hasSuffix(".app") {
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                proc.arguments = [exec]
            } else {
                proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
                let fullCmd = appConfig.arguments.isEmpty ? "\"\(exec)\"" : "\"\(exec)\" \(appConfig.arguments)"
                proc.arguments = ["-lc", fullCmd]
            }
            if !appConfig.workingDirectory.isEmpty {
                proc.currentDirectoryURL = URL(fileURLWithPath: appConfig.workingDirectory)
            }

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe

            // If no web preview URL is specified, display live styled terminal output as desktop canvas
            if appConfig.webPreviewURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                setupTerminalBackdrop()
                pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                    let data = handle.availableData
                    if let str = String(data: data, encoding: .utf8), !str.isEmpty {
                        DispatchQueue.main.async {
                            guard let tv = self?.terminalOutputView else { return }
                            tv.string += str
                            if tv.string.count > 12000 {
                                tv.string = String(tv.string.suffix(8000))
                            }
                            tv.scrollToEndOfDocument(nil)
                        }
                    }
                }
            }

            do {
                try proc.run()
                self.runningProcess = proc
            } catch {
                showStatusOverlay("Failed to launch process: \(error.localizedDescription)")
            }
        }

        // If user also provided a local web UI URL served by the app/process, render it on desktop
        let previewStr = appConfig.webPreviewURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !previewStr.isEmpty, let url = URL(string: previewStr) {
            let cfg = WKWebViewConfiguration()
            cfg.mediaTypesRequiringUserActionForPlayback = []
            let wv = WKWebView(frame: bounds, configuration: cfg)
            wv.autoresizingMask = [.width, .height]
            wv.setValue(false, forKey: "drawsBackground")
            addSubview(wv)
            self.webPreview = wv
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                wv.load(URLRequest(url: url))
            }
        }
    }

    private func setupTerminalBackdrop() {
        let scroll = NSScrollView(frame: bounds.insetBy(dx: 32, dy: 32))
        scroll.autoresizingMask = [.width, .height]
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        let tv = NSTextView(frame: scroll.bounds)
        tv.isEditable = false
        tv.isSelectable = false
        tv.drawsBackground = false
        tv.textColor = NSColor(calibratedRed: 0.45, green: 0.96, blue: 0.72, alpha: 0.85)
        tv.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        tv.string = "● Better Engine Process Wallpaper: \(appConfig.executablePath)\n\n"
        scroll.documentView = tv
        addSubview(scroll)
        self.terminalOutputView = tv
    }

    func applySettings(_ settings: WallpaperSettings) {
        self.wallpaperSettings = settings
        switch settings.scaling {
        case .fill: mirrorLayer.contentsGravity = .resizeAspectFill
        case .fit: mirrorLayer.contentsGravity = .resizeAspect
        case .stretch: mirrorLayer.contentsGravity = .resize
        }
        mirrorLayer.opacity = Float(settings.opacity)
        alphaValue = CGFloat(settings.opacity)
    }

    func setPaused(_ paused: Bool) {
        self.isPaused = paused
    }

    func setMuted(_ muted: Bool) {}
    func sendMouse(normX: Double, normY: Double, isDown: Bool, isClick: Bool) {}
    func sendAudio(level: Float, bands: [Float]) {}

    func teardown() {
        if let s = stream {
            Task { try? await s.stopCapture() }
            stream = nil
        }
        if let p = runningProcess, p.isRunning {
            p.terminate()
        }
        runningProcess = nil
        webPreview?.stopLoading()
        webPreview?.removeFromSuperview()
        webPreview = nil
    }
}

/// Helper to query currently open macOS application windows for the Application Wallpaper picker
struct AvailableAppWindow: Identifiable, Hashable {
    let id: UInt32
    let appName: String
    let bundleID: String
    let title: String
    let width: Int
    let height: Int
}

enum WindowDiscoveryService {
    static func fetchAvailableWindows() async -> (windows: [AvailableAppWindow], permissionDenied: Bool) {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            let myBundle = Bundle.main.bundleIdentifier ?? ""
            let results: [AvailableAppWindow] = content.windows.compactMap { win in
                guard let app = win.owningApplication else { return nil }
                if app.bundleIdentifier == myBundle { return nil }
                if app.bundleIdentifier == "com.apple.dock" || app.bundleIdentifier == "com.apple.WindowManager" { return nil }
                if win.frame.width < 150 || win.frame.height < 120 { return nil }
                let title = (win.title?.isEmpty == false) ? win.title! : app.applicationName
                return AvailableAppWindow(
                    id: win.windowID,
                    appName: app.applicationName,
                    bundleID: app.bundleIdentifier,
                    title: title,
                    width: Int(win.frame.width),
                    height: Int(win.frame.height)
                )
            }
            return (results, false)
        } catch {
            return ([], true)
        }
    }
}
