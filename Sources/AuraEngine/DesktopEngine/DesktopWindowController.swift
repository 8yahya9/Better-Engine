import Foundation
import AppKit
import SwiftUI

/// Borderless desktop-level NSWindow positioned strictly above the static macOS wallpaper
/// and strictly below Finder desktop icons across all Desktop Spaces.
/// Must be a plain `NSWindow` (NOT `NSPanel`) with `.stationary` + `.fullScreenNone` + `orderBack(nil)`
/// so macOS Mission Control never shrinks it into a floating box and never shows it over Fullscreen apps.
final class DesktopWallpaperWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(for screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // Exact kCGDesktopWindowLevel (-2147483623):
        // Strictly ABOVE macOS Dock Wallpaper (-2147483624) & WallpaperAgent (-2147483625),
        // and strictly BELOW Dock's Mission Control Space layer (-2147483622) & Finder icons (-2147483603)!
        let desktopLevel = Int(CGWindowLevelForKey(.desktopWindow))
        self.level = NSWindow.Level(rawValue: desktopLevel)
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        self.canHide = false
        self.hidesOnDeactivate = false
        self.isExcludedFromWindowsMenu = true
        self.isOpaque = true
        self.backgroundColor = .black
        self.hasShadow = false
        self.isMovable = false
        self.isMovableByWindowBackground = false
        self.ignoresMouseEvents = true
        self.isReleasedWhenClosed = false
        self.animationBehavior = .none
        self.setFrame(screen.frame, display: true)
    }
}

/// Manages active desktop wallpaper windows across all connected displays.
final class DesktopWindowController: ObservableObject {
    static let shared = DesktopWindowController()

    private struct ActiveDisplayEntry {
        let window: DesktopWallpaperWindow
        let container: NSView
        var renderer: WallpaperRendererView?
        let widgetOverlay: NSHostingView<RainmeterDesktopOverlayView>
        var wallpaperID: UUID?
        var mouseTrackingEnabled: Bool = false
    }

    private var entries: [String: ActiveDisplayEntry] = [:]
    private var isPaused: Bool = false
    private var isMuted: Bool = false
    private var globalMouseTrackingAllowed: Bool = true
    private var isMouseMonitorRunning: Bool = false
    private var screenObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    private var spaceSyncWorkItem: DispatchWorkItem?

    // Callback to look up what wallpaper should be displayed on a screen when displays reconnect
    var resolveWallpaperForScreen: ((String) -> WallpaperItem?)?

