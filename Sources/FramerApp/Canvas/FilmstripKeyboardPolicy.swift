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
        /// The first responder natively uses ←/→ (slider, stepper, table,
        /// segmented control, pop-up button, collection view), so the arrows
        /// belong to it. See `consumesArrowKeys(_:)`.
        var firstResponderConsumesArrows: Bool = false
        /// The first responder natively uses ⌫/⌦ (table / outline view row
        /// removal). See `consumesDeleteKeys(_:)`.
        var firstResponderConsumesDelete: Bool = false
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
            guard !isRepeat, context.hasSelection, !context.firstResponderConsumesDelete else { return nil }
            return .deleteSelected
        case leftArrowKeyCode:
            guard context.hasPhotos, !context.firstResponderConsumesArrows else { return nil }
            return .previousPhoto
        case rightArrowKeyCode:
            guard context.hasPhotos, !context.firstResponderConsumesArrows else { return nil }
            return .nextPhoto
        default:
            return nil
        }
    }

    /// True when `responder` is somewhere the user types text, where ⌫ and
    /// arrows belong to the caret rather than to the filmstrip.
    static func isTextInput(_ responder: NSResponder?) -> Bool {
        responder is NSText || responder is NSTextField || responder is NSComboBox
    }

    /// True when `responder` is an AppKit control that natively uses ←/→
    /// once it has keyboard focus, so the arrows must reach it instead of
    /// stepping the filmstrip.
    ///
    /// Normal mouse-driven use (no Full Keyboard Access) never makes these
    /// controls first responder, so the filmstrip shortcuts still work after
    /// clicking a slider or picker; this only matters when the user has
    /// deliberately tabbed into one.
    static func consumesArrowKeys(_ responder: NSResponder?) -> Bool {
        responder is NSSlider
            || responder is NSStepper
            || responder is NSTableView  // includes NSOutlineView
            || responder is NSSegmentedControl
            || responder is NSPopUpButton
            || responder is NSCollectionView
    }

    /// True when `responder` natively uses ⌫/⌦ to remove its own rows.
    static func consumesDeleteKeys(_ responder: NSResponder?) -> Bool {
        responder is NSTableView  // includes NSOutlineView
    }
}
