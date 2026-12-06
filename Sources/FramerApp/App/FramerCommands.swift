import SwiftUI

struct FramerCommands: Commands {
    let appState: AppState

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open Photos...") {
                NotificationCenter.default.post(name: .framerOpenPhotos, object: nil)
            }
            .keyboardShortcut("o", modifiers: .command)
        }

        CommandMenu("Export") {
            Button("Export Selected") {
                NotificationCenter.default.post(name: .framerExportSelected, object: nil)
            }
            .keyboardShortcut("e", modifiers: .command)

            Button("Export All") {
                NotificationCenter.default.post(name: .framerExportAll, object: nil)
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
        }

        CommandGroup(after: .pasteboard) {
            // ⌘A is deliberately NOT bound here. Edit already has the standard
            // Select All (⌘A, disabled unless a text field is editing); a
            // second ⌘A item made the menu ambiguous. FilmstripKeyboardMonitor
            // routes ⌘A to this action only when no text input is focused, so
            // the standard item keeps serving text fields.
            Button("Select All Photos") {
                NotificationCenter.default.post(name: .framerSelectAll, object: nil)
            }
            .disabled(appState.library.isEmpty)

            // Backspace (⌫) for "Remove from Framer" is handled by
            // FilmstripKeyboardMonitor, not as a menu key equivalent — a
            // plain-⌫ menu shortcut is global and would steal Backspace from
            // text fields. This item is the mouse / discoverability route.
            Button("Remove from Framer") {
                NotificationCenter.default.post(name: .framerDeleteSelected, object: nil)
            }
            .disabled(appState.selectedItems.isEmpty)

            Button("Remove All from Framer…") {
                NotificationCenter.default.post(name: .framerDeleteAll, object: nil)
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(appState.library.isEmpty)
        }

        // Zoom and Before/After used to exist only as canvas-focus key handlers,
        // so they were invisible in the menus and stopped working once focus
        // moved to the inspector. As menu commands the ⌘-shortcuts are global
        // and discoverable. (Space has no menu shortcut: a bare-key equivalent
        // is global and would steal the key from text fields; it is handled by
        // FilmstripKeyboardMonitor, which respects text input.)
        CommandGroup(after: .toolbar) {
            Button("Zoom In") {
                NotificationCenter.default.post(name: .framerZoomIn, object: nil)
            }
            .keyboardShortcut("+", modifiers: .command)
            .disabled(appState.selectedPhoto == nil)

            Button("Zoom Out") {
                NotificationCenter.default.post(name: .framerZoomOut, object: nil)
            }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(appState.selectedPhoto == nil)

            Button("Fit to Window") {
                NotificationCenter.default.post(name: .framerZoomToFit, object: nil)
            }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(appState.selectedPhoto == nil)

            Button("Actual Size") {
                NotificationCenter.default.post(name: .framerZoomActualSize, object: nil)
            }
            .keyboardShortcut("1", modifiers: .command)
            .disabled(appState.selectedPhoto == nil)

            Divider()

            Button("Toggle Before / After (Space)") {
                NotificationCenter.default.post(name: .framerToggleOriginal, object: nil)
            }
            .disabled(appState.selectedPhoto == nil)

            Divider()
        }

        CommandMenu("Navigate") {
            Button("Previous Photo") {
                NotificationCenter.default.post(name: .framerPreviousPhoto, object: nil)
            }
            .keyboardShortcut("[", modifiers: .command)

            Button("Next Photo") {
                NotificationCenter.default.post(name: .framerNextPhoto, object: nil)
            }
            .keyboardShortcut("]", modifiers: .command)
        }

        CommandMenu("Image") {
            Button("Rotate Right") {
                NotificationCenter.default.post(name: .framerRotateCW, object: nil)
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(appState.selectedItems.isEmpty)

            Button("Rotate Left") {
                NotificationCenter.default.post(name: .framerRotateCCW, object: nil)
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(appState.selectedItems.isEmpty)
        }

    }
}

extension Notification.Name {
    static let framerOpenPhotos = Notification.Name("framer.openPhotos")
    static let framerExportSelected = Notification.Name("framer.exportSelected")
    static let framerExportAll = Notification.Name("framer.exportAll")
    static let framerSelectAll = Notification.Name("framer.selectAll")
    static let framerDeleteSelected = Notification.Name("framer.deleteSelected")
    static let framerDeleteAll = Notification.Name("framer.deleteAll")
    static let framerRotateCW = Notification.Name("framer.rotateCW")
    static let framerRotateCCW = Notification.Name("framer.rotateCCW")
    static let framerPreviousPhoto = Notification.Name("framer.previousPhoto")
    static let framerNextPhoto = Notification.Name("framer.nextPhoto")
    static let framerToggleOriginal = Notification.Name("framer.toggleOriginal")
    static let framerZoomIn = Notification.Name("framer.zoomIn")
    static let framerZoomOut = Notification.Name("framer.zoomOut")
    static let framerZoomToFit = Notification.Name("framer.zoomToFit")
    static let framerZoomActualSize = Notification.Name("framer.zoomActualSize")
}
