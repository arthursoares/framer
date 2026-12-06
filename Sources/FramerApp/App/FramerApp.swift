import SwiftUI
import FramerCore

@main
struct FramerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    init() {
        registerBundledFonts()
    }

    var body: some Scene {
        // A single window, not a `WindowGroup`: the editor shares one
        // `AppState` (library, selection, config) and every menu command is a
        // NotificationCenter broadcast, so a second window would mirror the
        // first and ⌘O / ⌘E / ⌘⌫ would open one dialog per window.
        Window("Framer", id: "main") {
            ContentView()
                .environment(appState)
                .preferredColorScheme(.dark)
                .onAppear { AppDelegate.hasActiveExports = { [appState] in appState.hasActiveExports } }
        }
        .commands {
            FramerCommands(appState: appState)
        }

        Settings {
            PreferencesView()
        }
    }

    /// Registers all .ttf and .otf fonts found in the app bundle's Resources.
    private func registerBundledFonts() {
        let extensions = ["ttf", "otf"]
        for ext in extensions {
            guard let urls = Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: nil) else { continue }
            for url in urls {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
}
