import Foundation
import AppKit

/// Compatibility classification for a Steam Wallpaper Engine Workshop item on macOS
enum SteamItemCompatibility: String {
    case fullVideo = "Ready · Video"
    case fullWeb = "Ready · Web"
    case sceneConvertible = "Scene · Artwork/Preview"
    case unsupportedApp = "Windows .exe (Unsupported)"
    case unknown = "Unknown Format"

    var isDirectlySupported: Bool {
        self == .fullVideo || self == .fullWeb
    }

    var canImport: Bool {
        self == .fullVideo || self == .fullWeb || self == .sceneConvertible
    }
}

struct DiscoveredSteamItem: Identifiable, Hashable {
    let id: String // Folder path or workshop ID
    let workshopID: String
    let folderURL: URL
    let title: String
    let description: String
    let rawType: String
    let mainFilePath: String?
    let previewPath: String?
    let tags: [String]
    let propertiesJSON: String?
    let compatibility: SteamItemCompatibility
    let alreadyImported: Bool
}

enum SteamWorkshopImporter {
    static let wallpaperEngineAppID = "431960"

    /// Default Steam Workshop locations on macOS + AuraEngine's own SteamCMD downloads folder
    static var defaultSearchDirectories: [URL] {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let home = fm.homeDirectoryForCurrentUser
        let candidates: [URL] = [
            appSupport.appendingPathComponent("AuraEngine/SteamDownloads/steamapps/workshop/content/431960", isDirectory: true),
            appSupport.appendingPathComponent("Steam/steamapps/workshop/content/431960", isDirectory: true),
            home.appendingPathComponent("Steam/steamapps/workshop/content/431960", isDirectory: true),
            appSupport.appendingPathComponent("Steam/steamapps/common/wallpaper_engine/projects/defaultprojects", isDirectory: true),
            appSupport.appendingPathComponent("Steam/steamapps/common/wallpaper_engine/projects/myprojects", isDirectory: true)
        ]
        return candidates
    }

    static var auraSteamDownloadsRoot: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("AuraEngine/SteamDownloads", isDirectory: true)
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static var auraSteamWorkshopContentDir: URL {
        auraSteamDownloadsRoot.appendingPathComponent("steamapps/workshop/content/431960", isDirectory: true)
    }

    /// Scans all default Steam locations (or a specific custom folder) for Wallpaper Engine `project.json` items.
    static func scanDirectories(_ directories: [URL], existingWorkshopIDs: Set<String>) -> [DiscoveredSteamItem] {
        let fm = FileManager.default
        var results: [DiscoveredSteamItem] = []
        var seenPaths = Set<String>()

        for dir in directories {
            guard fm.fileExists(atPath: dir.path) else { continue }

            // Case 1: The directory itself IS a single Workshop item (contains project.json)
            let directProject = dir.appendingPathComponent("project.json")
            if fm.fileExists(atPath: directProject.path) {
                if let item = parseWorkshopFolder(dir, existingWorkshopIDs: existingWorkshopIDs),
                   !seenPaths.contains(item.folderURL.path) {
                    seenPaths.insert(item.folderURL.path)
                    results.append(item)
                }
                continue
            }

            // Case 2: Parent directory containing numbered Workshop subfolders (or nested steamapps/workshop/content/431960)
            let nestedContent = dir.appendingPathComponent("steamapps/workshop/content/431960")
            let scanRoot = fm.fileExists(atPath: nestedContent.path) ? nestedContent : dir

            guard let children = try? fm.contentsOfDirectory(at: scanRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
                continue
            }

            for child in children {
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: child.path, isDirectory: &isDir), isDir.boolValue else { continue }
                let projFile = child.appendingPathComponent("project.json")
                if fm.fileExists(atPath: projFile.path),
                   let item = parseWorkshopFolder(child, existingWorkshopIDs: existingWorkshopIDs),
                   !seenPaths.contains(item.folderURL.path) {
                    seenPaths.insert(item.folderURL.path)
                    results.append(item)
                }
            }
        }

