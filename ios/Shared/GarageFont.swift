import CoreText
import SwiftUI

/// Garage Rounded, GarageTracker's own font, in two weights: Normal for
/// titles, names, numbers and buttons, and Thin for supporting text. Shared
/// by the app, its widgets and the Apple Watch app. If the files are missing
/// it falls back to Apple's font, so text always shows.
enum GarageFont {
    nonisolated(unsafe) private static var normal: String?
    nonisolated(unsafe) private static var thin: String?
    nonisolated(unsafe) private static var registered = false

    /// Load the bundled font files. Safe to call more than once.
    static func register() {
        guard !registered else { return }
        registered = true
        let urls = [nil, "Fonts"].flatMap { Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: $0) ?? [] }
        for url in urls where url.lastPathComponent.lowercased().hasPrefix("garagerounded") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            guard let provider = CGDataProvider(url: url as CFURL), let font = CGFont(provider),
                  let name = font.postScriptName as String? else { continue }
            if name.lowercased().hasSuffix("-thin") { thin = name } else { normal = name }
        }
    }

    /// Medium and heavier get Normal; regular and lighter get Thin.
    static func isNormal(_ weight: Font.Weight) -> Bool {
        switch weight {
        case .medium, .semibold, .bold, .heavy, .black: return true
        default: return false
        }
    }

    static func name(for weight: Font.Weight) -> String? {
        register()
        return isNormal(weight) ? (normal ?? thin) : (thin ?? normal)
    }
}

extension Font {
    /// Garage Rounded at a size that still follows the text size setting.
    static func garage(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        if let name = GarageFont.name(for: weight) { return .custom(name, size: size, relativeTo: style) }
        return .system(size: size, weight: weight)
    }

    /// Garage Rounded at an exact size (the app scales sizes itself).
    static func garageFixed(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        if let name = GarageFont.name(for: weight) { return .custom(name, fixedSize: size) }
        return .system(size: size, weight: weight)
    }
}
