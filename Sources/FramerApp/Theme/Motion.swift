import SwiftUI
import AppKit

// MARK: - Reduce Motion

/// Single decision point for "should this animate?" across the macOS app.
///
/// Nothing in the app may call `withAnimation(...)` / `.animation(...)` with a
/// literal animation for decorative motion; route it through `Motion` so the
/// system **Reduce Motion** setting (System Settings → Accessibility → Display)
/// is honoured. State still changes under Reduce Motion — it just snaps.
enum Motion {
    /// Pure decision: the animation to use, or `nil` when motion is reduced.
    static func resolve(_ animation: Animation?, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }

    /// Whether the system currently asks apps to reduce motion.
    static var isReduced: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Animation to use right now. Safe to call outside a `View` (event
    /// monitors, key handlers) where `@Environment(\.accessibilityReduceMotion)`
    /// is unavailable.
    static func animation(_ animation: Animation? = .default) -> Animation? {
        resolve(animation, reduceMotion: isReduced)
    }

    /// `withAnimation` that snaps instead of animating under Reduce Motion.
    @discardableResult
    static func withAnimation<Result>(
        _ animation: Animation? = .default,
        _ body: () throws -> Result
    ) rethrows -> Result {
        try SwiftUI.withAnimation(Motion.animation(animation), body)
    }
}

extension View {
    /// `.animation(_:value:)` that is disabled under Reduce Motion.
    func motion<V: Equatable>(_ animation: Animation?, value: V) -> some View {
        self.animation(Motion.animation(animation), value: value)
    }
}
