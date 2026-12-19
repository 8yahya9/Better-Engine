import SwiftUI

struct MenuBarView: View {
    @ObservedObject var library: LibraryManager
    let onOpenStudio: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AuraBrandLogo(size: 22)
                Text("Better Engine")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(AuraTheme.textPrimary)
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(library.isAutoPaused ? AuraTheme.statusAmber : AuraTheme.statusGreen)
                        .frame(width: 6, height: 6)
                    Text(library.isAutoPaused ? "Paused" : "Active")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(AuraTheme.textSecondary)
                }
            }

            if let active = library.wallpaper(for: library.settings.masterWallpaperID) {
                HStack(spacing: 8) {
                    Image(systemName: active.type.iconName)
                        .font(.system(size: 12))
                        .foregroundStyle(AuraTheme.textSecondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(active.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AuraTheme.textPrimary)
                            .lineLimit(1)
                        Text(active.type.displayName)
                            .font(.system(size: 10.5))
                            .foregroundStyle(AuraTheme.textTertiary)
                    }
                    Spacer()
                }
                .padding(8)
                .background(AuraTheme.cardBackground)
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(AuraTheme.borderSubtle, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }

            HStack(spacing: 8) {
                Button {
                    library.toggleManualPause()
                } label: {
                    Label(library.settings.isManuallyPaused ? "Resume" : "Pause",
                          systemImage: library.settings.isManuallyPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(AuraTheme.inputBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                Button {
                    library.toggleGlobalMute()
                } label: {
                    Label(library.settings.isGloballyMuted ? "Unmute" : "Mute",
                          systemImage: library.settings.isGloballyMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(AuraTheme.inputBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }

            Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

            Text("RECENT")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(AuraTheme.textTertiary)

            ForEach(library.wallpapers.prefix(5)) { item in
                Button {
                    library.applyWallpaper(item)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.type.iconName)
                            .font(.system(size: 11.5))
                            .foregroundStyle(AuraTheme.textSecondary)
                            .frame(width: 15)
                        Text(item.name)
                            .font(.system(size: 12))
                            .foregroundStyle(AuraTheme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        if library.settings.masterWallpaperID == item.id {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(AuraTheme.accent)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Rectangle().fill(AuraTheme.borderSubtle).frame(height: 1)

            Button {
                onOpenStudio()
            } label: {
                Text("Open Better Engine")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(AuraTheme.accent)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)

            HStack {
                Button("Hide Wallpaper") {
                    library.stopWallpapers()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(AuraTheme.textSecondary)

                Spacer()

                Button("Quit", action: onQuit)
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(AuraTheme.textSecondary)
            }
        }
        .padding(14)
        .frame(width: 265)
        .background(AuraTheme.sidebarBackground)
        .tint(AuraTheme.accent)
    }
}
