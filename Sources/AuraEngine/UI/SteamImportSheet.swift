import SwiftUI
import AppKit

/// Effortless 1-click Steam Workshop Hub for Better Engine:
/// 1. Browse Workshop directly inside the app — click any wallpaper -> 1-click Download & Auto-Import (or batch Queue!).
/// 2. Paste URL / ID — auto-detects Steam links from clipboard, remembers your Steam username.
/// 3. Local / Scan — auto-scans downloaded Workshop folders for import/upgrade.
struct SteamImportSheet: View {
    @ObservedObject var library: LibraryManager
    @Binding var isExpanded: Bool
    var onClose: (() -> Void)? = nil
    @State private var isNativeFullscreen: Bool = false

    enum Tab: Int {
        case browse = 0
        case pasteURL = 1
        case localScan = 2
    }

    @State private var activeTab: Tab = .browse
    @StateObject private var browser = SteamBrowserController()
    @State private var searchQuery: String = ""

    // Remembered Steam username (never stores password)
    @State private var steamUsername: String = ""
    @State private var steamCMDPath: String? = SteamWorkshopImporter.detectSteamCMDPath()

    // Batch download queue
    @State private var queuedIDs: [String] = []
    @State private var activeWatchTimer: Timer? = nil
    @State private var activeDownloadStatus: String? = nil

    // Tab 2: Paste URL state
    @State private var urlInput: String = ""
    @State private var clipboardIDs: [String] = []
    @State private var copiedCommand: Bool = false

    // Tab 3: Local Scanner state
    @State private var customFolders: [URL] = []
    @State private var discoveredItems: [DiscoveredSteamItem] = []
    @State private var selectedIDs: Set<String> = []
    @State private var isImporting: Bool = false
    @State private var statusBanner: String? = nil

    private let quickFilters: [(label: String, url: String)] = [
        ("Popular", "https://steamcommunity.com/app/431960/workshop/"),
        ("Video (Best)", "https://steamcommunity.com/workshop/browse/?appid=431960&requiredtags[]=Video&browsesort=trend&section=readytouseitems"),
        ("Web", "https://steamcommunity.com/workshop/browse/?appid=431960&requiredtags[]=Web&browsesort=trend&section=readytouseitems"),
        ("Scene", "https://steamcommunity.com/workshop/browse/?appid=431960&requiredtags[]=Scene&browsesort=trend&section=readytouseitems"),
        ("Top All Time", "https://steamcommunity.com/workshop/browse/?appid=431960&browsesort=toprated&section=readytouseitems&actualsort=toprated&p=1&days=-1")
    ]

