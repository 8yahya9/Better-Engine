import Foundation
import SwiftUI

enum WallpaperType: String, Codable, CaseIterable, Identifiable {
    case scene = "scene"
    case web = "web"
    case video = "video"
    case application = "application"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .scene: return "Scene (2D & 3D)"
        case .web: return "Web"
        case .video: return "Video"
        case .application: return "Application"
        }
    }

    var shortName: String {
        switch self {
        case .scene: return "Scene"
        case .web: return "Web"
        case .video: return "Video"
        case .application: return "App"
        }
    }

    var iconName: String {
        switch self {
        case .scene: return "square.stack.3d.up"
        case .web: return "globe"
        case .video: return "play.rectangle"
        case .application: return "macwindow"
        }
    }

    var accentColor: Color {
        switch self {
        case .scene: return Color(hex: "#94a3b8")
        case .web: return Color(hex: "#94a3b8")
        case .video: return Color(hex: "#94a3b8")
        case .application: return Color(hex: "#94a3b8")
        }
    }
}

enum ScalingMode: String, Codable, CaseIterable, Identifiable {
    case fill = "fill"
    case fit = "fit"
    case stretch = "stretch"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fill: return "Fill (Cover)"
        case .fit: return "Fit (Contain)"
        case .stretch: return "Stretch"
        }
    }
}

enum Scene3DMode: String, Codable, CaseIterable, Identifiable {
    case none = "none"
    case starfield = "starfield"
    case auroraShader = "aurora"
    case crystalOrbit = "crystals"
    case neonGrid = "neonGrid"
    case liquidMesh = "liquidMesh"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "None (2D Only)"
        case .starfield: return "3D Starfield Tunnel"
        case .auroraShader: return "3D Volumetric Aurora"
        case .crystalOrbit: return "3D Orbiting Crystals"
        case .neonGrid: return "3D Synthwave Terrain"
        case .liquidMesh: return "3D Liquid Nebula"
        }
    }
}

enum ParticlePreset: String, Codable, CaseIterable, Identifiable {
    case none = "none"
    case embers = "embers"
    case rain = "rain"
    case snow = "snow"
    case sakura = "sakura"
    case bokeh = "bokeh"
    case fireflies = "fireflies"
    case matrix = "matrix"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "None"
        case .embers: return "Floating Embers"
        case .rain: return "Neon Rain"
        case .snow: return "Gentle Snow"
        case .sakura: return "Sakura Petals"
        case .bokeh: return "Soft Bokeh"
        case .fireflies: return "Fireflies"
        case .matrix: return "Digital Sparks"
        }
    }
}

enum AudioVisualizerStyle: String, Codable, CaseIterable, Identifiable {
    case none = "none"
    case bars = "bars"
    case ring = "ring"
    case wave = "wave"
    case ambientGlow = "ambientGlow"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "None"
        case .bars: return "Spectrum Bars"
        case .ring: return "Radial Ring"
        case .wave: return "Audio Wave"
        case .ambientGlow: return "Ambient Pulse Only"
        }
    }
}

/// Authentic per-layer Wallpaper Engine shader effect extracted directly from `scene.json`
/// along with its decoded painted mask texture (`masks/*.tex`) and exact shader uniforms.
struct SceneLayerEffect: Codable, Equatable {
    /// Recognized shader type: "shake", "foliagesway", "waterwaves", "waterripple",
    /// "waterflow", "scroll", "pulse", "godrays", "spin", "chromakey", "tint", "blur"
    var kind: String
    /// Decoded PNG path for `g_Texture1` painted opacity/weight mask (nil = unmasked full layer)
    var maskPath: String? = nil
    /// Decoded PNG path for `g_Texture2` painted flow/direction map (used by shake / waterflow)
    var flowMapPath: String? = nil
    var speed: Double = 1.0
    var strength: Double = 0.5
    var scale: Double = 1.0
    var scrollX: Double = 0.0
    var scrollY: Double = 0.0
    var boundsMin: Double = 0.0
    var boundsMax: Double = 1.0
    var direction: Double = 0.0       // Direction angle in radians
    var centerX: Double = 0.5         // Normalized 0...1 (top-left origin)
    var centerY: Double = 0.5
    var colorHex: String? = nil       // Tint / godrays / chromakey color
    var timeOffset: Double = 0.0
    var noiseSpeed: Double = 1.0
}

