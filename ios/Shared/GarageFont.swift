import CoreText
import SwiftUI

/// Daymark Sans, GarageTracker's own font, in Light, Regular and Bold.
/// Shared by the app, its widgets and the Apple Watch app. Letters it doesn't
/// have (like • or $) are drawn by iOS in its own font automatically. If the
/// files are missing it falls back to Apple's font, so text always shows.
enum GarageFont {
    nonisolated(unsafe) private static var faces: [String: String] = [:]
    nonisolated(unsafe) private static var registered = false

    /// Load the bundled font files. Safe to call more than once.
    static func register() {
        guard !registered else { return }
        registered = true
        let urls = [nil, "Fonts"].flatMap { Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: $0) ?? [] }
        for url in urls where url.lastPathComponent.lowercased().hasPrefix("daymarksans") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            guard let provider = CGDataProvider(url: url as CFURL), let font = CGFont(provider),
                  let name = font.postScriptName as String? else { continue }
            let lower = name.lowercased()
            if lower.hasSuffix("-bold") { faces["bold"] = name }
            else if lower.hasSuffix("-light") { faces["light"] = name }
            else if lower.hasSuffix("-regular") { faces["regular"] = name }
        }
    }

    static func name(for weight: Font.Weight) -> String? {
        register()
        switch weight {
        case .semibold, .bold, .heavy, .black: return faces["bold"] ?? faces["regular"]
        case .ultraLight, .thin, .light: return faces["light"] ?? faces["regular"]
        default: return faces["regular"]
        }
    }
}

extension Font {
    /// Daymark Sans at a size that still follows the text size setting.
    static func garage(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        if let name = GarageFont.name(for: weight) { return .custom(name, size: size, relativeTo: style) }
        return .system(size: size, weight: weight)
    }

    /// Daymark Sans at an exact size (the app scales sizes itself).
    static func garageFixed(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        if let name = GarageFont.name(for: weight) { return .custom(name, fixedSize: size) }
        return .system(size: size, weight: weight)
    }
}
