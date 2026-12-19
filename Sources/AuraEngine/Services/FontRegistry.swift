import Foundation
import AppKit
import CoreText
import SwiftUI

struct RainmeterFontEntry: Identifiable, Hashable {
    let id: String
    let family: String
    let displayName: String
    let rainmeterOrigin: String
    let isBundled: Bool

    init(family: String, displayName: String? = nil, origin: String, isBundled: Bool = true) {
        self.id = family
        self.family = family
        self.displayName = displayName ?? family
        self.rainmeterOrigin = origin
        self.isBundled = isBundled
    }
}

/// Registers bundled open-source Rainmeter fonts + user-imported `.ttf`/`.otf` fonts via CoreText,
/// and resolves both static and variable font weights (`wght` axis 100–900) cleanly for SwiftUI.
final class FontRegistry: ObservableObject {
    static let shared = FontRegistry()

    @Published private(set) var userImportedFamilies: [String] = []
    @Published private(set) var registeredFamilies: Set<String> = []

    /// Curated database of iconic fonts used by the most popular Rainmeter skins.
    static let rainmeterDatabase: [RainmeterFontEntry] = [
        RainmeterFontEntry(family: "Anurati", origin: "Mond (Weekday Header)"),
        RainmeterFontEntry(family: "Quicksand", origin: "Mond (Date & Time)"),
        RainmeterFontEntry(family: "Major Mono Display", displayName: "Major Mono", origin: "Stencil / Geometric"),
        RainmeterFontEntry(family: "Syncopate", origin: "Simple Epoca / Sci-Fi"),
        RainmeterFontEntry(family: "Montserrat", origin: "JaxCore / ModularClocks"),
        RainmeterFontEntry(family: "Poppins", origin: "JaxCore / ValliStart"),
        RainmeterFontEntry(family: "Raleway", origin: "Elegance 2 / Cleartext"),
        RainmeterFontEntry(family: "Josefin Sans", origin: "Minimal Geometric"),
        RainmeterFontEntry(family: "Bebas Neue", origin: "ModularClocks / Split"),
        RainmeterFontEntry(family: "Oswald", origin: "Condensed Display"),
        RainmeterFontEntry(family: "Orbitron", origin: "Neon Space / Sci-Fi"),
        RainmeterFontEntry(family: "JetBrains Mono", origin: "SysDash / Tech HUD"),
        RainmeterFontEntry(family: "Space Mono", origin: "Enigma / Retro Mono"),
        RainmeterFontEntry(family: "Playfair Display", origin: "Editorial Serif"),
        RainmeterFontEntry(family: "Cinzel", origin: "Classic / Lofi Serif"),
        RainmeterFontEntry(family: "Sacramento", origin: "Mond Script Header"),
        RainmeterFontEntry(family: "System", displayName: "SF Pro", origin: "Native macOS", isBundled: false)
    ]

    private let userFontsDir: URL

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("AuraEngine/Fonts", isDirectory: true)
        self.userFontsDir = appSupport
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
    }

    /// Call once at app startup to register all bundled Rainmeter fonts + any user-imported fonts.
    func registerAllFonts() {
        // 1. Register fonts bundled inside Better Engine.app/Contents/Resources/Fonts/
        if let resURL = Bundle.main.resourceURL?.appendingPathComponent("Fonts", isDirectory: true) {
            registerFonts(in: resURL, isUserFolder: false)
        }
        // 2. Register user-imported custom fonts (e.g. Anurati.otf or any custom .ttf/.otf)
        registerFonts(in: userFontsDir, isUserFolder: true)
    }

    @discardableResult
    func importUserFont(from url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        guard ["ttf", "otf", "ttc"].contains(ext) else { return nil }
        let dest = userFontsDir.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.copyItem(at: url, to: dest)
        } catch {
            return nil
        }
        return registerSingleFont(at: dest, isUserFolder: true)
    }

    private func registerFonts(in directory: URL, isUserFolder: Bool) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        for url in files {
            let ext = url.pathExtension.lowercased()
            if ["ttf", "otf", "ttc"].contains(ext) {
                _ = registerSingleFont(at: url, isUserFolder: isUserFolder)
            }
        }
    }

    private func registerSingleFont(at url: URL, isUserFolder: Bool) -> String? {
        var error: Unmanaged<CFError>?
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)

        if let descs = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
           let first = descs.first,
           let family = CTFontDescriptorCopyAttribute(first, kCTFontFamilyNameAttribute) as? String {
            DispatchQueue.main.async {
                self.registeredFamilies.insert(family)
                if isUserFolder && !self.userImportedFamilies.contains(family) {
                    self.userImportedFamilies.append(family)
                    self.userImportedFamilies.sort()
                }
            }
            return family
        }
        return nil
    }

    /// Resolves a SwiftUI `Font` for any bundled, user-imported, or macOS system font family
    /// with true variable-font `wght` axis support!
    static func resolveFont(family: String, size: CGFloat, weight: WidgetFontWeight) -> Font {
        switch family {
        case "System":
            return .system(size: size, weight: swiftUIWeight(weight), design: .default)
        case "System Rounded":
            return .system(size: size, weight: swiftUIWeight(weight), design: .rounded)
        case "System Serif":
            return .system(size: size, weight: swiftUIWeight(weight), design: .serif)
        case "System Mono":
            return .system(size: size, weight: swiftUIWeight(weight), design: .monospaced)
        default:
            // Support OpenType variable `wght` axis (100..900) as well as static font family weights!
            let wghtTag = 0x77676874 // 'wght' FourCC
            let cssWeight = cssWeightValue(weight)
            let varAttrs: [NSFontDescriptor.AttributeName: Any] = [
                .family: family,
                .traits: [NSFontDescriptor.TraitKey.weight: nsFontWeight(weight)],
                NSFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [
                    NSNumber(value: wghtTag): NSNumber(value: cssWeight)
                ]
            ]
            let varDesc = NSFontDescriptor(fontAttributes: varAttrs)
            if let nsFont = NSFont(descriptor: varDesc, size: size),
               nsFont.familyName?.caseInsensitiveCompare(family) == .orderedSame {
                return Font(nsFont)
            }

            let simpleDesc = NSFontDescriptor(fontAttributes: [
                .family: family,
                .traits: [NSFontDescriptor.TraitKey.weight: nsFontWeight(weight)]
            ])
            if let nsFont = NSFont(descriptor: simpleDesc, size: size) {
                return Font(nsFont)
            }
            return .custom(family, size: size)
        }
    }

    private static func cssWeightValue(_ w: WidgetFontWeight) -> Double {
        switch w {
        case .ultraLight: return 200
        case .light: return 300
        case .regular: return 400
        case .medium: return 500
        case .semibold: return 600
        case .bold: return 700
        case .heavy: return 800
        }
    }

    private static func swiftUIWeight(_ w: WidgetFontWeight) -> Font.Weight {
        switch w {
        case .ultraLight: return .ultraLight
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        }
    }

    private static func nsFontWeight(_ w: WidgetFontWeight) -> NSFont.Weight {
        switch w {
        case .ultraLight: return .ultraLight
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        }
    }
}