/// Authentic Wallpaper Engine particle system parsed directly from `particles/*.json`
/// and `scene.json` `instanceoverride`, including its decoded `.tex` sprite texture.
struct SteamParticleEmitter: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String = ""
    /// Decoded PNG path for the emitter's actual `.tex` sprite texture (nil = clean procedural fallback)
    var spritePath: String? = nil
    /// Fallback shape when referencing a Windows stock sprite: "softCircle", "spark", "petal", "flake", "streak"
    var spriteShape: String = "softCircle"
    /// "lighter" (additive), "screen", or "normal" (translucent)
    var blendMode: String = "normal"

    // Position & spawn region in normalized ortho space (0...1, Y-down)
    var originX: Double = 0.5
    var originY: Double = 0.5
    var scaleX: Double = 1.0
    var scaleY: Double = 1.0
    var parallaxX: Double = 1.0
    var parallaxY: Double = 1.0
    /// Half-extents of box/sphere spawn region in normalized ortho units
    var spawnMinX: Double = 0.0
    var spawnMinY: Double = 0.0
    var spawnMaxX: Double = 0.5
    var spawnMaxY: Double = 0.5
    var isSphereEmitter: Bool = false

    // Emission & lifetime
    var maxCount: Int = 100
    var rate: Double = 12.0
    var startTime: Double = 4.0
    var lifeMin: Double = 2.0
    var lifeMax: Double = 5.0

    // Size in ortho pixels (rendered proportionally to canvas height / orthoHeight)
    var sizeMin: Double = 8.0
    var sizeMax: Double = 20.0
    var sizeEndScale: Double = 1.0

    // Kinematics in ortho pixels / sec (Y-down!)
    var velMinX: Double = -15.0
    var velMinY: Double = -15.0
    var velMaxX: Double = 15.0
    var velMaxY: Double = 15.0
    var gravityX: Double = 0.0
    var gravityY: Double = 0.0
    var drag: Double = 0.0
    var turbulenceScale: Double = 0.008
    var turbulenceSpeed: Double = 1.0
    var turbulenceStrength: Double = 0.0
    var oscillateFreq: Double = 0.0
    var oscillateScale: Double = 0.0

    // Appearance & rotation
    var alphaMin: Double = 0.7
    var alphaMax: Double = 1.0
    var fadeInTime: Double = 0.15     // Normalized 0...1 of lifetime
    var fadeOutTime: Double = 0.85    // Normalized 0...1 of lifetime
    var rotMin: Double = 0.0
    var rotMax: Double = 0.0
    var angVelMin: Double = 0.0
    var angVelMax: Double = 0.0
    var colorMinHex: String = "#ffffff"
    var colorMaxHex: String = "#ffffff"
    var zOrder: Int = 999
}

struct SceneLayer: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var name: String = ""
    var imagePath: String
    // Normalized coordinates in scene ortho space (0...1, origin at top-left, center of layer)
    var centerX: Double = 0.5
    var centerY: Double = 0.5
    var widthRatio: Double = 1.0   // layer width / scene width
    var heightRatio: Double = 1.0  // layer height / scene height
    var rotationRad: Double = 0.0
    var alpha: Double = 1.0
    var blendMode: String = "normal" // normal, screen, lighter, multiply
    var parallaxX: Double = 0.0
    var parallaxY: Double = 0.0
    var scrollX: Double = 0.0        // UV scroll speed (units/sec)
    var scrollY: Double = 0.0
    var swayAmount: Double = 0.0     // Gentle foliage/water sway
    var pulseAmount: Double? = nil   // Gentle breathing glow/opacity (lamps, godrays, fog)
    var waveAmount: Double? = nil    // Gentle water shimmer oscillation
    var tintColor: String? = nil     // Optional RGB tint (e.g. "#ffffff")
    var pixelated: Bool = false      // Preserve crisp pixel art (e.g. Yoshi's Island)
    var isVideo: Bool = false        // True when layer is an embedded MP4/WebM video texture
    /// Real masked Wallpaper Engine effects parsed from `scene.json` (`effects` array)
    var effects: [SceneLayerEffect]? = nil
}

struct SceneConfig: Codable, Equatable {
    // Background Layer
    var backgroundImagePath: String? = nil
    var layers: [SceneLayer]? = nil       // Multi-layer Steam / custom scene layers (back-to-front)
    var steamParticles: [SteamParticleEmitter]? = nil // Real parsed Wallpaper Engine particle emitters
    var sceneParserVersion: Int? = nil    // Bumped to 2 for real masked WebGL shaders + particle emitters
    var sceneAspectWidth: Double? = nil   // Original ortho width (e.g. 1920, 3440)
    var sceneAspectHeight: Double? = nil  // Original ortho height (e.g. 1080, 1440)
    var clearColor: String? = nil         // Original scene clear color hex
    var gradientColorA: String = "#090d1f"
    var gradientColorB: String = "#1a1142"
    var gradientColorC: String = "#0b2a3c"
    var gradientAngle: Double = 135.0
    var imageParallax: Double = 24.0
    var imageBreathing: Double = 0.03
    var waterRipples: Bool = false

    // 3D Layer
    var mode3D: Scene3DMode = .auroraShader
    var primaryColor: String = "#7c5cff"
    var secondaryColor: String = "#00e5ff"
    var accentColor: String = "#ff4fd8"
    var speed3D: Double = 1.0
    var cameraParallax: Double = 0.65