    private var parsedPasteIDs: [String] {
        SteamWorkshopImporter.extractWorkshopIDs(from: urlInput)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Header
            HStack(spacing: 10) {
                if isExpanded && !isNativeFullscreen {
                    // Clear macOS traffic lights when sidebar is hidden in windowed mode
                    Spacer().frame(width: 64)
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(AuraTheme.inputBackground)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                        .frame(width: 30, height: 30)
                    SteamMarkIcon(size: 16, color: AuraTheme.textPrimary)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Steam Workshop")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(AuraTheme.textPrimary)
                    Text("Browse, 1-click download & auto-import Wallpaper Engine (431960) items")
                        .font(.system(size: 11))
                        .foregroundStyle(AuraTheme.textSecondary)
                }

                Spacer()

                // Compact Steam Username input (saved automatically)
                HStack(spacing: 6) {
                    Image(systemName: "person.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(AuraTheme.textTertiary)
                    TextField("Steam username", text: $steamUsername)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .frame(width: 130)
                        .onChange(of: steamUsername) { _, newVal in
                            library.updateSettings { $0.savedSteamUsername = newVal }
                        }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(AuraTheme.inputBackground)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .help("Saved locally so you don't have to retype it (password is never stored)")

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 12))
                        .foregroundStyle(isExpanded ? AuraTheme.accent : AuraTheme.textSecondary)
                        .frame(width: 28, height: 24)
                        .background(AuraTheme.inputBackground)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help(isExpanded ? "Show Sidebar" : "Hide Sidebar (Wide Mode)")

                Button {
                    toggleWorkshopFullscreen()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isNativeFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(isNativeFullscreen ? "Exit Fullscreen" : "Fullscreen")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(AuraTheme.textPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(AuraTheme.inputBackground)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                if let close = onClose {
                    Button("Back", action: close)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(AuraTheme.toolbarBackground)

            Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

            // Tab Switcher + Live Auto-Import Banner
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    tabButton(.browse, title: "Browse Workshop", icon: "safari")
                    tabButton(.pasteURL, title: "Paste URL / ID", icon: "link")
                    tabButton(.localScan, title: "Downloaded (\(discoveredItems.count))", icon: "folder")
                }

                Spacer()

                if let dlStatus = activeDownloadStatus {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(dlStatus)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(AuraTheme.accent)
                            .lineLimit(1)
                    }
                } else if isImporting {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Decoding & importing…")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(AuraTheme.accent)
                    }
                } else if let msg = statusBanner {
                    Label(msg, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(AuraTheme.statusGreen)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(AuraTheme.sidebarBackground)

            Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

            // Live Clipboard Auto-Detect Banner (works across all tabs if you copy a Steam link in Safari/Chrome!)
            if !clipboardIDs.isEmpty && activeTab != .pasteURL {
                HStack(spacing: 10) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 12))
                        .foregroundStyle(AuraTheme.accent)
                    Text("Steam Workshop link on clipboard (#\(clipboardIDs.joined(separator: ", #")))")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(AuraTheme.textPrimary)
                    Spacer()
                    Button("Download & Apply") {
                        let ids = clipboardIDs
                        clipboardIDs = []
                        startDownloadAndAutoImport(ids: ids)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button {
                        clipboardIDs = []
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(AuraTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(AuraTheme.accent.opacity(0.12))
                Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)
            }

            // Tab Content
            Group {
                switch activeTab {
                case .browse:
                    browseWorkshopTab
                case .pasteURL:
                    pasteURLTab
                case .localScan:
                    localScannerTab
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .background(AuraTheme.windowBackground)
        .onAppear {
            steamUsername = library.settings.savedSteamUsername ?? ""
            steamCMDPath = SteamWorkshopImporter.detectSteamCMDPath()
            checkClipboardForWorkshopURL()
            rescan()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            checkClipboardForWorkshopURL()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in
            isNativeFullscreen = true
            isExpanded = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
            isNativeFullscreen = false
            isExpanded = false
        }
        .onDisappear {
            activeWatchTimer?.invalidate()
            activeWatchTimer = nil
        }
    }

    // MARK: - Tab 1: Embedded Steam Workshop Browser (1-Click Download & Auto-Import!)

    private var browseWorkshopTab: some View {
        VStack(spacing: 0) {
            // Browser Navigation & Quick Filter Chips
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Button { browser.goBack() } label: {
                        Image(systemName: "chevron.left").frame(width: 24, height: 22)
                    }
                    .buttonStyle(.plain)
                    .disabled(!browser.canGoBack)
                    .opacity(browser.canGoBack ? 1 : 0.35)

                    Button { browser.goForward() } label: {
                        Image(systemName: "chevron.right").frame(width: 24, height: 22)
                    }
                    .buttonStyle(.plain)
                    .disabled(!browser.canGoForward)
                    .opacity(browser.canGoForward ? 1 : 0.35)

                    Button { browser.reload() } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11)).frame(width: 24, height: 22)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 4)
                .background(AuraTheme.inputBackground)
                .clipShape(RoundedRectangle(cornerRadius: 6))

                // Native Workshop Search Box
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(AuraTheme.textTertiary)
                    TextField("Search Steam Workshop…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .frame(width: 170)
                        .onSubmit {
                            browser.searchWorkshop(searchQuery)
                        }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(AuraTheme.inputBackground)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 6))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(quickFilters, id: \.label) { f in
                            Button {
                                browser.load(f.url)
                            } label: {
                                Text(f.label)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(AuraTheme.textSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4.5)
                                    .background(AuraTheme.inputBackground)
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if browser.isLoading {
                    ProgressView().controlSize(.small)
                }

                Button {
                    if let url = URL(string: browser.currentURL) {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label("Open in Safari", systemImage: "arrow.up.right.square")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AuraTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(AuraTheme.inputBackground)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("Browse in your default browser — copy any Steam Workshop link and switch back to Better Engine for 1-click download!")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(AuraTheme.toolbarBackground)

            Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

            // Live Steam Workshop WebView
            SteamWorkshopBrowserView(
                controller: browser,
                initialURL: quickFilters[0].url
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

            // Smart Bottom 1-Click Action Bar
            HStack(spacing: 10) {
                if let wsID = browser.detectedWorkshopID {
                    let alreadyImported = library.importedSteamWorkshopIDs.contains(wsID)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(browser.pageTitle.isEmpty ? "Workshop Item #\(wsID)" : browser.pageTitle)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(AuraTheme.textPrimary)
                            .lineLimit(1)
                        Text(alreadyImported ? "Workshop #\(wsID) • Already in your library" : "Workshop #\(wsID) • Ready for 1-click download & auto-import")
                            .font(.system(size: 11))
                            .foregroundStyle(alreadyImported ? AuraTheme.statusGreen : AuraTheme.textSecondary)
                    }

                    Spacer()

                    Button {
                        if !queuedIDs.contains(wsID) {
                            queuedIDs.append(wsID)
                        }
                    } label: {
                        Label(queuedIDs.contains(wsID) ? "Queued" : "+ Queue", systemImage: queuedIDs.contains(wsID) ? "checkmark" : "plus")
                            .font(.system(size: 11.5, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(AuraTheme.inputBackground)
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)

                    Button {
                        startDownloadAndAutoImport(ids: [wsID])
                    } label: {
                        Label("Download & Apply", systemImage: "arrow.down.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6.5)
                            .background(AuraTheme.accent)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                } else {
                    Image(systemName: "hand.tap")
                        .font(.system(size: 13))
                        .foregroundStyle(AuraTheme.textTertiary)
                    Text("Click any wallpaper above to enable 1-click Download & Auto-Import (tip: Video & Web work best on Mac).")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AuraTheme.textSecondary)
                        .lineLimit(1)
                    Spacer()
                }

                if !queuedIDs.isEmpty {
                    Rectangle().fill(AuraTheme.borderSubtle).frame(width: 1, height: 22)

                    Button {
                        let batch = queuedIDs
                        queuedIDs.removeAll()
                        startDownloadAndAutoImport(ids: batch)
                    } label: {
                        Label("Download Queue (\(queuedIDs.count))", systemImage: "square.and.arrow.down.on.square")
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(AuraTheme.statusGreen)
                            .foregroundStyle(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)

                    Button {
                        queuedIDs.removeAll()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(AuraTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear Queue")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AuraTheme.toolbarBackground)
        }
    }

    // MARK: - Tab 2: Quick Paste URL / ID

    private var pasteURLTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !clipboardIDs.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "doc.on.clipboard")
                        .foregroundStyle(AuraTheme.accent)
                    Text("Steam Workshop link detected on your clipboard (#\(clipboardIDs.joined(separator: ", #")))")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Button("Download & Apply Now") {
                        startDownloadAndAutoImport(ids: clipboardIDs)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(10)
                .background(AuraTheme.accent.opacity(0.12))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AuraTheme.accent.opacity(0.3), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Paste Steam Workshop URL(s) or Item ID(s)")
                    .font(.system(size: 13, weight: .semibold))
                Text("Paste one or more links (e.g. `https://steamcommunity.com/sharedfiles/filedetails/?id=1234567890`). Better Engine downloads and auto-imports them automatically.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(AuraTheme.textSecondary)

                TextEditor(text: $urlInput)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(height: 110)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(AuraTheme.inputBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(AuraTheme.borderSubtle))

                if !parsedPasteIDs.isEmpty {
                    Label("Detected \(parsedPasteIDs.count) Workshop ID(s): \(parsedPasteIDs.joined(separator: ", "))", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(AuraTheme.statusGreen)
                }
            }

            // SteamCMD status box
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: steamCMDPath != nil ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(steamCMDPath != nil ? AuraTheme.statusGreen : AuraTheme.statusAmber)
                    Text(steamCMDPath != nil ? "SteamCMD ready (\(steamCMDPath!))" : "SteamCMD not installed yet")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Button("Re-check") {
                        steamCMDPath = SteamWorkshopImporter.detectSteamCMDPath()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11.5))
                }

                if steamCMDPath == nil {
                    HStack {
                        Text("brew install --cask steamcmd")
                            .font(.system(size: 11.5, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.35))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        Button("Install in Terminal") {
                            _ = SteamWorkshopImporter.launchInTerminal(command: "brew install --cask steamcmd")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .padding(12)
            .background(AuraTheme.cardBackground)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AuraTheme.borderSubtle, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Spacer()

            HStack {
                Button {
                    let cmd = SteamWorkshopImporter.buildSteamCMDCommand(ids: parsedPasteIDs, username: steamUsername)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(cmd, forType: .string)
                    copiedCommand = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedCommand = false }
                } label: {
                    Label(copiedCommand ? "Copied!" : "Copy SteamCMD Command", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .disabled(parsedPasteIDs.isEmpty)

                Spacer()

                Button {
                    startDownloadAndAutoImport(ids: parsedPasteIDs)
                } label: {
                    Label("Download & Auto-Import (\(parsedPasteIDs.count))", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(parsedPasteIDs.isEmpty ? Color.white.opacity(0.08) : AuraTheme.accent)
                        .foregroundStyle(parsedPasteIDs.isEmpty ? AuraTheme.textTertiary : .white)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .disabled(parsedPasteIDs.isEmpty)
            }
        }
        .padding(18)
    }

    // MARK: - Tab 3: Local / Downloaded Scanner

    private var localScannerTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button { pickFolder() } label: {
                    Label("Browse Folder…", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.bordered)

                Button { rescan() } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)

                Spacer()

                Text("Auto-scans Steam & Better Engine Workshop downloads")
                    .font(.system(size: 11))
                    .foregroundStyle(AuraTheme.textTertiary)
            }

            if discoveredItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(AuraTheme.textTertiary)
                    Text("No downloaded Steam wallpapers yet")
                        .font(.system(size: 13.5, weight: .medium))
                    Text("Use the Browse Workshop tab to download wallpapers with 1 click, or browse a folder copied from Windows.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AuraTheme.textSecondary)
                    Button("Browse Steam Workshop") {
                        activeTab = .browse
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(AuraTheme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                List {
                    ForEach(discoveredItems) { item in
                        HStack(spacing: 12) {
                            Toggle("", isOn: Binding(
                                get: { selectedIDs.contains(item.id) },
                                set: { checked in
                                    if checked { selectedIDs.insert(item.id) }
                                    else { selectedIDs.remove(item.id) }
                                }
                            ))
                            .labelsHidden()
                            .disabled(!item.compatibility.canImport)

                            Group {
                                if let p = item.previewPath, let img = NSImage(contentsOfFile: p) {
                                    Image(nsImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                } else {
                                    ZStack {
                                        AuraTheme.inputBackground
                                        Image(systemName: "photo")
                                            .foregroundStyle(AuraTheme.textTertiary)
                                    }
                                }
                            }
                            .frame(width: 68, height: 42)
                            .clipShape(RoundedRectangle(cornerRadius: 6))

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.title)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .lineLimit(1)
                                    if item.alreadyImported {
                                        Text("IMPORTED")
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(AuraTheme.statusGreen.opacity(0.18))
                                            .foregroundStyle(AuraTheme.statusGreen)
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                    }
                                }
                                Text("#\(item.workshopID) • \(item.rawType)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(AuraTheme.textSecondary)
                            }

                            Spacer()

                            compatibilityBadge(item.compatibility)
                        }
                        .padding(.vertical, 3)
                    }
                }
                .listStyle(.inset)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            HStack {
                Text("\(discoveredItems.count) downloaded item(s)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(AuraTheme.textSecondary)
                Spacer()
                Button("Import / Upgrade Selected (\(selectedIDs.count))") {
                    let chosen = discoveredItems.filter { selectedIDs.contains($0.id) && $0.compatibility.canImport }
                    importItems(chosen)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isImporting || selectedIDs.isEmpty)
            }
        }
        .padding(16)
    }

    // MARK: - 1-Click Download + Automatic Watcher + Auto-Import Engine

    private func startDownloadAndAutoImport(ids: [String]) {
        guard !ids.isEmpty else { return }
        statusBanner = nil
        activeDownloadStatus = "Downloading \(ids.count) item(s)…"

        // Try silent background SteamCMD first (no Terminal popup when Steam login is cached!)
        SteamWorkshopImporter.runSilentWorkshopDownload(
            ids: ids,
            username: steamUsername,
            onStatus: { status in
                activeDownloadStatus = status
            },
            onCompletion: { success, needsInteractive in
                if success {
                    activeDownloadStatus = nil
                    finalizeDownloadedIDs(ids)
                } else if needsInteractive {
                    launchTerminalFallback(ids: ids)
                } else {
                    activeDownloadStatus = nil
                    statusBanner = "Download failed — check Steam login"
                }
            }
        )
    }

    private func launchTerminalFallback(ids: [String]) {
        guard let batchID = SteamWorkshopImporter.launchWorkshopDownloadInTerminal(ids: ids, username: steamUsername) else {
            activeDownloadStatus = nil
            statusBanner = "Could not open Terminal"
            return
        }

        let sentinel = SteamWorkshopImporter.doneSentinelURL(batchID: batchID)
        activeDownloadStatus = "Sign in via Terminal — auto-importing when done…"

        activeWatchTimer?.invalidate()
        var elapsedTicks = 0
        activeWatchTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { timer in
            elapsedTicks += 1
            if elapsedTicks > 900 {
                timer.invalidate()
                activeWatchTimer = nil
                activeDownloadStatus = nil
                return
            }

            if FileManager.default.fileExists(atPath: sentinel.path) {
                timer.invalidate()
                activeWatchTimer = nil
                try? FileManager.default.removeItem(at: sentinel)
                activeDownloadStatus = nil
                finalizeDownloadedIDs(ids)
            }
        }
    }

    private func finalizeDownloadedIDs(_ ids: [String]) {
        rescan()
        let idSet = Set(ids)
        let matched = discoveredItems.filter { idSet.contains($0.workshopID) && $0.compatibility.canImport }
        if !matched.isEmpty {
            importItems(matched)
        } else {
            statusBanner = "Download finished — check Downloaded tab"
        }
    }

    private func importItems(_ items: [DiscoveredSteamItem]) {
        guard !items.isEmpty, !isImporting else { return }
        isImporting = true
        statusBanner = nil

        DispatchQueue.global(qos: .userInitiated).async {
            var importedList: [WallpaperItem] = []
            for item in items {
                if let wp = library.prepareSteamWorkshopItemOffMainThread(item) {
                    importedList.append(wp)
                }
            }

            DispatchQueue.main.async {
                for wp in importedList {
                    library.commitPreparedSteamWallpaper(wp)
                }
                if let first = importedList.first {
                    library.applyWallpaper(first, toDisplayID: library.selectedDisplayID)
                }
                isImporting = false
                rescan()
                if let first = importedList.first {
                    statusBanner = importedList.count == 1
                        ? "Imported & Applied: \(first.name)"
                        : "Imported \(importedList.count) wallpapers!"
                }
            }
        }
    }

    private func rescan() {
        let dirs = customFolders + SteamWorkshopImporter.defaultSearchDirectories
        let found = SteamWorkshopImporter.scanDirectories(dirs, existingWorkshopIDs: library.importedSteamWorkshopIDs)
        discoveredItems = found
        selectedIDs = Set(found.filter { $0.compatibility.isDirectlySupported && !$0.alreadyImported }.map(\.id))
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            if !customFolders.contains(url) { customFolders.insert(url, at: 0) }
            rescan()
        }
    }

    private func toggleWorkshopFullscreen() {
        guard let win = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        let currentlyFS = win.styleMask.contains(.fullScreen)
        if !currentlyFS {
            isExpanded = true
        } else {
            isExpanded = false
        }
        win.toggleFullScreen(nil)
    }

    private func checkClipboardForWorkshopURL() {
        if let str = NSPasteboard.general.string(forType: .string) {
            clipboardIDs = SteamWorkshopImporter.extractWorkshopIDs(from: str)
        }
    }

    private func tabButton(_ tab: Tab, title: String, icon: String) -> some View {
        let selected = activeTab == tab
        return Button {
            activeTab = tab
            if tab == .localScan { rescan() }
            if tab == .pasteURL { checkClipboardForWorkshopURL() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11.5))
                Text(title).font(.system(size: 12, weight: selected ? .semibold : .regular))
            }
            .foregroundStyle(selected ? AuraTheme.textPrimary : AuraTheme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .background(selected ? Color.white.opacity(0.11) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private func compatibilityBadge(_ compat: SteamItemCompatibility) -> some View {
        let color: Color
        switch compat {
        case .fullVideo: color = AuraTheme.statusGreen
        case .fullWeb: color = AuraTheme.accent
        case .sceneConvertible: color = Color(hex: "#94a3b8")
        case .unsupportedApp: color = AuraTheme.textTertiary
        case .unknown: color = AuraTheme.statusAmber
        }
        return Text(compat.rawValue)
            .font(.system(size: 10.5, weight: .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(color.opacity(0.14))
            .foregroundStyle(color)
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}
