import SwiftUI
import UniformTypeIdentifiers

struct WallpaperGridView: View {
    @ObservedObject var library: LibraryManager
    let items: [WallpaperItem]
    let onOpenSceneEditor: (WallpaperItem) -> Void

    @State private var isDropTargeted = false

    private let columns = [
        GridItem(.adaptive(minimum: 185, maximum: 240), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            if items.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(AuraTheme.textTertiary)
                    Text("No wallpapers here yet")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AuraTheme.textPrimary)
                    Text("Drop MP4, MOV, WebM, GIF, HTML folders, or Steam Workshop folders here.")
                        .font(.system(size: 12))
                        .foregroundStyle(AuraTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 360)
                .padding()
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(items) { item in
                        WallpaperCardView(
                            item: item,
                            isSelected: library.selectedWallpaperID == item.id,
                            isActive: isWallpaperActive(item),
                            onSelect: {
                                library.selectedWallpaperID = item.id
                            },
                            onDoubleClick: {
                                library.selectedWallpaperID = item.id
                                library.applyWallpaper(item, toDisplayID: library.selectedDisplayID)
                            },
                            onFavorite: {
                                library.toggleFavorite(item)
                            },
                            onEditScene: {
                                onOpenSceneEditor(item)
                            },
                            onDelete: {
                                library.deleteWallpaper(item)
                            }
                        )
                    }
                }
                .padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AuraTheme.windowBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                .foregroundStyle(AuraTheme.accent)
                .padding(10)
                .opacity(isDropTargeted ? 1 : 0)
                .animation(.easeInOut(duration: 0.15), value: isDropTargeted)
        )
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            var urls: [URL] = []
            let group = DispatchGroup()
            for provider in providers {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                        urls.append(url)
                    } else if let url = item as? URL {
                        urls.append(url)
                    }
                }
            }
            group.notify(queue: .main) {
                if !urls.isEmpty {
                    library.handleDroppedURLs(urls)
                }
            }
            return true
        }
    }

    private func isWallpaperActive(_ item: WallpaperItem) -> Bool {
        if library.settings.cloneAcrossAllDisplays {
            return library.settings.masterWallpaperID == item.id
        }
        return library.settings.displayAssignments.values.contains(item.id)
    }
}

private struct WallpaperCardView: View {
    let item: WallpaperItem
    let isSelected: Bool
    let isActive: Bool
    let onSelect: () -> Void
    let onDoubleClick: () -> Void
    let onFavorite: () -> Void
    let onEditScene: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                thumbnailView
                    .frame(maxWidth: .infinity)
                    .frame(height: 118)
                    .clipped()

                // Minimal, unobtrusive overlays
                HStack(alignment: .center, spacing: 5) {
                    Text(item.type.shortName)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.black.opacity(0.58))
                        .foregroundStyle(Color.white.opacity(0.9))
                        .clipShape(RoundedRectangle(cornerRadius: 5))

                    if item.hasNativeMouseTracking == true {
                        Image(systemName: "cursorarrow.motionlines")
                            .font(.system(size: 9.5, weight: .medium))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 2.5)
                            .background(Color.black.opacity(0.58))
                            .foregroundStyle(Color.white.opacity(0.88))
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .help("Native mouse tracking / parallax supported")
                    }

                    Spacer()

                    if isActive {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(AuraTheme.statusGreen)
                                .frame(width: 6, height: 6)
                            Text("Active")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.black.opacity(0.62))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }

                    if isHovered || item.isFavorite {
                        Button(action: onFavorite) {
                            Image(systemName: item.isFavorite ? "star.fill" : "star")
                                .font(.system(size: 11))
                                .foregroundStyle(item.isFavorite ? Color(hex: "#fbbf24") : .white.opacity(0.85))
                                .padding(4.5)
                                .background(Color.black.opacity(0.58))
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(7)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(AuraTheme.textPrimary)
                    .lineLimit(1)
                Text(item.subtitle.isEmpty ? item.type.displayName : item.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(AuraTheme.textTertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(isHovered ? AuraTheme.cardHoverBackground : AuraTheme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(
                    isSelected ? AuraTheme.accent : (isHovered ? AuraTheme.borderHover : AuraTheme.borderSubtle),
                    lineWidth: isSelected ? 1.75 : 1
                )
        )
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) { onDoubleClick() }
        .onTapGesture(count: 1) { onSelect() }
        .contextMenu {
            Button("Apply to Desktop", action: onDoubleClick)
            Button(item.isFavorite ? "Remove from Favorites" : "Add to Favorites", action: onFavorite)
            if item.type == .scene {
                Button("Customize in Scene Editor", action: onEditScene)
            }
            if !item.isBuiltIn {
                Divider()
                Button("Delete Wallpaper", role: .destructive, action: onDelete)
            }
        }
    }

    @ViewBuilder
    private var thumbnailView: some View {
        GeometryReader { geo in
            if let thumbPath = item.thumbnailPath, let nsImage = NSImage(contentsOfFile: thumbPath) {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            } else {
                // Subtle, understated slate preview for procedural presets without static thumbnails
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(hex: item.previewGradient.first ?? "#1c1d22"),
                            Color(hex: item.previewGradient.last ?? "#262830")
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .saturation(0.55)
                    .brightness(-0.08)

                    Image(systemName: item.type.iconName)
                        .font(.system(size: 24, weight: .ultraLight))
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
        }
    }
}
