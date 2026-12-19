import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum SidebarDestination: Hashable {
    case all
    case downloaded
    case favorites
    case category(WallpaperType)
    case steamWorkshop
    case widgets
    case sceneEditor
    case settings
}

struct MainStudioView: View {
    @ObservedObject var library: LibraryManager

    @State private var selection: SidebarDestination = .all
    @State private var searchText: String = ""
    @State private var editorSourceItem: WallpaperItem? = nil
    @State private var isWorkshopExpanded: Bool = false

    @State private var showWebSheet = false
    @State private var showAppSheet = false

    private var filteredWallpapers: [WallpaperItem] {
        var list = library.wallpapers
        switch selection {
        case .all:
            break
        case .downloaded:
            list = list.filter { !$0.isBuiltIn }
        case .favorites:
            list = list.filter { $0.isFavorite }
        case .category(let type):
            list = list.filter { $0.type == type }
        case .steamWorkshop, .widgets, .sceneEditor, .settings:
            break
        }

        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter {
                $0.name.lowercased().contains(q) ||
                $0.subtitle.lowercased().contains(q) ||
                $0.tags.contains(where: { $0.lowercased().contains(q) })
            }
        }
        return list
    }

    var body: some View {
        HStack(spacing: 0) {
            if !(selection == .steamWorkshop && isWorkshopExpanded) {
                sidebarView

                Rectangle()
                    .fill(AuraTheme.borderSubtle)
                    .frame(width: 1)
            }

            if selection == .steamWorkshop {
                SteamImportSheet(
                    library: library,
                    isExpanded: $isWorkshopExpanded
                )
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            } else if selection == .widgets {
                WidgetStudioView(library: library)
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
            } else if selection == .sceneEditor {
                SceneEditorView(library: library, sourceItem: editorSourceItem) {
                    selection = .all
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            } else if selection == .settings {
                SettingsView(library: library)
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
            } else {
                VStack(spacing: 0) {
                    topToolbar
                    Rectangle()
                        .fill(AuraTheme.borderSubtle)
                        .frame(height: 1)
                    HStack(spacing: 0) {
                        WallpaperGridView(
                            library: library,
                            items: filteredWallpapers,
                            onOpenSceneEditor: { item in
                                editorSourceItem = item
                                selection = .sceneEditor
                            }
                        )
                        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(1)
                        Rectangle()
                            .fill(AuraTheme.borderSubtle)
                            .frame(width: 1)
                        InspectorView(library: library) { item in
                            editorSourceItem = item
                            selection = .sceneEditor
                        }
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
            }
        }
        .frame(minWidth: 1020, minHeight: 640)
        .background(AuraTheme.windowBackground)
        .tint(AuraTheme.accent)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showWebSheet) {
            AddWebWallpaperSheet(library: library)
                .tint(AuraTheme.accent)
        }
        .sheet(isPresented: $showAppSheet) {
            AddApplicationWallpaperSheet(library: library)
                .tint(AuraTheme.accent)
        }
    }

    private var sidebarView: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Clean Minimal Brand Header (extra top spacing clears macOS traffic lights cleanly)
            HStack(spacing: 10) {
                AuraBrandLogo(size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Better Engine")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(AuraTheme.textPrimary)
                    Text("Live Wallpapers")
                        .font(.system(size: 10.5))
                        .foregroundStyle(AuraTheme.textTertiary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 34)
            .padding(.bottom, 12)

            sidebarSection("Library")
            sidebarRow(.all, title: "All Wallpapers", icon: "square.grid.2x2", count: library.wallpapers.count)
            sidebarRow(.downloaded, title: "Downloaded", icon: "arrow.down.circle", count: library.wallpapers.filter { !$0.isBuiltIn }.count)
            sidebarRow(.favorites, title: "Favorites", icon: "star", count: library.wallpapers.filter(\.isFavorite).count)

            sidebarSection("Types")
            ForEach(WallpaperType.allCases) { type in
                sidebarRow(
                    .category(type),
                    title: type.displayName,
                    icon: type.iconName,
                    count: library.wallpapers.filter { $0.type == type }.count
                )
            }

            sidebarSection("Tools")
            sidebarRow(.widgets, title: "Desktop Widgets", icon: "clock")
            sidebarRow(.sceneEditor, title: "Scene Editor", icon: "slider.horizontal.3") {
                editorSourceItem = nil
                selection = .sceneEditor
            }

            Button {
                selection = .steamWorkshop
            } label: {
                let isSel = selection == .steamWorkshop
                HStack(spacing: 9) {
                    SteamMarkIcon(size: 14, color: isSel ? AuraTheme.textPrimary : AuraTheme.textSecondary)
                        .frame(width: 18)
                    Text("Steam Workshop")
                        .font(.system(size: 12.5, weight: isSel ? .medium : .regular))
                        .foregroundStyle(isSel ? AuraTheme.textPrimary : AuraTheme.textPrimary.opacity(0.84))
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(isSel ? Color.white.opacity(0.10) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .contentShape(RoundedRectangle(cornerRadius: 7))
                .padding(.horizontal, 8)
            }
            .buttonStyle(.plain)

            sidebarRow(.settings, title: "Settings & Displays", icon: "gearshape")

            Spacer()

            // Minimal Engine Status Footer
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(library.isAutoPaused ? AuraTheme.statusAmber : AuraTheme.statusGreen)
                        .frame(width: 7, height: 7)
                    Text(library.isAutoPaused ? (library.pauseReason ?? "Paused") : "Running")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(AuraTheme.textSecondary)
                        .lineLimit(1)
                    Spacer()
                }

                HStack(spacing: 6) {
                    Button {
                        library.toggleManualPause()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: library.settings.isManuallyPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 10))
                            Text(library.settings.isManuallyPaused ? "Resume" : "Pause")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)

                    Button {
                        library.toggleGlobalMute()
                    } label: {
                        Image(systemName: library.settings.isGloballyMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 11))
                            .frame(width: 34)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help(library.settings.isGloballyMuted ? "Unmute Audio" : "Mute Audio")
                }
            }
            .padding(11)
            .background(Color.white.opacity(0.035))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(AuraTheme.borderSubtle, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .padding(10)
        }
        .frame(width: 210)
        .background(AuraTheme.sidebarBackground)
    }

    private var topToolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(AuraTheme.textTertiary)
                TextField("Search wallpapers…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(AuraTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(AuraTheme.inputBackground)
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(AuraTheme.borderSubtle, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .frame(maxWidth: 260)

            Spacer()

            Button {
                selection = .steamWorkshop
            } label: {
                HStack(spacing: 6) {
                    SteamMarkIcon(size: 13, color: AuraTheme.textPrimary.opacity(0.9))
                    Text("Steam Workshop")
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(AuraTheme.inputBackground)
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    importVideoDialog()
                } label: {
                    Label("Import Video (MP4, MOV, WebM, GIF)…", systemImage: "play.rectangle")
                }

                Button {
                    showWebSheet = true
                } label: {
                    Label("Add Web Wallpaper (URL or HTML)…", systemImage: "globe")
                }

                Button {
                    editorSourceItem = nil
                    selection = .sceneEditor
                } label: {
                    Label("New 2D / 3D Scene…", systemImage: "square.stack.3d.up")
                }

                Button {
                    showAppSheet = true
                } label: {
                    Label("Add Application Wallpaper…", systemImage: "macwindow")
                }

                Divider()

                Button {
                    selection = .steamWorkshop
                } label: {
                    Label("Import from Steam Workshop…", systemImage: "arrow.down.circle")
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Add")
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background(Color.white.opacity(0.12))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.12), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AuraTheme.toolbarBackground)
    }

    private func sidebarSection(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(AuraTheme.textTertiary)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 2)
    }

    private func sidebarRow(
        _ dest: SidebarDestination,
        title: String,
        icon: String,
        count: Int? = nil,
        customAction: (() -> Void)? = nil
    ) -> some View {
        let isSel = selection == dest
        return Button {
            if let action = customAction {
                action()
            } else {
                selection = dest
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: isSel ? .medium : .regular))
                    .foregroundStyle(isSel ? AuraTheme.textPrimary : AuraTheme.textSecondary)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 12.5, weight: isSel ? .medium : .regular))
                    .foregroundStyle(isSel ? AuraTheme.textPrimary : AuraTheme.textPrimary.opacity(0.84))
                    .lineLimit(1)
                Spacer()
                if let c = count {
                    Text("\(c)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(isSel ? AuraTheme.textSecondary : AuraTheme.textTertiary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(isSel ? Color.white.opacity(0.10) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .contentShape(RoundedRectangle(cornerRadius: 7))
            .padding(.horizontal, 8)
        }
        .buttonStyle(.plain)
    }

    private func importVideoDialog() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .movie, .gif]
        if panel.runModal() == .OK {
            for url in panel.urls {
                if let item = library.importVideoFile(url: url) {
                    library.applyWallpaper(item, toDisplayID: library.selectedDisplayID)
                }
            }
        }
    }
}
