import Foundation
import AppKit
import AVFoundation
import CoreGraphics
import CoreVideo
import Combine

/// Manages the wallpaper library, persistence, importing (Video, Web, Scene, Application),
/// sample MP4 generation, thumbnail generation, active display assignments, and playlist cycling.
final class LibraryManager: ObservableObject {
    static let shared = LibraryManager()

    @Published var wallpapers: [WallpaperItem] = []
    @Published var settings: AppSettings = AppSettings()
    @Published var selectedWallpaperID: UUID? = nil
    @Published var selectedDisplayID: String? = nil // nil = All Displays (Clone)
    @Published var isAutoPaused: Bool = false
    @Published var pauseReason: String? = nil

    private let appSupportURL: URL
    private let libraryFileURL: URL
    private let settingsFileURL: URL
    private let importedMediaDir: URL
    private let thumbnailsDir: URL

    private var playlistTimer: Timer?
    private var playlistCursor: Int = 0

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("AuraEngine", isDirectory: true)
        self.appSupportURL = base
        self.libraryFileURL = base.appendingPathComponent("library.json")
        self.settingsFileURL = base.appendingPathComponent("settings.json")
        self.importedMediaDir = base.appendingPathComponent("Media", isDirectory: true)
        self.thumbnailsDir = base.appendingPathComponent("Thumbnails", isDirectory: true)

        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        try? fm.createDirectory(at: importedMediaDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: thumbnailsDir, withIntermediateDirectories: true)

