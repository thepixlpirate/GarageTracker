import CoreText
import SwiftUI
import UIKit

/// Daymark Sans, GarageTracker's own rounded font (Light, Regular, Bold),
/// used for all the app's text. Letters it doesn't have (like • or $) are
/// drawn by iOS in its own font automatically. If the files are missing the
/// app falls back to Apple's font, so it always looks right.
enum AppFonts {
    /// PostScript names of the Daymark faces that loaded, by weight.
    nonisolated(unsafe) private static var faces: [String: String] = [:]
    nonisolated(unsafe) private static var registered = false

    /// Load the bundled font files. Safe to call more than once.
    static func register() {
        guard !registered else { return }
        registered = true
        let urls = ["ttf", "otf"].flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: nil) ?? [] }
            + ["ttf", "otf"].flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: "Daymark") ?? [] }
        for url in urls where url.lastPathComponent.lowercased().hasPrefix("daymarksans") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            guard let provider = CGDataProvider(url: url as CFURL), let font = CGFont(provider),
                  let name = font.postScriptName as String? else { continue }
            let lower = name.lowercased()
            if lower.hasSuffix("-bold") { faces["bold"] = name }
            else if lower.hasSuffix("-light") { faces["light"] = name }
            else if lower.hasSuffix("-regular") { faces["regular"] = name }
        }
        styleUIKit()
    }

    static func name(for weight: Font.Weight) -> String? {
        register()
        switch weight {
        case .semibold, .bold, .heavy, .black: return faces["bold"] ?? faces["regular"]
        case .ultraLight, .thin, .light: return faces["light"] ?? faces["regular"]
        default: return faces["regular"]
        }
    }

    static var available: Bool { name(for: .regular) != nil }

    static func uiFont(_ size: CGFloat, bold: Bool) -> UIFont {
        if let name = name(for: bold ? .bold : .regular), let font = UIFont(name: name, size: size) { return font }
        return .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
    }

    /// Navigation titles, tab bar and other system pieces use Daymark too.
    private static func styleUIKit() {
        guard faces["regular"] != nil else { return }
        let bar = UINavigationBar.appearance()
        bar.titleTextAttributes = [.font: uiFont(17, bold: true)]
        bar.largeTitleTextAttributes = [.font: uiFont(34, bold: true)]
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: uiFont(17, bold: false)], for: .normal)
        UITabBarItem.appearance().setTitleTextAttributes([.font: uiFont(10, bold: false)], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: uiFont(13, bold: false)], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: uiFont(13, bold: true)], for: .selected)
    }
}

extension Font {
    /// Daymark at a size, grown with the iPhone's text size setting.
    static func daymark(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let scaled = TextScale.size(size)
        if let name = AppFonts.name(for: weight) { return .custom(name, fixedSize: scaled) }
        return .system(size: scaled, weight: weight)
    }

    /// Titles and big numbers (the name stays so every title changes in one place).
    static func sentient(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .daymark(size, .bold)
    }
}