    // Particle Layer
    var particlePreset: ParticlePreset = .bokeh
    var particleCount: Int = 90
    var particleSpeed: Double = 1.0
    var particleSize: Double = 1.0
    var particleColor: String = "#a8e6ff"
    var particleMouseForce: Double = 0.7

    // Dynamic Lighting Layer
    var lightingEnabled: Bool = true
    var lightOrbCount: Int = 3
    var lightIntensity: Double = 0.65
    var cursorGlowEnabled: Bool = true
    var cursorGlowColor: String = "#5ce1e6"
    var cursorGlowRadius: Double = 260.0
    var vignetteStrength: Double = 0.45

    // Audio Reactivity
    var audioReactive: Bool = true
    var audioSensitivity: Double = 1.2
    var visualizerStyle: AudioVisualizerStyle = .ambientGlow

    // Interactive Clock Overlay (optional scene widget)
    var showClockWidget: Bool = false

    // Custom Script Layer (runs every frame: function update(ctx, state) { ... })
    var customScriptEnabled: Bool = false
    var customScript: String = """
    // Available: ctx (CanvasRenderingContext2D), state { time, dt, width, height, mouse: {x, y, down}, audioLevel, bands }
    // Example: subtle orbiting spark
    const cx = state.width * 0.5 + Math.cos(state.time * 0.7) * 180;
    const cy = state.height * 0.5 + Math.sin(state.time * 0.9) * 90;
    ctx.save();
    ctx.globalCompositeOperation = 'lighter';
    const g = ctx.createRadialGradient(cx, cy, 0, cx, cy, 50 + state.audioLevel * 80);
    g.addColorStop(0, 'rgba(255,255,255,0.45)');
    g.addColorStop(1, 'rgba(255,255,255,0)');
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.arc(cx, cy, 50 + state.audioLevel * 80, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
    """
}

enum ApplicationSourceMode: String, Codable, CaseIterable, Identifiable {
    case windowMirror = "windowMirror"
    case localCommand = "localCommand"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .windowMirror: return "Live App Window Mirror"
        case .localCommand: return "Executable / Web App Process"
        }
    }
}

struct ApplicationConfig: Codable, Equatable {
    var mode: ApplicationSourceMode = .windowMirror
    // For Window Mirror (ScreenCaptureKit)
    var targetAppBundleID: String = ""
    var targetAppName: String = ""
    var targetWindowTitle: String = ""
    var targetWindowID: UInt32 = 0
    // For Local Command / App Process
    var executablePath: String = ""
    var arguments: String = ""
    var workingDirectory: String = ""
    var webPreviewURL: String = "" // Optional localhost URL the launched app serves
}

struct WallpaperSettings: Codable, Equatable {
    var scaling: ScalingMode = .fill
    var playbackRate: Double = 1.0
    var volume: Double = 0.0 // Muted by default so desktop isn't noisy
    var isMuted: Bool = true
    var brightness: Double = 1.0 // 0.2 ... 1.6
    var saturation: Double = 1.0 // 0.0 ... 2.0
    var blurRadius: Double = 0.0 // 0 ... 25
    var opacity: Double = 1.0 // 0.1 ... 1.0
    var mouseInteractive: Bool = true
    var audioReactive: Bool = true
    var fpsLimit: Int = 60
    var customProperties: [String: String] = [:]

    // Per-wallpaper Desktop Widget color overrides (optional for full backward compatibility)
    var widgetTextColorHex: String? = nil
    var widgetAccentColorHex: String? = nil
    var widgetShadowStrength: Double? = nil

    // Per-wallpaper toggle for parsed Steam Scene shader effects & particles (defaults to true)
    var enableSteamEffects: Bool? = nil
}

struct WallpaperItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var subtitle: String = ""
    var type: WallpaperType
    var createdAt: Date = Date()
    var isBuiltIn: Bool = false
    var isFavorite: Bool = false
    var tags: [String] = []

    // Source paths / URLs
    var filePath: String? = nil      // Video path, local HTML path, or imported folder
    var remoteURL: String? = nil     // Online URL for Web wallpapers
    var inlineHTML: String? = nil    // Built-in Web wallpapers
    var thumbnailPath: String? = nil // Cached PNG thumbnail
    var previewGradient: [String] = ["#1e1b4b", "#312e81", "#0f172a"]

    // Steam Workshop metadata & Web user properties (optional for full backward compatibility)
    var steamWorkshopID: String? = nil
    var webPropertiesJSON: String? = nil
    var hasNativeMouseTracking: Bool? = nil

    // Type-specific configurations
    var sceneConfig: SceneConfig? = nil
    var appConfig: ApplicationConfig? = nil

    // Per-wallpaper playback & visual settings
    var settings: WallpaperSettings = WallpaperSettings()
}

struct WallpaperPlaylist: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var wallpaperIDs: [UUID]
    var intervalMinutes: Double = 15.0
    var shuffle: Bool = false
    var isEnabled: Bool = false
}
