import SwiftUI
import AppKit

/// Window-scoped key handling for the editor: ⌫ / ⌦ remove the selected
/// photos from the library, ←/→ step the selection, ⌘A selects every photo,
/// Space toggles Before/After.
///
/// Why an `NSEvent` monitor and not `onKeyPress` / menu key equivalents: both
/// SwiftUI routes depend on which view currently holds focus, and clicking a
/// thumbnail (plain buttons are not focusable on macOS without Full Keyboard
/// Access) or any inspector control silently moves focus away from the canvas.
/// Plain-⌫ / plain-arrow menu key equivalents are global and steal keys from
/// text fields. The monitor sees every key-down for its window first and the
/// pure `FilmstripKeyboardPolicy` decides whether to claim it.
///
/// ⌘A lives here (not as a menu key equivalent) because Edit already has the
/// standard Select All, which is only enabled while a text field is editing;
/// a second ⌘A menu item left two items advertising the same shortcut. Here a
/// text field in focus makes the policy decline, so the event falls through to
/// the standard Select All and selects the field's text; otherwise ⌘A selects
/// every photo.
struct FilmstripKeyboardMonitorView: NSViewRepresentable {
    let appState: AppState

    func makeNSView(context: Context) -> FilmstripKeyboardAnchorView {
        FilmstripKeyboardAnchorView(appState: appState)
    }

    func updateNSView(_ nsView: FilmstripKeyboardAnchorView, context: Context) {
        nsView.appState = appState
    }

    static func dismantleNSView(_ nsView: FilmstripKeyboardAnchorView, coordinator: ()) {
        nsView.removeMonitor()
    }
}

/// Zero-size view whose only job is to know which window it lives in and to
/// own exactly one key monitor for that window.
final class FilmstripKeyboardAnchorView: NSView {
    var appState: AppState
    private var monitor: Any?

    init(appState: AppState) {
        self.appState = appState
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            removeMonitor()
        } else {
            installMonitor()
        }
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    func installMonitor() {
        // viewDidMoveToWindow can fire repeatedly; never double-install.
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return MainActor.assumeIsolated { self.handle(event) }
        }
    }

    func removeMonitor() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }

    /// Returns `nil` to consume the event, or the event to let it continue.
    @MainActor
    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let window, event.window === window else { return event }
        let context = FilmstripKeyboardPolicy.Context(
            isEditorWindowActive: window.isKeyWindow && window.attachedSheet == nil,
            isTextInputActive: FilmstripKeyboardPolicy.isTextInput(window.firstResponder),
            hasPhotos: !appState.library.isEmpty,
            hasSelection: !appState.selectedItems.isEmpty,
            firstResponderConsumesArrows: FilmstripKeyboardPolicy.consumesArrowKeys(window.firstResponder),
            firstResponderConsumesDelete: FilmstripKeyboardPolicy.consumesDeleteKeys(window.firstResponder),
            firstResponderConsumesSelectAll: FilmstripKeyboardPolicy.consumesSelectAll(window.firstResponder),
            firstResponderConsumesSpace: FilmstripKeyboardPolicy.consumesSpace(window.firstResponder)
        )
        guard let action = FilmstripKeyboardPolicy.action(
            keyCode: event.keyCode,
            modifiers: event.modifierFlags,
            isRepeat: event.isARepeat,
            charactersIgnoringModifiers: event.charactersIgnoringModifiers,
            context: context
        ) else { return event }

        switch action {
        case .deleteSelected:
            Motion.withAnimation { appState.removeSelected() }
        case .previousPhoto:
            appState.selectAdjacentPhoto(forward: false)
        case .nextPhoto:
            appState.selectAdjacentPhoto(forward: true)
        case .selectAllPhotos:
            appState.selectAllPhotos()
        case .toggleOriginal:
            // The Before/After state lives in the editor view; every command
            // reaches it through the same notification the View menu posts.
            NotificationCenter.default.post(name: .framerToggleOriginal, object: nil)
        }
        return nil
    }
}
