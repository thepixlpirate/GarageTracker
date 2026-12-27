import UIKit

/// Tapping anywhere that isn't a text box closes the keyboard, on every
/// screen, so you can see and move around before typing again. Taps still do
/// what they normally do (buttons, links); this only adds closing the keyboard.
final class KeyboardDismisser: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardDismisser()

    @MainActor static func install() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windows = (scene as? UIWindowScene)?.windows else { continue }
            for window in windows where !(window.gestureRecognizers ?? []).contains(where: { $0.name == "closeKeyboard" }) {
                let tap = UITapGestureRecognizer(target: shared, action: #selector(close(_:)))
                tap.name = "closeKeyboard"
                tap.cancelsTouchesInView = false
                tap.requiresExclusiveTouchType = false
                tap.delegate = shared
                window.addGestureRecognizer(tap)
            }
        }
    }

    @objc private func close(_ tap: UITapGestureRecognizer) {
        tap.view?.endEditing(true)
    }

    // Not when tapping a text box itself (that moves the cursor instead).
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let current = view {
            if current is UITextField || current is UITextView || current is UISearchBar { return false }
            view = current.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
