import AppKit

/// What a scroll-wheel / trackpad scroll over the canvas should do.
enum CanvasScrollAction: Equatable {
    /// Multiply the zoom by `factor`, anchored at the pointer.
    case zoom(factor: CGFloat)
    /// Move the image by `delta` points (already in "content follows the
    /// fingers" direction, as `NSEvent.scrollingDelta*` reports it).
    case pan(delta: CGSize)
    /// Not ours: let the event continue.
    case ignore
}

/// Pure decision logic for canvas scrolling.
///
/// A two-finger trackpad scroll is a pan gesture, so it pans the image when
/// the image is zoomed past fit and does nothing at fit. Zoom is reserved for
/// pinch (handled by `MagnifyGesture`) and ⌘-scroll.
enum CanvasScrollPolicy {
    /// Scroll deltas below this are inertia noise.
    private static let deadZone: CGFloat = 0.5
    /// Per-event zoom sensitivity for ⌘-scroll: factor = e^(delta × k).
    private static let zoomSensitivity: CGFloat = 0.01
    private static let maxDelta: CGFloat = 30

    static func action(
        modifiers: NSEvent.ModifierFlags,
        deltaX: CGFloat,
        deltaY: CGFloat,
        isAtFit: Bool
    ) -> CanvasScrollAction {
        let flags = modifiers.intersection(.deviceIndependentFlagsMask)

        if flags.contains(.command) {
            guard abs(deltaY) > deadZone else { return .ignore }
            let clamped = min(max(deltaY, -maxDelta), maxDelta)
            return .zoom(factor: exp(clamped * zoomSensitivity))
        }

        guard !isAtFit else { return .ignore }
        guard abs(deltaX) > 0 || abs(deltaY) > 0 else { return .ignore }
        return .pan(delta: CGSize(width: deltaX, height: deltaY))
    }
}
