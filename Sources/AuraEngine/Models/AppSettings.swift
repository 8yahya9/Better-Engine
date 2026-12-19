import Foundation

enum PauseBehavior: String, Codable, CaseIterable, Identifiable {
    case keepRunning = "keepRunning"
    case pause = "pause"
    case muteOnly = "muteOnly"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .keepRunning: return "Keep Running"
        case .pause: return "Pause Wallpaper"
        case .muteOnly: return "Mute Audio Only"
        }
    }
}

enum AudioInputMode: String, Codable, CaseIterable, Identifiable {
    case simulated = "simulated"
    case liveInput = "liveInput"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .simulated: return "Ambient Pulse (No Mic Needed)"
        case .liveInput: return "Live Audio Input (Mic / Loopback)"
        }
    }
}

struct AppSettings: Codable, Equatable {
    // Per-display wallpaper assignments: displayID string -> Wallpaper UUID
    var displayAssignments: [String: UUID] = [:]
    var cloneAcrossAllDisplays: Bool = true
    var masterWallpaperID: UUID? = nil

    // Global playback controls
    var isManuallyPaused: Bool = false
    var isGloballyMuted: Bool = false
    var globalFPSLimit: Int = 60

    // Smart Performance & Power Rules
    var onFullscreenApp: PauseBehavior = .pause
    var onBatteryPower: PauseBehavior = .keepRunning
    var onLowPowerMode: PauseBehavior = .pause
    var pauseWhenScreenLocked: Bool = true

    // Audio Reactivity
    var audioInputMode: AudioInputMode = .simulated

    // Playlist
    var playlistEnabled: Bool = false
    var playlistIntervalMinutes: Double = 15.0
    var playlistShuffle: Bool = false
    var playlistWallpaperIDs: [UUID] = []

    // UI
    var showMenuBarIcon: Bool = true
    var launchOpenStudioWindow: Bool = true

    // Rainmeter-style Desktop Widget Overlay (optional for backward-compatible decoding)
    var widgetConfig: WidgetConfig? = nil

    // Remembered Steam username for 1-click SteamCMD Workshop downloads (password is NEVER stored)
    var savedSteamUsername: String? = nil

    // Global Mouse Tracking switch (only runs GlobalMouseMonitor when an active wallpaper uses it)
    var allowMouseTracking: Bool? = true

    // Sync macOS's static wallpaper at full resolution across Spaces so Mission Control & 3-finger swipes are tear-free
    var syncStaticWallpaperForMissionControl: Bool? = true
    var originalSystemWallpaperPath: String? = nil
}

enum RainmeterSkinStyle: String, Codable, CaseIterable, Identifiable {
    case mond = "mond"
    case minimal = "minimal"
    case glassCard = "glassCard"
    case splitBold = "splitBold"
    case cyberHUD = "cyberHUD"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .mond: return "Mond Classic"
        case .minimal: return "Minimal Clean"
        case .glassCard: return "Frosted Glass"
        case .splitBold: return "Split Stacked"
        case .cyberHUD: return "Tech Mono HUD"
        }
    }

    var description: String {
        switch self {
        case .mond: return "Spaced weekday header, clean date & minimal time"
        case .minimal: return "Crisp ultra-clean clock & subtle date"
        case .glassCard: return "Translucent frosted card with optional audio bars"
        case .splitBold: return "Oversized stacked hours & minutes with accent bar"
        case .cyberHUD: return "Monospace digital readout with live system stats"
        }
    }
}

enum WidgetAnchor: String, Codable, CaseIterable, Identifiable {
    case topLeft, topCenter, topRight
    case middleLeft, center, middleRight
    case bottomLeft, bottomCenter, bottomRight

    var id: String { rawValue }
}

enum WidgetFontWeight: String, Codable, CaseIterable, Identifiable {
    case ultraLight = "Ultra Light"
    case light = "Light"
    case regular = "Regular"
    case medium = "Medium"
    case semibold = "Semibold"
    case bold = "Bold"
    case heavy = "Heavy"

    var id: String { rawValue }
}

struct WidgetConfig: Codable, Equatable {
    var enabled: Bool = false
    var skin: RainmeterSkinStyle = .mond
    var anchor: WidgetAnchor = .center
    var offsetX: Double = 0.0   // -400 ... 400 px
    var offsetY: Double = -40.0 // -400 ... 400 px

    // Typography
    var fontFamily: String = "Quicksand"
    var headerFontFamily: String? = "Anurati" // Authentic Mond weekday header font (Anurati, Syncopate, Major Mono Display, Sacramento)
    var fontWeight: WidgetFontWeight = .medium
    var scale: Double = 1.0      // 0.5 ... 2.2 overall multiplier
    var letterSpacing: Double = 2.0

    // Independent Element Sizes (optional for backward compatibility)
    var headerSize: Double? = 56.0   // Weekday / primary header (e.g. SATURDAY)
    var othersScale: Double? = 1.15  // Scales Date, Time, Greeting & System Stats together at the same time
    var dateSize: Double? = 20.0
    var timeSize: Double? = 26.0
    var statsSize: Double? = 14.0
    var lineSpacing: Double? = 10.0  // Vertical spacing between lines

    // Styling
    var textColorHex: String = "#ffffff"
    var accentColorHex: String = "#93c5fd"
    var opacity: Double = 0.94
    var shadowStrength: Double = 0.65

    // Content & Rainmeter Modules
    var use24Hour: Bool = true
    var showSeconds: Bool = false
    var showDate: Bool = true
    var showSystemStats: Bool = false
    var showAudioVisualizer: Bool = false
    var customGreeting: String = ""
}