        loadState()
        ensureSampleVideoAndBuiltIns()
        setupDesktopBindings()
    }

    func startEngine() {
        AudioAnalyzer.shared.mode = settings.audioInputMode
        DesktopWindowController.shared.start()

        PowerAndFocusMonitor.shared.onStateChanged = { [weak self] shouldPause, shouldMute, reason in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isAutoPaused = shouldPause
                self.pauseReason = reason
                DesktopWindowController.shared.setGlobalPaused(shouldPause)
                DesktopWindowController.shared.setGlobalMuted(shouldMute)
            }
        }
        PowerAndFocusMonitor.shared.start { [weak self] in
            self?.settings ?? AppSettings()
        }

        // Apply saved wallpaper or default Aurora Nebula 3D on first launch
        if settings.cloneAcrossAllDisplays {
            if let id = settings.masterWallpaperID, let wp = wallpaper(for: id) {
                DesktopWindowController.shared.apply(wallpaper: wp, toScreenID: nil)
                if settings.syncStaticWallpaperForMissionControl ?? true {
                    syncStaticDesktopBackdrop(for: wp, screenID: nil)
                }
            } else if let first = wallpapers.first {
                settings.masterWallpaperID = first.id
                saveSettings()
                DesktopWindowController.shared.apply(wallpaper: first, toScreenID: nil)
                if settings.syncStaticWallpaperForMissionControl ?? true {
                    syncStaticDesktopBackdrop(for: first, screenID: nil)
                }
            }
        } else {
            for screen in NSScreen.screens {
                if let wp = resolvedWallpaper(for: screen.auraDisplayID) {
                    DesktopWindowController.shared.apply(wallpaper: wp, toScreenID: screen.auraDisplayID)
                    if settings.syncStaticWallpaperForMissionControl ?? true {
                        syncStaticDesktopBackdrop(for: wp, screenID: screen.auraDisplayID)
                    }
                }
            }
        }

        if selectedWallpaperID == nil {
            selectedWallpaperID = settings.masterWallpaperID ?? wallpapers.first?.id
        }

        configurePlaylistTimer()
        upgradeLegacySteamScenesIfNeeded()
    }

    /// Background migration: re-parses any previously imported Steam Scene (`sceneParserVersion < 2`)
    /// from its cached Workshop `scene.pkg` so it gets real decoded masks, WebGL shader effects,
    /// and authentic `particles/*.json` emitters (removing old guessed presets/wobbles) without
    /// losing user settings, widget colors, or favorites.
    private func upgradeLegacySteamScenesIfNeeded() {
        let candidates = wallpapers.filter { wp in
            wp.type == .scene &&
            wp.steamWorkshopID != nil &&
            (wp.sceneConfig?.sceneParserVersion ?? 0) < SteamSceneParser.currentParserVersion
        }
        guard !candidates.isEmpty else { return }

        let mediaDir = self.importedMediaDir
        let searchRoots = SteamWorkshopImporter.defaultSearchDirectories

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let fm = FileManager.default
            for oldWP in candidates {
                guard let wsID = oldWP.steamWorkshopID else { continue }
                // Locate original scene.pkg across Steam / Better Engine download folders
                var foundPkg: URL? = nil
                for root in searchRoots {
                    let pkg = root.appendingPathComponent(wsID, isDirectory: true).appendingPathComponent("scene.pkg")
                    if fm.fileExists(atPath: pkg.path) {
                        foundPkg = pkg
                        break
                    }
                }
                guard let pkgURL = foundPkg else { continue }

                let extractDir = mediaDir.appendingPathComponent("SteamScenes/\(wsID)", isDirectory: true)
                guard let parsed = SteamSceneParser.parseScenePackage(pkgURL: pkgURL, destDir: extractDir),
                      !parsed.layers.isEmpty else { continue }

                var newCfg = SceneConfig()
                newCfg.layers = parsed.layers
                newCfg.steamParticles = parsed.particleEmitters.isEmpty ? nil : parsed.particleEmitters
                newCfg.sceneParserVersion = SteamSceneParser.currentParserVersion
                newCfg.sceneAspectWidth = parsed.orthoWidth
                newCfg.sceneAspectHeight = parsed.orthoHeight
                newCfg.clearColor = parsed.clearColorHex
                newCfg.mode3D = .none
                newCfg.particlePreset = .none
                newCfg.waterRipples = false
                newCfg.imageBreathing = 0.0
                newCfg.lightingEnabled = false
                newCfg.cursorGlowEnabled = false
                newCfg.vignetteStrength = 0.0
                newCfg.visualizerStyle = .none
                newCfg.imageParallax = parsed.parallaxAmount

                let realEffectCount = parsed.layers.reduce(0) { $0 + ($1.effects?.count ?? 0) }
                let realEmitterCount = parsed.particleEmitters.count
                var parts = ["\(parsed.layers.count) layers"]
                if realEffectCount > 0 { parts.append("\(realEffectCount) effects") }
                if realEmitterCount > 0 { parts.append("\(realEmitterCount) particles") }
                let newSubtitle = "Steam Scene (\(parts.joined(separator: " • ")))"

                DispatchQueue.main.async {
                    guard let self = self,
                          let idx = self.wallpapers.firstIndex(where: { $0.id == oldWP.id }) else { return }
                    var updated = self.wallpapers[idx]
                    updated.sceneConfig = newCfg
                    updated.subtitle = newSubtitle
                    updated.hasNativeMouseTracking = parsed.hasCameraParallax
                    if let thumb = parsed.compositeThumbnailPath {
                        updated.thumbnailPath = thumb
                    }
                    self.wallpapers[idx] = updated
                    self.saveLibrary()
                    DesktopWindowController.shared.updateActiveWallpaper(updated)
                }
            }
        }
    }

    private func setupDesktopBindings() {
        DesktopWindowController.shared.resolveWallpaperForScreen = { [weak self] sid in
            self?.resolvedWallpaper(for: sid)
        }
    }

    func wallpaper(for id: UUID?) -> WallpaperItem? {
        guard let id = id else { return nil }
        return wallpapers.first(where: { $0.id == id })
    }

    func resolvedWallpaper(for screenID: String) -> WallpaperItem? {
        if settings.cloneAcrossAllDisplays {
            return wallpaper(for: settings.masterWallpaperID) ?? wallpapers.first
        }
        if let id = settings.displayAssignments[screenID], let wp = wallpaper(for: id) {
            return wp
        }
        return wallpaper(for: settings.masterWallpaperID) ?? wallpapers.first
    }

    // MARK: - Applying & Updating Wallpapers

    func applyWallpaper(_ item: WallpaperItem, toDisplayID displayID: String? = nil) {
        if let sid = displayID, !settings.cloneAcrossAllDisplays {
            settings.displayAssignments[sid] = item.id
            DesktopWindowController.shared.apply(wallpaper: item, toScreenID: sid)
        } else {
            settings.masterWallpaperID = item.id
            DesktopWindowController.shared.apply(wallpaper: item, toScreenID: nil)
        }
        saveSettings()
        if settings.syncStaticWallpaperForMissionControl ?? true {
            syncStaticDesktopBackdrop(for: item, screenID: displayID)
        }
    }

    /// Called automatically when switching between Desktop 1 / Desktop 2 / Desktop 3 so each Space's
    /// underlying macOS wallpaper matches the live wallpaper (eliminates mid-swipe & Mission Control tears).
    func syncCurrentSpaceStaticBackdrop() {
        guard settings.syncStaticWallpaperForMissionControl ?? true else { return }
        for screen in NSScreen.screens {
            if let wp = resolvedWallpaper(for: screen.auraDisplayID) {
                syncStaticDesktopBackdrop(for: wp, screenID: screen.auraDisplayID)
            }
        }
    }

    func restoreOriginalSystemWallpaper() {
        guard let orig = settings.originalSystemWallpaperPath,
              FileManager.default.fileExists(atPath: orig) else { return }
        let url = URL(fileURLWithPath: orig)
        for screen in NSScreen.screens {
            try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
        }
    }

    /// Generates a crisp full-resolution static PNG of the wallpaper (cached on disk) and applies it
    /// to macOS's underlying desktop backdrop for the current Space so Mission Control thumbnails
    /// and 3-finger Space swipes blend seamlessly with zero tearing.
    func syncStaticDesktopBackdrop(for item: WallpaperItem, screenID: String? = nil) {
        // Save the user's original macOS wallpaper once before our first sync so they can restore it anytime
        if settings.originalSystemWallpaperPath == nil,
           let mainScreen = NSScreen.main,
           let currentURL = NSWorkspace.shared.desktopImageURL(for: mainScreen),
           !currentURL.path.contains("/AuraEngine/") {
            settings.originalSystemWallpaperPath = currentURL.path
            saveSettings()
        }

        let cacheURL = thumbnailsDir.appendingPathComponent("\(item.id.uuidString)_backdrop.png")
        let applyToScreens: (URL) -> Void = { url in
            let screens = screenID != nil
                ? NSScreen.screens.filter { $0.auraDisplayID == screenID }
                : NSScreen.screens
            for screen in screens {
                // Skip if this Space already points at the exact same backdrop file
                if NSWorkspace.shared.desktopImageURL(for: screen)?.path == url.path { continue }
                try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
                    .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                    .allowClipping: true
                ])
            }
        }

        // Fast path: already cached full-res backdrop PNG
        if FileManager.default.fileExists(atPath: cacheURL.path) {
            applyToScreens(cacheURL)
            return
        }

        // Single-image scene: use original full-res image directly
        if let bg = item.sceneConfig?.backgroundImagePath, FileManager.default.fileExists(atPath: bg) {
            applyToScreens(URL(fileURLWithPath: bg))
            return
        }

        // Generate crisp 2560px static backdrop off main thread for Multi-Layer Scenes & Videos
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            var produced = false

            if item.type == .scene, let cfg = item.sceneConfig, let layers = cfg.layers, !layers.isEmpty {
                let clearRGB = Self.hexToUnitRGB(cfg.clearColor ?? "#000000")
                produced = SteamSceneParser.renderCompositeImage(
                    layers: layers,
                    orthoW: cfg.sceneAspectWidth ?? 1920,
                    orthoH: cfg.sceneAspectHeight ?? 1080,
                    clearColor: clearRGB,
                    targetWidth: 2560,
                    to: cacheURL.path
                )
            } else if item.type == .video, let fp = item.filePath, FileManager.default.fileExists(atPath: fp) {
                let asset = AVURLAsset(url: URL(fileURLWithPath: fp))
                let gen = AVAssetImageGenerator(asset: asset)
                gen.appliesPreferredTrackTransform = true
                gen.maximumSize = CGSize(width: 2560, height: 1600)
                if let cgImg = try? gen.copyCGImage(at: CMTime(seconds: 0.3, preferredTimescale: 600), actualTime: nil) {
                    let rep = NSBitmapImageRep(cgImage: cgImg)
                    if let png = rep.representation(using: .png, properties: [:]) {
                        produced = (try? png.write(to: cacheURL)) != nil
                    }
                }
            }

            DispatchQueue.main.async {
                if produced && FileManager.default.fileExists(atPath: cacheURL.path) {
                    applyToScreens(cacheURL)
                } else if let thumb = item.thumbnailPath, FileManager.default.fileExists(atPath: thumb) {
                    applyToScreens(URL(fileURLWithPath: thumb))
                }
                _ = self
            }
        }
    }

    private static func hexToUnitRGB(_ hex: String) -> (Double, Double, Double) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        guard clean.count == 6 else { return (0, 0, 0) }
        return (Double((int >> 16) & 0xFF) / 255.0, Double((int >> 8) & 0xFF) / 255.0, Double(int & 0xFF) / 255.0)
    }

    func stopWallpapers() {
        DesktopWindowController.shared.clearWallpaper(forScreenID: nil)
    }

    func updateWallpaper(_ updated: WallpaperItem) {
        if let idx = wallpapers.firstIndex(where: { $0.id == updated.id }) {
            wallpapers[idx] = updated
            saveLibrary()
            DesktopWindowController.shared.updateActiveWallpaper(updated)
        }
    }

    func toggleFavorite(_ item: WallpaperItem) {
        var copy = item
        copy.isFavorite.toggle()
        updateWallpaper(copy)
    }

    func deleteWallpaper(_ item: WallpaperItem) {
        guard !item.isBuiltIn else { return }
        wallpapers.removeAll { $0.id == item.id }
        if selectedWallpaperID == item.id {
            selectedWallpaperID = wallpapers.first?.id
        }
        if settings.masterWallpaperID == item.id {
            settings.masterWallpaperID = wallpapers.first?.id
            if let fallback = wallpapers.first {
                applyWallpaper(fallback)
            }
        }
        saveLibrary()
        saveSettings()
    }

    func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        mutate(&settings)
        saveSettings()
        AudioAnalyzer.shared.mode = settings.audioInputMode
        PowerAndFocusMonitor.shared.evaluateAll()
        DesktopWindowController.shared.setGlobalMouseTrackingAllowed(settings.allowMouseTracking ?? true)
        configurePlaylistTimer()
    }

    func toggleManualPause() {
        updateSettings { $0.isManuallyPaused.toggle() }
    }

    func toggleGlobalMute() {
        updateSettings { $0.isGloballyMuted.toggle() }
    }

    // MARK: - Importing All 4 Wallpaper Types

    @discardableResult
    func importVideoFile(url: URL) -> WallpaperItem? {
        let ext = url.pathExtension.lowercased()
        let allowed = ["mp4", "mov", "m4v", "webm", "gif", "webp"]
        guard allowed.contains(ext) else { return nil }

        let destName = "\(UUID().uuidString)_\(url.lastPathComponent)"
        let destURL = importedMediaDir.appendingPathComponent(destName)
        let finalPath: String
        if (try? FileManager.default.copyItem(at: url, to: destURL)) != nil {
            finalPath = destURL.path
        } else {
            finalPath = url.path
        }

        let cleanName = url.deletingPathExtension().lastPathComponent
        var item = WallpaperItem(
            name: cleanName,
            subtitle: "\(ext.uppercased()) Video Wallpaper",
            type: .video,
            tags: ["Video", ext.uppercased()],
            filePath: finalPath,
            previewGradient: ["#1f1024", "#4c1d95", "#f97316"],
            hasNativeMouseTracking: false
        )
        item.settings.mouseInteractive = false

        if let thumbPath = generateVideoThumbnail(for: URL(fileURLWithPath: finalPath), id: item.id) {
            item.thumbnailPath = thumbPath
        }

        wallpapers.insert(item, at: 0)
        selectedWallpaperID = item.id
        saveLibrary()
        return item
    }

    @discardableResult
    func importWebURL(name: String, urlString: String) -> WallpaperItem {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") ? trimmed : "https://\(trimmed)"
        let item = WallpaperItem(
            name: name.isEmpty ? (URL(string: normalized)?.host ?? "Web Wallpaper") : name,
            subtitle: normalized,
            type: .web,
            tags: ["Web", "Online"],
            remoteURL: normalized,
            previewGradient: ["#0f172a", "#0369a1", "#22d3ee"]
        )
        wallpapers.insert(item, at: 0)
        selectedWallpaperID = item.id
        saveLibrary()
        return item
    }

    @discardableResult
    func importLocalWeb(url: URL, name: String? = nil) -> WallpaperItem {
        let title = name ?? url.deletingPathExtension().lastPathComponent
        let hasMouse = Self.detectWebMouseInteractivity(in: url)
        var item = WallpaperItem(
            name: title,
            subtitle: "Local HTML5 / WebGL — \(url.lastPathComponent)",
            type: .web,
            tags: ["Web", "Local HTML"],
            filePath: url.path,
            previewGradient: ["#082f49", "#0e7490", "#2dd4bf"],
            hasNativeMouseTracking: hasMouse
        )
        item.settings.mouseInteractive = hasMouse
        wallpapers.insert(item, at: 0)
        selectedWallpaperID = item.id
        saveLibrary()
        return item
    }

    @discardableResult
    func saveSceneWallpaper(name: String, subtitle: String, config: SceneConfig, existingID: UUID? = nil) -> WallpaperItem {
        if let id = existingID, var existing = wallpaper(for: id), !existing.isBuiltIn {
            existing.name = name
            existing.subtitle = subtitle
            existing.sceneConfig = config
            existing.previewGradient = [config.gradientColorA, config.primaryColor, config.secondaryColor]
            updateWallpaper(existing)
            return existing
        }

        let item = WallpaperItem(
            name: name.isEmpty ? "Custom Scene" : name,
            subtitle: subtitle.isEmpty ? "Custom 2D/3D Scene Wallpaper" : subtitle,
            type: .scene,
            tags: ["Scene", config.mode3D == .none ? "2D" : "3D", "Custom"],
            previewGradient: [config.gradientColorA, config.primaryColor, config.secondaryColor],
            sceneConfig: config
        )
        wallpapers.insert(item, at: 0)
        selectedWallpaperID = item.id
        saveLibrary()
        return item
    }

    @discardableResult
    func importApplicationWallpaper(name: String, config: ApplicationConfig) -> WallpaperItem {
        let sub: String
        switch config.mode {
        case .windowMirror:
            sub = "Live Window Mirror: \(config.targetAppName) — \(config.targetWindowTitle)"
        case .localCommand:
            sub = "App Process: \(config.executablePath)"
        }
        let item = WallpaperItem(
            name: name.isEmpty ? (config.targetAppName.isEmpty ? "Application Wallpaper" : "\(config.targetAppName) Mirror") : name,
            subtitle: sub,
            type: .application,
            tags: ["Application", config.mode == .windowMirror ? "Window Mirror" : "Process"],
            previewGradient: ["#052e16", "#065f46", "#10b981"],
            appConfig: config
        )
        wallpapers.insert(item, at: 0)
        selectedWallpaperID = item.id
        saveLibrary()
        return item
    }

    // MARK: - Steam Workshop Import

    var importedSteamWorkshopIDs: Set<String> {
        Set(wallpapers.compactMap { $0.steamWorkshopID })
    }

    @discardableResult
    func importSteamWorkshopItem(_ discovered: DiscoveredSteamItem, replaceExisting: Bool = true) -> WallpaperItem? {
        if !replaceExisting, let existing = wallpapers.first(where: { $0.steamWorkshopID == discovered.workshopID }) {
            selectedWallpaperID = existing.id
            return existing
        }
        guard let prepared = prepareSteamWorkshopItemOffMainThread(discovered) else { return nil }
        commitPreparedSteamWallpaper(prepared)
        return prepared
    }

    func commitPreparedSteamWallpaper(_ item: WallpaperItem) {
        if let wsID = item.steamWorkshopID,
           let existingIdx = wallpapers.firstIndex(where: { $0.steamWorkshopID == wsID }) {
            wallpapers.remove(at: existingIdx)
        }
        wallpapers.insert(item, at: 0)
        selectedWallpaperID = item.id
        saveLibrary()
    }

    /// Runs file copying, `scene.pkg` extraction, `.tex` / `TEXS` spritesheet MP4 encoding, and thumbnail rendering
    /// safely off the main thread so the UI stays responsive.
    func prepareSteamWorkshopItemOffMainThread(_ discovered: DiscoveredSteamItem) -> WallpaperItem? {
        let fm = FileManager.default
        let destRoot = importedMediaDir
            .appendingPathComponent("SteamWorkshop", isDirectory: true)
            .appendingPathComponent(discovered.workshopID, isDirectory: true)
        try? fm.createDirectory(at: destRoot.deletingLastPathComponent(), withIntermediateDirectories: true)

        // Copy thumbnail preview if present
        var cachedThumbPath: String? = nil
        if let preview = discovered.previewPath, fm.fileExists(atPath: preview) {
            let ext = URL(fileURLWithPath: preview).pathExtension.lowercased()
            let thumbOut = thumbnailsDir.appendingPathComponent("steam_\(discovered.workshopID).\(ext.isEmpty ? "jpg" : ext)")
            try? fm.removeItem(at: thumbOut)
            if (try? fm.copyItem(at: URL(fileURLWithPath: preview), to: thumbOut)) != nil {
                cachedThumbPath = thumbOut.path
            } else {
                cachedThumbPath = preview
            }
        }

        switch discovered.compatibility {
        case .fullVideo:
            guard let srcPath = discovered.mainFilePath else { return nil }
            let srcURL = URL(fileURLWithPath: srcPath)
            let destFile = importedMediaDir.appendingPathComponent("steam_\(discovered.workshopID)_\(srcURL.lastPathComponent)")
            let finalPath: String
            if fm.fileExists(atPath: destFile.path) || (try? fm.copyItem(at: srcURL, to: destFile)) != nil {
                finalPath = destFile.path
            } else {
                finalPath = srcPath
            }

            var item = WallpaperItem(
                name: discovered.title,
                subtitle: "Steam Workshop Video (#\(discovered.workshopID))",
                type: .video,
                tags: discovered.tags,
                filePath: finalPath,
                thumbnailPath: cachedThumbPath,
                previewGradient: ["#1b2838", "#2a475e", "#66c0f4"],
                steamWorkshopID: discovered.workshopID,
                hasNativeMouseTracking: false
            )
            item.settings.mouseInteractive = false
            if item.thumbnailPath == nil {
                item.thumbnailPath = generateVideoThumbnail(for: URL(fileURLWithPath: finalPath), id: item.id)
            }
            return item

        case .fullWeb:
            var targetFolder = discovered.folderURL
            if !fm.fileExists(atPath: destRoot.path) {
                if (try? fm.copyItem(at: discovered.folderURL, to: destRoot)) != nil {
                    targetFolder = destRoot
                }
            } else {
                targetFolder = destRoot
            }

            var entryPath = targetFolder.path
            if let origMain = discovered.mainFilePath {
                let basePrefix = discovered.folderURL.path.hasSuffix("/") ? discovered.folderURL.path : discovered.folderURL.path + "/"
                let relSubpath = origMain.hasPrefix(basePrefix)
                    ? String(origMain.dropFirst(basePrefix.count))
                    : URL(fileURLWithPath: origMain).lastPathComponent
                let candidate = targetFolder.appendingPathComponent(relSubpath)
                if fm.fileExists(atPath: candidate.path) {
                    entryPath = candidate.path
                }
            }

            let hasMouse = Self.detectWebMouseInteractivity(in: targetFolder)
            var webItem = WallpaperItem(
                name: discovered.title,
                subtitle: "Steam Workshop Web (#\(discovered.workshopID))",
                type: .web,
                tags: discovered.tags,
                filePath: entryPath,
                thumbnailPath: cachedThumbPath,
                previewGradient: ["#1b2838", "#0e7490", "#66c0f4"],
                steamWorkshopID: discovered.workshopID,
                webPropertiesJSON: discovered.propertiesJSON,
                hasNativeMouseTracking: hasMouse
            )
            webItem.settings.mouseInteractive = hasMouse
            return webItem

        case .sceneConvertible:
            let extractDir = importedMediaDir.appendingPathComponent("SteamScenes/\(discovered.workshopID)", isDirectory: true)
            let pkgURL = discovered.folderURL.appendingPathComponent("scene.pkg")

            if fm.fileExists(atPath: pkgURL.path),
               let parsed = SteamSceneParser.parseScenePackage(pkgURL: pkgURL, destDir: extractDir) {
                if let vidURL = parsed.embeddedVideoURL, parsed.layers.isEmpty {
                    var vidItem = WallpaperItem(
                        name: discovered.title,
                        subtitle: "Steam Scene Video (#\(discovered.workshopID))",
                        type: .video,
                        tags: discovered.tags,
                        filePath: vidURL.path,
                        thumbnailPath: cachedThumbPath,
                        previewGradient: ["#1b2838", "#2a475e", "#66c0f4"],
                        steamWorkshopID: discovered.workshopID,
                        hasNativeMouseTracking: false
                    )
                    vidItem.settings.mouseInteractive = false
                    return vidItem
                }

                var sceneCfg = SceneConfig()
                sceneCfg.layers = parsed.layers
                sceneCfg.steamParticles = parsed.particleEmitters.isEmpty ? nil : parsed.particleEmitters
                sceneCfg.sceneParserVersion = SteamSceneParser.currentParserVersion
                sceneCfg.sceneAspectWidth = parsed.orthoWidth
                sceneCfg.sceneAspectHeight = parsed.orthoHeight
                sceneCfg.clearColor = parsed.clearColorHex
                sceneCfg.mode3D = .none
                sceneCfg.particlePreset = .none
                sceneCfg.waterRipples = false
                sceneCfg.imageBreathing = 0.0
                sceneCfg.lightingEnabled = false
                sceneCfg.cursorGlowEnabled = false
                sceneCfg.vignetteStrength = 0.0
                sceneCfg.visualizerStyle = .none
                sceneCfg.imageParallax = parsed.parallaxAmount

                let realEffectCount = parsed.layers.reduce(0) { $0 + ($1.effects?.count ?? 0) }
                let realEmitterCount = parsed.particleEmitters.count
                var summaryParts = ["\(parsed.layers.count) layers"]
                if realEffectCount > 0 { summaryParts.append("\(realEffectCount) effects") }
                if realEmitterCount > 0 { summaryParts.append("\(realEmitterCount) particles") }
                let thumb = parsed.compositeThumbnailPath ?? cachedThumbPath
                var sceneItem = WallpaperItem(
                    name: discovered.title,
                    subtitle: "Steam Scene (\(summaryParts.joined(separator: " • ")))",
                    type: .scene,
                    tags: discovered.tags + ["Multi-Layer"],
                    thumbnailPath: thumb,
                    previewGradient: ["#1b2838", "#2a475e", "#66c0f4"],
                    steamWorkshopID: discovered.workshopID,
                    hasNativeMouseTracking: parsed.hasCameraParallax,
                    sceneConfig: sceneCfg
                )
                // Only enable mouse tracking if this Steam Scene natively uses camera parallax!
                sceneItem.settings.mouseInteractive = parsed.hasCameraParallax
                return sceneItem
            }

            var extractedVisual: URL? = nil
            if fm.fileExists(atPath: pkgURL.path) {
                extractedVisual = SteamWorkshopImporter.extractBestVisualFromScenePKG(pkgURL: pkgURL, destDir: extractDir)
            }
            if let vis = extractedVisual, ["mp4", "webm", "gif"].contains(vis.pathExtension.lowercased()) {
                return WallpaperItem(
                    name: discovered.title,
                    subtitle: "Steam Scene Asset (#\(discovered.workshopID))",
                    type: .video,
                    tags: discovered.tags,
                    filePath: vis.path,
                    thumbnailPath: cachedThumbPath,
                    previewGradient: ["#1b2838", "#3b1c7a", "#66c0f4"],
                    steamWorkshopID: discovered.workshopID
                )
            }

            let backdropPath = extractedVisual?.path ?? cachedThumbPath ?? discovered.previewPath
            var sceneCfg = SceneConfig()
            sceneCfg.backgroundImagePath = backdropPath
            sceneCfg.mode3D = .none
            sceneCfg.particlePreset = .none
            sceneCfg.lightingEnabled = false
            sceneCfg.cursorGlowEnabled = false
            sceneCfg.vignetteStrength = 0.0
            sceneCfg.imageParallax = 14.0
            sceneCfg.imageBreathing = 0.0

            var fallbackScene = WallpaperItem(
                name: discovered.title,
                subtitle: "Steam Scene (#\(discovered.workshopID)) — Customize in Scene Editor",
                type: .scene,
                tags: discovered.tags + ["Scene"],
                thumbnailPath: extractedVisual?.path ?? cachedThumbPath,
                previewGradient: ["#1b2838", "#2a475e", "#66c0f4"],
                steamWorkshopID: discovered.workshopID,
                hasNativeMouseTracking: false,
                sceneConfig: sceneCfg
            )
            fallbackScene.settings.mouseInteractive = false
            return fallbackScene

        case .unsupportedApp, .unknown:
            return nil
        }
    }

    func handleDroppedURLs(_ urls: [URL]) {
        for url in urls {
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            let ext = url.pathExtension.lowercased()

            if isDir.boolValue {
                // Check if it's a Steam Workshop item folder (project.json) or parent 431960 folder
                let steamItems = SteamWorkshopImporter.scanDirectories([url], existingWorkshopIDs: importedSteamWorkshopIDs)
                if !steamItems.isEmpty {
                    var lastApplied: WallpaperItem? = nil
                    for sItem in steamItems where sItem.compatibility.canImport {
                        if let imported = importSteamWorkshopItem(sItem) {
                            lastApplied = imported
                        }
                    }
                    if let wp = lastApplied {
                        applyWallpaper(wp, toDisplayID: selectedDisplayID)
                    }
                    continue
                }

                let index = url.appendingPathComponent("index.html")
                if FileManager.default.fileExists(atPath: index.path) {
                    let item = importLocalWeb(url: url, name: url.lastPathComponent)
                    applyWallpaper(item, toDisplayID: selectedDisplayID)
                }
            } else if ["mp4", "mov", "m4v", "webm", "gif", "webp"].contains(ext) {
                if let item = importVideoFile(url: url) {
                    applyWallpaper(item, toDisplayID: selectedDisplayID)
                }
            } else if ["html", "htm"].contains(ext) {
                let item = importLocalWeb(url: url)
                applyWallpaper(item, toDisplayID: selectedDisplayID)
            } else if ext == "aurascene" || ext == "json" {
                if let data = try? Data(contentsOf: url),
                   let cfg = try? JSONDecoder().decode(SceneConfig.self, from: data) {
                    let item = saveSceneWallpaper(name: url.deletingPathExtension().lastPathComponent, subtitle: "Imported Scene", config: cfg)
                    applyWallpaper(item, toDisplayID: selectedDisplayID)
                }
            } else if ext == "app" {
                let cfg = ApplicationConfig(mode: .localCommand, executablePath: url.path)
                let item = importApplicationWallpaper(name: url.deletingPathExtension().lastPathComponent, config: cfg)
                applyWallpaper(item, toDisplayID: selectedDisplayID)
            }
        }
    }

    // MARK: - Playlist Cycling

    func configurePlaylistTimer() {
        playlistTimer?.invalidate()
        playlistTimer = nil
        guard settings.playlistEnabled else { return }

        let pool = effectivePlaylistPool()
        guard pool.count >= 2 else { return }

        let seconds = max(15.0, settings.playlistIntervalMinutes * 60.0)
        playlistTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { [weak self] _ in
            self?.advancePlaylist()
        }
    }

    func advancePlaylist() {
        let pool = effectivePlaylistPool()
        guard !pool.isEmpty else { return }
        if settings.playlistShuffle {
            let candidates = pool.filter { $0.id != settings.masterWallpaperID }
            if let next = (candidates.isEmpty ? pool : candidates).randomElement() {
                applyWallpaper(next)
            }
        } else {
            playlistCursor = (playlistCursor + 1) % pool.count
            applyWallpaper(pool[playlistCursor])
        }
    }

    private func effectivePlaylistPool() -> [WallpaperItem] {
        if !settings.playlistWallpaperIDs.isEmpty {
            return settings.playlistWallpaperIDs.compactMap { wallpaper(for: $0) }
        }
        let favs = wallpapers.filter { $0.isFavorite }
        return favs.count >= 2 ? favs : wallpapers
    }

    // MARK: - Persistence & Sample Video Generation

    private func loadState() {
        if let data = try? Data(contentsOf: libraryFileURL),
           let decoded = try? JSONDecoder().decode([WallpaperItem].self, from: data) {
            wallpapers = decoded
        }
        if let data = try? Data(contentsOf: settingsFileURL),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        }
    }

    func saveLibrary() {
        if let data = try? JSONEncoder().encode(wallpapers) {
            try? data.write(to: libraryFileURL, options: .atomic)
        }
    }

    func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            try? data.write(to: settingsFileURL, options: .atomic)
        }
    }

    private func ensureSampleVideoAndBuiltIns() {
        let samplePath = importedMediaDir.appendingPathComponent("prism_wave_1080p.mp4")
        let sampleExists = FileManager.default.fileExists(atPath: samplePath.path)

        let defaults = BuiltInPresets.makeDefaultWallpapers(sampleVideoPath: sampleExists ? samplePath.path : nil)
        for def in defaults {
            if let idx = wallpapers.firstIndex(where: { $0.id == def.id }) {
                // Keep built-in Web HTML and sample video path fresh on app upgrades while preserving user settings/favorites
                if def.isBuiltIn, let freshHTML = def.inlineHTML {
                    wallpapers[idx].inlineHTML = freshHTML
                }
                if def.isBuiltIn, wallpapers[idx].hasNativeMouseTracking == nil {
                    wallpapers[idx].hasNativeMouseTracking = def.hasNativeMouseTracking
                }
                if def.id == BuiltInPresets.sampleVideoID, let fp = def.filePath {
                    wallpapers[idx].filePath = fp
                }
            } else {
                wallpapers.append(def)
            }
        }
        saveLibrary()

        // Generate crisp 1080p seamless looping sample MP4 asynchronously if not created yet
        if !sampleExists {
            DispatchQueue.global(qos: .utility).async { [weak self] in
                if Self.generateSampleLoopMP4(to: samplePath) {
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        if let idx = self.wallpapers.firstIndex(where: { $0.id == BuiltInPresets.sampleVideoID }) {
                            self.wallpapers[idx].filePath = samplePath.path
                            self.wallpapers[idx].subtitle = "Seamless 1080p H.264 MP4 hardware-decoded video wallpaper"
                            self.wallpapers[idx].thumbnailPath = self.generateVideoThumbnail(for: samplePath, id: BuiltInPresets.sampleVideoID)
                            self.saveLibrary()
                        } else {
                            var item = WallpaperItem(
                                id: BuiltInPresets.sampleVideoID,
                                name: "Prism Wave Loop (Sample Video)",
                                subtitle: "Seamless 1080p H.264 MP4 hardware-decoded video wallpaper",
                                type: .video,
                                isBuiltIn: true,
                                isFavorite: false,
                                tags: ["Video", "MP4", "Loop"],
                                filePath: samplePath.path,
                                previewGradient: ["#1e1b4b", "#7e22ce", "#06b6d4"]
                            )
                            item.thumbnailPath = self.generateVideoThumbnail(for: samplePath, id: item.id)
                            self.wallpapers.append(item)
                            self.saveLibrary()
                        }
                    }
                }
            }
        }
    }

    /// Lightweight heuristic to detect whether a local Web wallpaper listens for mouse/pointer movement.
    static func detectWebMouseInteractivity(in folderOrFile: URL) -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: folderOrFile.path, isDirectory: &isDir) else { return false }

        let scanURLs: [URL]
        if isDir.boolValue {
            let children = (try? fm.contentsOfDirectory(at: folderOrFile, includingPropertiesForKeys: nil)) ?? []
            scanURLs = children.filter { ["html", "htm", "js"].contains($0.pathExtension.lowercased()) }.prefix(8).map { $0 }
        } else {
            scanURLs = [folderOrFile]
        }

        let signals = ["mousemove", "pointermove", "onmousemove", "clientX", "pageX"]
        for u in scanURLs {
            if let data = try? Data(contentsOf: u),
               let text = String(data: data.prefix(200_000), encoding: .utf8) {
                if signals.contains(where: { text.contains($0) }) {
                    return true
                }
            }
        }
        return false
    }

    private func generateVideoThumbnail(for url: URL, id: UUID) -> String? {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 480, height: 270)
        guard let cgImg = try? gen.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil) else {
            return nil
        }
        let nsImg = NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
        guard let tiff = nsImg.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        let out = thumbnailsDir.appendingPathComponent("\(id.uuidString).png")
        try? png.write(to: out)
        return out.path
    }

    /// Procedurally renders a sleek, seamless 4-second looping H.264 MP4 video using AVAssetWriter
    /// so the Video Wallpaper engine has a ready-to-play asset out of the box without any downloads.
    private static func generateSampleLoopMP4(to outputURL: URL) -> Bool {
        try? FileManager.default.removeItem(at: outputURL)
        let width = 1920
        let height = 1080
        let fps: Int32 = 30
        let totalFrames = 120 // 4 seconds seamless loop

        guard let writer = try? AVAssetWriter(outputURL: outputURL, fileType: .mp4) else { return false }
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 12_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
        guard writer.canAdd(input) else { return false }
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let cs = CGColorSpaceCreateDeviceRGB()

        for frame in 0..<totalFrames {
            while !input.isReadyForMoreMediaData {
                Thread.sleep(forTimeInterval: 0.005)
            }
            var pbOut: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbOut) == kCVReturnSuccess,
                  let pb = pbOut else { continue }

            CVPixelBufferLockBaseAddress(pb, [])
            if let base = CVPixelBufferGetBaseAddress(pb),
               let ctx = CGContext(
                data: base, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
               ) {
                let phase = (Double(frame) / Double(totalFrames)) * Double.pi * 2.0

                // Deep gradient backdrop
                ctx.setFillColor(red: 0.04, green: 0.06, blue: 0.14, alpha: 1.0)
                ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

                // Glowing looping plasma orbs
                ctx.setBlendMode(.screen)
                let orbs: [(Double, Double, Double, CGFloat, CGFloat, CGFloat)] = [
                    (0.32 + cos(phase) * 0.18, 0.45 + sin(phase) * 0.22, 340, 0.48, 0.24, 0.96),
                    (0.68 + sin(phase) * 0.18, 0.55 + cos(phase) * 0.20, 320, 0.02, 0.80, 0.96),
                    (0.50 + cos(phase + 1.4) * 0.22, 0.35 + sin(phase * 2.0) * 0.14, 280, 0.95, 0.24, 0.65)
                ]
                for (nx, ny, radius, r, g, b) in orbs {
                    let center = CGPoint(x: nx * Double(width), y: ny * Double(height))
                    let colors = [CGColor(red: r, green: g, blue: b, alpha: 0.72),
                                  CGColor(red: r, green: g, blue: b, alpha: 0.0)] as CFArray
                    if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
                        ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: CGFloat(radius), options: [])
                    }
                }

                // Flowing harmonic sine ribbons
                for line in 0..<5 {
                    let offset = Double(line) * 0.55
                    ctx.beginPath()
                    for xStep in stride(from: 0, through: width, by: 12) {
                        let nx = Double(xStep) / Double(width)
                        let y = Double(height) * 0.5
                            + sin(nx * Double.pi * 3.0 + phase + offset) * 75.0
                            + cos(nx * Double.pi * 2.0 - phase * 2.0 + offset) * 32.0
                        if xStep == 0 { ctx.move(to: CGPoint(x: Double(xStep), y: y)) }
                        else { ctx.addLine(to: CGPoint(x: Double(xStep), y: y)) }
                    }
                    ctx.setStrokeColor(red: 0.45 + CGFloat(line) * 0.1, green: 0.85, blue: 1.0, alpha: 0.28)
                    ctx.setLineWidth(2.5)
                    ctx.strokePath()
                }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])

            let pts = CMTime(value: CMTimeValue(frame), timescale: fps)
            adaptor.append(pb, withPresentationTime: pts)
        }

        input.markAsFinished()
        let sem = DispatchSemaphore(value: 0)
        writer.finishWriting { sem.signal() }
        sem.wait()
        return writer.status == .completed
    }
}
