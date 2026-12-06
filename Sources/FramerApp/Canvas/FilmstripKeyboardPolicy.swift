import AppKit

/// What a bare key press should do to the filmstrip selection.
enum FilmstripKeyAction: Equatable {
    case deleteSelected
    case previousPhoto
    case nextPhoto
}

/// Pure decision logic for the editor's filmstrip keyboard shortcuts
/// (⌫ / ⌦ remove the selected photos, ←/→ step the selection).
///
/// Kept free of windows and views so it can be unit-tested. The AppKit side
/// (`FilmstripKeyboardMonitor`) gathers the facts into a `Context` and obeys
/// the answer.
enum FilmstripKeyboardPolicy {
    /// Facts about the app at the moment a key goes down.
    struct Context: Equatable {
        /// The event was delivered to the editor window, that window is key,
        /// and no sheet / alert is attached to it.
        var isEditorWindowActive: Bool
        /// The first responder is a text field or its field editor.
        var isTextInputActive: Bool
        var hasPhotos: Bool
        var hasSelection: Bool
    }

    static let deleteKeyCode: UInt16 = 51
    static let forwardDeleteKeyCode: UInt16 = 117
    static let leftArrowKeyCode: UInt16 = 123
    static let rightArrowKeyCode: UInt16 = 124

    /// Flags that arrive on plain arrow / forward-delete presses and carry no
    /// user intent, so they must not disqualify the key.
    private static let ignoredModifiers: NSEvent.ModifierFlags = [.function, .numericPad, .capsLock]

    /// Returns the action to perform, or `nil` when the event must pass
    /// through untouched (so text fields, sheets, menus, ⌘⌫, etc. keep working).
    static func action(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags,
        isRepeat: Bool,
        context: Context
    ) -> FilmstripKeyAction? {
        guard context.isEditorWindowActive, !context.isTextInputActive else { return nil }
        let intent = modifiers.intersection(.deviceIndependentFlagsMask).subtracting(ignoredModifiers)
        guard intent.isEmpty else { return nil }

        switch keyCode {
        case deleteKeyCode, forwardDeleteKeyCode:
            // A held key must not chew through the whole library.
            guard !isRepeat, context.hasSelection else { return nil }
            return .deleteSelected
        case leftArrowKeyCode:
            return context.hasPhotos ? .previousPhoto : nil
        case rightArrowKeyCode:
            return context.hasPhotos ? .nextPhoto : nil
        default:
            return nil
        }
    }

    /// True when `responder` is somewhere the user types text, where ⌫ and
    /// arrows belong to the caret rather than to the filmstrip.
    static func isTextInput(_ responder: NSResponder?) -> Bool {
        responder is NSText || responder is NSTextField || responder is NSComboBox
    }
}