        // Sort: directly supported Video/Web first, then Scene convertible, then alphabetical
        return results.sorted { a, b in
            if a.compatibility.isDirectlySupported != b.compatibility.isDirectlySupported {
                return a.compatibility.isDirectlySupported
            }
            return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        }
    }

    /// Parses a single Wallpaper Engine Workshop folder containing `project.json`.
    static func parseWorkshopFolder(_ folderURL: URL, existingWorkshopIDs: Set<String> = []) -> DiscoveredSteamItem? {
        let projectURL = folderURL.appendingPathComponent("project.json")
        guard let data = try? Data(contentsOf: projectURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let fm = FileManager.default
        let rawTitle = (json["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (rawTitle?.isEmpty == false) ? rawTitle! : folderURL.lastPathComponent
        let desc = (json["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawType = ((json["type"] as? String) ?? "").lowercased()
        let fileRel = (json["file"] as? String) ?? ""
        let previewRel = (json["preview"] as? String) ?? ""

        // Workshop ID from json or parent folder name
        let wsID: String
        if let idStr = json["workshopid"] as? String, !idStr.isEmpty {
            wsID = idStr
        } else if let idNum = json["workshopid"] as? NSNumber {
            wsID = idNum.stringValue
        } else {
            wsID = folderURL.lastPathComponent
        }

        // Tags
        var tags: [String] = ["Steam Workshop"]
        if let rawTags = json["tags"] as? [String] {
            tags.append(contentsOf: rawTags.prefix(4))
        }

        // Resolve preview path
        var previewPath: String? = nil
        if !previewRel.isEmpty {
            let candidate = folderURL.appendingPathComponent(previewRel)
            if fm.fileExists(atPath: candidate.path) {
                previewPath = candidate.path
            }
        }
        if previewPath == nil {
            for fallback in ["preview.jpg", "preview.png", "preview.gif"] {
                let candidate = folderURL.appendingPathComponent(fallback)
                if fm.fileExists(atPath: candidate.path) {
                    previewPath = candidate.path
                    break
                }
            }
        }

        // Resolve main file path
        var mainFilePath: String? = nil
        if !fileRel.isEmpty {
            let candidate = folderURL.appendingPathComponent(fileRel)
            if fm.fileExists(atPath: candidate.path) {
                mainFilePath = candidate.path
            }
        }

        // Extract Wallpaper Engine `general.properties` JSON for Web wallpapers
        var propertiesJSON: String? = nil
        if let general = json["general"] as? [String: Any],
           let props = general["properties"] as? [String: Any],
           !props.isEmpty,
           let propData = try? JSONSerialization.data(withJSONObject: props),
           let propStr = String(data: propData, encoding: .utf8) {
            propertiesJSON = propStr
        }

        // Determine compatibility
        let compatibility: SteamItemCompatibility
        switch rawType {
        case "video":
            if mainFilePath == nil {
                // Fallback: look for any video file inside folder
                mainFilePath = findFirstFile(in: folderURL, extensions: ["mp4", "webm", "mov", "m4v", "gif"])
            }
            compatibility = (mainFilePath != nil) ? .fullVideo : .unknown
        case "web":
            if mainFilePath == nil {
                let idx = folderURL.appendingPathComponent("index.html")
                if fm.fileExists(atPath: idx.path) { mainFilePath = idx.path }
            }
            compatibility = (mainFilePath != nil) ? .fullWeb : .unknown
        case "scene":
            // Check if a video or image already exists or can be extracted from scene.pkg / preview
            compatibility = (previewPath != nil || mainFilePath != nil) ? .sceneConvertible : .unknown
        case "application":
            if let fp = mainFilePath, fp.lowercased().hasSuffix(".app") {
                compatibility = .fullWeb
            } else {
                compatibility = .unsupportedApp
            }
        default:
            if let fp = mainFilePath {
                let ext = URL(fileURLWithPath: fp).pathExtension.lowercased()
                if ["mp4", "webm", "mov", "m4v", "gif"].contains(ext) {
                    compatibility = .fullVideo
                } else if ["html", "htm"].contains(ext) {
                    compatibility = .fullWeb
                } else {
                    compatibility = .unknown
                }
            } else {
                compatibility = .unknown
            }
        }

        return DiscoveredSteamItem(
            id: folderURL.path,
            workshopID: wsID,
            folderURL: folderURL,
            title: title,
            description: desc,
            rawType: rawType.isEmpty ? "unknown" : rawType,
            mainFilePath: mainFilePath,
            previewPath: previewPath,
            tags: tags,
            propertiesJSON: propertiesJSON,
            compatibility: compatibility,
            alreadyImported: existingWorkshopIDs.contains(wsID)
        )
    }

    private static func findFirstFile(in folder: URL, extensions: [String]) -> String? {
        guard let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else {
            return nil
        }
        return items.first { extensions.contains($0.pathExtension.lowercased()) }?.path
    }

    // MARK: - Wallpaper Engine PKGV Archive Asset Extractor (Full-Res .tex + Video + Image)

    /// Extracts the highest-resolution visual asset from a Wallpaper Engine `scene.pkg` (`PKGV00xx`) archive:
    /// 1. Embedded `.mp4`/`.webm` video or `.tex` with `isVideoMp4 == true`
    /// 2. Highest-resolution decoded `.tex` background texture (PNG/JPG/RGBA/DXT1/DXT3/DXT5 + LZ4)
    /// 3. Largest standard `.png`/`.jpg`/`.gif` file in the archive
    static func extractBestVisualFromScenePKG(pkgURL: URL, destDir: URL) -> URL? {
        guard let data = try? Data(contentsOf: pkgURL), data.count > 16 else { return nil }

        func readUInt32(at offset: Int) -> UInt32? {
            guard offset + 4 <= data.count else { return nil }
            return data.subdata(in: offset..<(offset + 4)).withUnsafeBytes { $0.load(as: UInt32.self) }.littleEndian
        }

        var cursor = 0
        guard let magicLen = readUInt32(at: cursor), magicLen > 0, magicLen < 32 else { return nil }
        cursor += 4
        guard cursor + Int(magicLen) <= data.count else { return nil }
        let magic = String(data: data.subdata(in: cursor..<(cursor + Int(magicLen))), encoding: .utf8) ?? ""
        guard magic.hasPrefix("PKGV") else { return nil }
        cursor += Int(magicLen)

        guard let entryCount = readUInt32(at: cursor), entryCount > 0, entryCount < 10000 else { return nil }
        cursor += 4

        struct PkgEntry {
            let name: String
            let offset: Int
            let size: Int
        }

        var entries: [PkgEntry] = []
        for _ in 0..<entryCount {
            guard let nameLen = readUInt32(at: cursor), nameLen > 0, nameLen < 512 else { return nil }
            cursor += 4
            guard cursor + Int(nameLen) + 8 <= data.count else { return nil }
            let name = String(data: data.subdata(in: cursor..<(cursor + Int(nameLen))), encoding: .utf8) ?? ""
            cursor += Int(nameLen)
            guard let relOffset = readUInt32(at: cursor), let size = readUInt32(at: cursor + 4) else { return nil }
            cursor += 8
            entries.append(PkgEntry(name: name, offset: Int(relOffset), size: Int(size)))
        }

        let dataStart = cursor
        func entrySlice(_ e: PkgEntry) -> Data? {
            let s = dataStart + e.offset
            let end = s + e.size
            guard s >= dataStart, end <= data.count, e.size > 0 else { return nil }
            return data.subdata(in: s..<end)
        }

        // Priority 1: Direct .mp4 / .webm video inside scene.pkg
        let videoEntries = entries
            .filter { ["mp4", "webm"].contains(URL(fileURLWithPath: $0.name).pathExtension.lowercased()) && $0.size > 8192 }
            .sorted { $0.size > $1.size }
        if let bestVid = videoEntries.first, let blob = entrySlice(bestVid) {
            try? FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
            let safeName = URL(fileURLWithPath: bestVid.name).lastPathComponent.replacingOccurrences(of: "'", with: "")
            let outURL = destDir.appendingPathComponent(safeName)
            if (try? blob.write(to: outURL)) != nil { return outURL }
        }

        // Priority 2: Decode full-resolution Wallpaper Engine `.tex` textures inside scene.pkg
        let ignoreKeywords = ["mask", "noise", "particle", "lut", "normal", "glow", "spark", "cloud_alpha", "effect", "cursor", "shadow"]
        struct RankedTex {
            let entry: PkgEntry
            let score: Int
            let isVideo: Bool
        }
        var rankedTexes: [RankedTex] = []
        for e in entries where URL(fileURLWithPath: e.name).pathExtension.lowercased() == "tex" && e.size > 64 {
            guard let blob = entrySlice(e), let hdr = SteamTexDecoder.peekHeader(data: blob) else { continue }
            let lowerName = e.name.lowercased()
            let pixels = hdr.imgWidth * hdr.imgHeight
            // Skip tiny sprite/mask textures unless nothing else exists
            var score = pixels
            if hdr.isVideoMp4 { score += 50_000_000 }
            if ignoreKeywords.contains(where: { lowerName.contains($0) }) {
                score /= 10
            }
            if lowerName.contains("background") || lowerName.contains("bg") || lowerName.contains("wallpaper") || lowerName.contains("main") {
                score = Int(Double(score) * 1.5)
            }
            // Prefer landscape aspect ratios for desktop monitors
            if hdr.imgWidth > hdr.imgHeight && hdr.imgWidth >= 800 {
                score = Int(Double(score) * 1.25)
            }
            rankedTexes.append(RankedTex(entry: e, score: score, isVideo: hdr.isVideoMp4))
        }

        for candidate in rankedTexes.sorted(by: { $0.score > $1.score }).prefix(6) {
            if let blob = entrySlice(candidate.entry) {
                let baseName = URL(fileURLWithPath: candidate.entry.name).deletingPathExtension().lastPathComponent
                if let decoded = SteamTexDecoder.decode(data: blob, baseName: baseName, destDir: destDir) {
                    return decoded.outputURL
                }
            }
        }

        // Priority 3: Standard embedded PNG / JPEG / GIF inside scene.pkg
        let imageEntries = entries
            .filter { ["png", "jpg", "jpeg", "gif"].contains(URL(fileURLWithPath: $0.name).pathExtension.lowercased()) && $0.size > 8192 }
            .sorted { $0.size > $1.size }
        if let bestImg = imageEntries.first, let blob = entrySlice(bestImg) {
            try? FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
            let safeName = URL(fileURLWithPath: bestImg.name).lastPathComponent.replacingOccurrences(of: "'", with: "")
            let outURL = destDir.appendingPathComponent(safeName)
            if (try? blob.write(to: outURL)) != nil { return outURL }
        }

        return nil
    }

    // MARK: - Steam Workshop URL / ID Parser & SteamCMD Helper

    /// Extracts one or more numeric Steam Workshop IDs from URLs or comma/whitespace-separated text.
    static func extractWorkshopIDs(from input: String) -> [String] {
        var ids: [String] = []
        let tokens = input.components(separatedBy: CharacterSet(charactersIn: " ,\n\t;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for token in tokens {
            if token.allSatisfy(\.isNumber), token.count >= 6 {
                if !ids.contains(token) { ids.append(token) }
            } else if let comps = URLComponents(string: token),
                      let idVal = comps.queryItems?.first(where: { $0.name == "id" })?.value,
                      idVal.allSatisfy(\.isNumber), idVal.count >= 6 {
                if !ids.contains(idVal) { ids.append(idVal) }
            }
        }
        return ids
    }

    /// Detects if `steamcmd` is installed on this Mac.
    static func detectSteamCMDPath() -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let candidates = [
            "/opt/homebrew/bin/steamcmd",
            "/usr/local/bin/steamcmd",
            "\(home)/steamcmd/steamcmd.sh",
            "\(home)/Library/Application Support/Steam/steamcmd/steamcmd.sh"
        ]
        for path in candidates {
            if fm.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    /// Builds a clean shell command that downloads the given Workshop IDs into AuraEngine's SteamDownloads folder.
    /// Includes `+@sSteamCmdForcePlatformType windows` so macOS SteamCMD can download Windows-only Wallpaper Engine (431960) items.
    static func buildSteamCMDCommand(ids: [String], username: String) -> String {
        let cmdBin = detectSteamCMDPath() ?? "steamcmd"
        let installDir = auraSteamDownloadsRoot.path
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let loginArg = trimmedUser.isEmpty ? "+login YOUR_STEAM_USERNAME" : "+login \"\(trimmedUser)\""
        let downloadArgs = ids.map { "+workshop_download_item \(wallpaperEngineAppID) \($0)" }.joined(separator: " ")
        return "\"\(cmdBin)\" +@sSteamCmdForcePlatformType windows +force_install_dir \"\(installDir)\" \(loginArg) \(downloadArgs) +quit"
    }

    /// Sentinel file written by the Terminal download script when `steamcmd` finishes so Better Engine can auto-import immediately.
    static func doneSentinelURL(batchID: String) -> URL {
        auraSteamDownloadsRoot.appendingPathComponent(".betterengine_done_\(batchID)")
    }

    /// Attempts a silent background SteamCMD download (zero Terminal windows!) using SteamCMD's cached login token.
    /// If SteamCMD isn't installed, no username is set, or Steam requires an interactive password/Steam Guard prompt,
    /// calls `onCompletion(false, true)` so the caller can automatically fall back to Terminal.
    static func runSilentWorkshopDownload(
        ids: [String],
        username: String,
        onStatus: @escaping (String) -> Void,
        onCompletion: @escaping (_ success: Bool, _ needsInteractiveLogin: Bool) -> Void
    ) {
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUser.isEmpty, let cmdBin = detectSteamCMDPath() else {
            DispatchQueue.main.async { onCompletion(false, true) }
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: cmdBin)
            var args: [String] = [
                "+@sSteamCmdForcePlatformType", "windows",
                "+force_install_dir", auraSteamDownloadsRoot.path,
                "+login", trimmedUser
            ]
            for id in ids {
                args.append(contentsOf: ["+workshop_download_item", wallpaperEngineAppID, id])
            }
            args.append("+quit")
            proc.arguments = args
            // Prevent hanging on password prompt by closing stdin
            proc.standardInput = FileHandle.nullDevice

            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = pipe

            var fullLog = ""
            var sawNeedsLogin = false
            var downloadedCount = 0

            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
                fullLog += chunk
                let lower = chunk.lowercased()
                if lower.contains("password:") || lower.contains("steam guard") || lower.contains("two-factor") ||
                   lower.contains("cached credentials not found") || lower.contains("invalid password") ||
                   lower.contains("account logon denied") || lower.contains("confirm the login in the steam mobile app") {
                    sawNeedsLogin = true
                    if proc.isRunning { proc.terminate() }
                }
                if lower.contains("success. downloaded item") {
                    downloadedCount += 1
                    DispatchQueue.main.async {
                        onStatus("Downloaded \(downloadedCount)/\(ids.count)…")
                    }
                } else if lower.contains("downloading item") {
                    DispatchQueue.main.async {
                        onStatus("Downloading via SteamCMD…")
                    }
                }
            }

            do {
                try proc.run()
                proc.waitUntilExit()
                pipe.fileHandleForReading.readabilityHandler = nil
            } catch {
                DispatchQueue.main.async { onCompletion(false, true) }
                return
            }

            let ok = (downloadedCount > 0) || (proc.terminationStatus == 0 && !sawNeedsLogin && fullLog.lowercased().contains("success"))
            DispatchQueue.main.async {
                if ok {
                    onCompletion(true, false)
                } else {
                    onCompletion(false, true)
                }
            }
        }
    }

    /// Launches a SteamCMD Workshop download script directly in macOS Terminal.app via an executable `.command` file
    /// (requires zero Apple Events / Automation permissions and works reliably on macOS Sequoia).
    /// Automatically closes its own Terminal window when finished cleanly.
    @discardableResult
    static func launchWorkshopDownloadInTerminal(ids: [String], username: String) -> String? {
        let installDir = auraSteamDownloadsRoot.path
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let downloadArgs = ids.map { "+workshop_download_item \(wallpaperEngineAppID) \($0)" }.joined(separator: " ")
        let batchID = UUID().uuidString.prefix(8).lowercased()
        let sentinelPath = doneSentinelURL(batchID: String(batchID)).path
        try? FileManager.default.removeItem(atPath: sentinelPath)

        let userSetupBlock: String
        if trimmedUser.isEmpty {
            userSetupBlock = """
            echo ""
            read "STEAM_USER?Enter your Steam username (account owning Wallpaper Engine): "
            """
        } else {
            let safeUser = trimmedUser.replacingOccurrences(of: "\"", with: "\\\"")
            userSetupBlock = "STEAM_USER=\"\(safeUser)\""
        }

        let scriptBody = """
        #!/bin/zsh
        export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/steamcmd:$PATH"
        MY_TTY="$(tty 2>/dev/null || true)"
        clear
        echo "====================================================="
        echo "  Better Engine — Steam Workshop Downloader (431960)"
        echo "====================================================="
        echo "Downloading item(s): \(ids.joined(separator: ", "))"

        STEAMCMD_BIN="$(command -v steamcmd || true)"
        if [ -z "$STEAMCMD_BIN" ] && [ -x "$HOME/steamcmd/steamcmd.sh" ]; then
            STEAMCMD_BIN="$HOME/steamcmd/steamcmd.sh"
        fi

        if [ -z "$STEAMCMD_BIN" ]; then
            echo ""
            echo "SteamCMD is not installed yet."
            if command -v brew >/dev/null 2>&1; then
                echo "Installing SteamCMD via Homebrew..."
                brew install --cask steamcmd
                STEAMCMD_BIN="$(command -v steamcmd || true)"
            else
                echo "Please install Homebrew (https://brew.sh) and run: brew install --cask steamcmd"
                echo ""
                read "?Press Enter to close..."
                exit 1
            fi
        fi

        \(userSetupBlock)

        echo ""
        echo "Signing in as $STEAM_USER (uses cached Steam session if available)..."
        "$STEAMCMD_BIN" +@sSteamCmdForcePlatformType windows +force_install_dir "\(installDir)" +login "$STEAM_USER" \(downloadArgs) +quit
        STATUS=$?

        echo "done:$STATUS" > "\(sentinelPath)"

        if [ $STATUS -eq 0 ]; then
            echo ""
            echo "====================================================="
            echo "Downloaded! Better Engine is auto-importing now..."
            echo "Closing this Terminal window..."
            echo "====================================================="
            sleep 0.8
            if [ -n "$MY_TTY" ]; then
                (sleep 0.2 && osascript -e "tell application \\"Terminal\\" to close (every window whose tty of selected tab is \\"$MY_TTY\\")" >/dev/null 2>&1) &!
            fi
            exit 0
        else
            echo ""
            echo "SteamCMD exited with status $STATUS. Check any message above."
            read "?Press Enter to close this window..."
            if [ -n "$MY_TTY" ]; then
                (sleep 0.2 && osascript -e "tell application \\"Terminal\\" to close (every window whose tty of selected tab is \\"$MY_TTY\\")" >/dev/null 2>&1) &!
            fi
            exit $STATUS
        fi
        """

        let ok = openShellScriptInTerminal(scriptBody, filename: "aura_steam_download.command")
        return ok ? String(batchID) : nil
    }

    /// Opens an arbitrary shell command in macOS Terminal.app via an executable `.command` file.
    @discardableResult
    static func launchInTerminal(command: String) -> Bool {
        let scriptBody = """
        #!/bin/zsh
        export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
        clear
        echo "=== Better Engine Terminal Helper ==="
        echo "Running: \(command)"
        echo ""
        \(command)
        echo ""
        echo "Done! You can now switch back to Better Engine and click 'Re-check'."
        read "?Press Enter to close this window..."
        """
        return openShellScriptInTerminal(scriptBody, filename: "aura_helper.command")
    }

    private static func openShellScriptInTerminal(_ body: String, filename: String) -> Bool {
        let fm = FileManager.default
        let scriptURL = auraSteamDownloadsRoot.appendingPathComponent(filename)
        do {
            try body.write(to: scriptURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        } catch {
            return false
        }

        let terminalURL = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        if fm.fileExists(atPath: terminalURL.path) {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.open([scriptURL], withApplicationAt: terminalURL, configuration: cfg, completionHandler: nil)
            return true
        }
        return NSWorkspace.shared.open(scriptURL)
    }
}