    private init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.syncScreens()
        }

        // Never pause/resume or reorder windows mid-Space-transition!
        // Only sync the static backdrop after macOS's Space transition animation has completely settled.
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.schedulePostTransitionSpaceSync()
        }

        GlobalMouseMonitor.shared.onMouseEvent = { [weak self] payload in
            self?.entries[payload.screenID]?.renderer?.sendMouse(
                normX: payload.normX,
                normY: payload.normY,
                isDown: payload.isDown,
                isClick: payload.isClick
            )
        }

        AudioAnalyzer.shared.onAudioFrame = { [weak self] level, bands in
            guard let self = self, !self.isPaused else { return }
            for entry in self.entries.values {
                entry.renderer?.sendAudio(level: level, bands: bands)
            }
        }
    }

    func start() {
        globalMouseTrackingAllowed = LibraryManager.shared.settings.allowMouseTracking ?? true
        AudioAnalyzer.shared.start()
        syncScreens()
        refreshMouseMonitorState()
    }

    func stopAll() {
        stopMouseMonitorIfNeeded()
        AudioAnalyzer.shared.pause()
        for (_, entry) in entries {
            entry.renderer?.teardown()
            entry.window.orderOut(nil)
            entry.window.close()
        }
        entries.removeAll()
    }

    func setGlobalMouseTrackingAllowed(_ allowed: Bool) {
        globalMouseTrackingAllowed = allowed
        refreshMouseMonitorState()
    }

    private func refreshMouseMonitorState() {
        let anyNeedsMouse = globalMouseTrackingAllowed && !isPaused && entries.values.contains(where: { $0.mouseTrackingEnabled })
        if anyNeedsMouse && !isMouseMonitorRunning {
            GlobalMouseMonitor.shared.start()
            isMouseMonitorRunning = true
        } else if !anyNeedsMouse && isMouseMonitorRunning {
            GlobalMouseMonitor.shared.stop()
            isMouseMonitorRunning = false
        }
    }

    private func stopMouseMonitorIfNeeded() {
        if isMouseMonitorRunning {
            GlobalMouseMonitor.shared.stop()
            isMouseMonitorRunning = false
        }
    }

    private static func wallpaperUsesMouse(_ item: WallpaperItem) -> Bool {
        guard item.settings.mouseInteractive else { return false }
        return item.type == .scene || item.type == .web
    }

    private func schedulePostTransitionSpaceSync() {
        spaceSyncWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard self != nil else { return }
            guard !PowerAndFocusMonitor.shared.isFullscreenAppActive else { return }
            // Keep each visited Desktop Space's static macOS backdrop matched after transition settles
            LibraryManager.shared.syncCurrentSpaceStaticBackdrop()
        }
        spaceSyncWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: work)
    }

    func syncScreens() {
        let currentScreens = NSScreen.screens
        let currentIDs = Set(currentScreens.map { $0.auraDisplayID })

        // Remove disconnected displays
        for (id, entry) in entries where !currentIDs.contains(id) {
            entry.renderer?.teardown()
            entry.window.orderOut(nil)
            entry.window.close()
            entries.removeValue(forKey: id)
        }

        // Update or create windows for connected displays
        for screen in currentScreens {
            let sid = screen.auraDisplayID
            if let existing = entries[sid] {
                existing.window.setFrame(screen.frame, display: true)
            } else if let wp = resolveWallpaperForScreen?(sid) {
                apply(wallpaper: wp, toScreenID: sid)
            }
        }
    }

    func apply(wallpaper: WallpaperItem, toScreenID screenID: String?) {
        let targets: [NSScreen]
        if let sid = screenID {
            targets = NSScreen.screens.filter { $0.auraDisplayID == sid }
        } else {
            targets = NSScreen.screens
        }

        for screen in targets {
            let sid = screen.auraDisplayID
            let window: DesktopWallpaperWindow
            let container: NSView
            let overlay: NSHostingView<RainmeterDesktopOverlayView>

            if let existing = entries[sid] {
                window = existing.window
                container = existing.container
                overlay = existing.widgetOverlay
                window.setFrame(screen.frame, display: true)
                container.frame = NSRect(origin: .zero, size: screen.frame.size)

                // Fast path: reuse existing SceneWallpaperView in-place so switching Scene wallpapers
                // never spawns a duplicate WebKit.WebContent process!
                if wallpaper.type == .scene, let existingScene = existing.renderer as? SceneWallpaperView {
                    existingScene.updateSceneConfig(wallpaper.sceneConfig ?? SceneConfig(), settings: wallpaper.settings)
                    existingScene.setMuted(isMuted)
                    existingScene.setPaused(isPaused)
                    window.orderBack(nil)
                    entries[sid] = ActiveDisplayEntry(
                        window: window,
                        container: container,
                        renderer: existingScene,
                        widgetOverlay: overlay,
                        wallpaperID: wallpaper.id,
                        mouseTrackingEnabled: Self.wallpaperUsesMouse(wallpaper)
                    )
                    continue
                }

                existing.renderer?.teardown()
                existing.renderer?.removeFromSuperview()
            } else {
                window = DesktopWallpaperWindow(for: screen)
                let bounds = NSRect(origin: .zero, size: screen.frame.size)
                container = NSView(frame: bounds)
                container.wantsLayer = true
                container.layerContentsRedrawPolicy = .duringViewResize
                container.autoresizingMask = [.width, .height]
                window.contentView = container

                overlay = NSHostingView(rootView: RainmeterDesktopOverlayView(library: LibraryManager.shared, screenID: sid))
                overlay.frame = bounds
                overlay.autoresizingMask = [.width, .height]
                overlay.wantsLayer = true
                overlay.layer?.backgroundColor = NSColor.clear.cgColor
                container.addSubview(overlay)
            }

            let bounds = NSRect(origin: .zero, size: screen.frame.size)
            let renderer = makeRenderer(for: wallpaper, frame: bounds)
            renderer.autoresizingMask = [.width, .height]
            // Insert wallpaper strictly underneath the Rainmeter desktop widget overlay
            container.addSubview(renderer, positioned: .below, relativeTo: overlay)
            window.orderBack(nil)

            renderer.setMuted(isMuted)
            renderer.setPaused(isPaused)

            entries[sid] = ActiveDisplayEntry(
                window: window,
                container: container,
                renderer: renderer,
                widgetOverlay: overlay,
                wallpaperID: wallpaper.id,
                mouseTrackingEnabled: Self.wallpaperUsesMouse(wallpaper)
            )
        }
        refreshMouseMonitorState()
    }

    func clearWallpaper(forScreenID screenID: String?) {
        let keys = screenID.map { [$0] } ?? Array(entries.keys)
        for key in keys {
            if let entry = entries.removeValue(forKey: key) {
                entry.renderer?.teardown()
                entry.window.orderOut(nil)
                entry.window.close()
            }
        }
        refreshMouseMonitorState()
    }

    /// Live-updates settings or SceneConfig on any display currently showing this wallpaper without recreating the window!
    func updateActiveWallpaper(_ item: WallpaperItem) {
        let usesMouse = Self.wallpaperUsesMouse(item)
        for (sid, var entry) in entries where entry.wallpaperID == item.id {
            entry.mouseTrackingEnabled = usesMouse
            entries[sid] = entry
            if let sceneView = entry.renderer as? SceneWallpaperView, let cfg = item.sceneConfig {
                sceneView.updateSceneConfig(cfg, settings: item.settings)
            } else {
                entry.renderer?.applySettings(item.settings)
            }
            entry.renderer?.setMuted(isMuted)
        }
        refreshMouseMonitorState()
    }

    func setGlobalPaused(_ paused: Bool) {
        self.isPaused = paused
        if paused {
            AudioAnalyzer.shared.pause()
        } else {
            AudioAnalyzer.shared.resume()
        }
        for entry in entries.values {
            entry.renderer?.setPaused(paused)
        }
        refreshMouseMonitorState()
    }

    func setGlobalMuted(_ muted: Bool) {
        self.isMuted = muted
        for entry in entries.values {
            entry.renderer?.setMuted(muted)
        }
    }

    private func makeRenderer(for item: WallpaperItem, frame: NSRect) -> WallpaperRendererView {
        switch item.type {
        case .scene:
            return SceneWallpaperView(
                frame: frame,
                sceneConfig: item.sceneConfig ?? SceneConfig(),
                settings: item.settings
            )
        case .web:
            return WebWallpaperView(frame: frame, item: item)
        case .video:
            return VideoWallpaperView(
                frame: frame,
                filePath: item.filePath ?? "",
                settings: item.settings
            )
        case .application:
            return AppWallpaperView(
                frame: frame,
                appConfig: item.appConfig ?? ApplicationConfig(),
                settings: item.settings
            )
        }
    }
}
