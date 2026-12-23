import UIKit

/// The screen brightness the reader set, and the one it found.
///
/// **Why (Fable 23.12.):** the Aa sheet set `UIScreen.brightness` and nobody gave it back:
/// after the book the phone stayed dimmed (or glaring) until the next lock. The value before
/// the first change is kept and restored when the reader closes or the app goes away.
@MainActor
enum ScreenLight {
    private static var found: CGFloat?

    /// The scene's screen - `UIScreen.main` is deprecated.
    static var screen: UIScreen? {
        (UIApplication.shared.connectedScenes.first { $0.activationState == .foregroundActive }
            as? UIWindowScene)?
            .screen
    }

    static func set(_ value: Double) {
        guard let screen else { return }
        if found == nil { found = screen.brightness }
        screen.brightness = value
    }

    static func restore() {
        guard let value = found else { return }
        found = nil
        (screen ?? (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen)?.brightness = value
    }
}
