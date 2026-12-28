import SwiftUI
import UIKit

/// The app's side of Daymark Sans (see Shared/GarageFont.swift): sizes that
/// follow the iPhone's text size setting, and the system pieces (navigation
/// titles, segmented pickers) that need UIKit fonts.
enum AppFonts {
    nonisolated(unsafe) private static var styled = false

    static func register() {
        GarageFont.register()
        guard !styled else { return }
        styled = true
        let bar = UINavigationBar.appearance()
        bar.titleTextAttributes = [.font: uiFont(17, .semibold)]
        bar.largeTitleTextAttributes = [.font: uiFont(34, .bold)]
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: uiFont(17, .regular)], for: .normal)
        UITabBarItem.appearance().setTitleTextAttributes([.font: uiFont(10, .medium)], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: uiFont(13, .regular)], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: uiFont(13, .semibold)], for: .selected)
    }

    static func uiFont(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let swiftUIWeight: Font.Weight = weight.rawValue >= UIFont.Weight.semibold.rawValue ? .bold
            : weight.rawValue <= UIFont.Weight.light.rawValue ? .light : .regular
        if let name = GarageFont.name(for: swiftUIWeight), let font = UIFont(name: name, size: size) { return font }
        return .systemFont(ofSize: size, weight: weight)
    }
}

extension Font {
    /// Daymark Sans, grown with the iPhone's text size setting.
    static func daymark(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .garageFixed(TextScale.size(size), weight)
    }

    /// Titles and big numbers (the name stays so every title changes in one place).
    static func sentient(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .garageFixed(TextScale.size(size), .bold)
    }
}
