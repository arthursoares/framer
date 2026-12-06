import AppKit

/// When the single editor window closes, should the app quit?
///
/// Framer is a one-window editor, so closing that window (⌘W / the red
/// button) should end the app like any other single-window Mac editor rather
/// than leave a windowless process in the Dock. The one exception is a
/// running export: quitting would silently kill it, so the app stays alive
/// (windowless, reopened by clicking the Dock icon) until the user quits.
enum AppLifecyclePolicy {
    static func shouldTerminateAfterLastWindowClosed(hasActiveExports: Bool) -> Bool {
        !hasActiveExports
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the app once `AppState` exists; the delegate is created before it.
    @MainActor static var hasActiveExports: () -> Bool = { false }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        MainActor.assumeIsolated {
            AppLifecyclePolicy.shouldTerminateAfterLastWindowClosed(hasActiveExports: Self.hasActiveExports())
        }
    }
}
