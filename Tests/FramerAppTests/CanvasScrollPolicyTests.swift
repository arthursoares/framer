import XCTest
import AppKit
@testable import Framer

@MainActor
final class CanvasScrollPolicyTests: XCTestCase {
    private func action(
        _ modifiers: NSEvent.ModifierFlags = [],
        dx: CGFloat = 0,
        dy: CGFloat = 0,
        atFit: Bool
    ) -> CanvasScrollAction {
        CanvasScrollPolicy.action(modifiers: modifiers, deltaX: dx, deltaY: dy, isAtFit: atFit)
    }

    func test_plainScrollAtFitDoesNothing() {
        XCTAssertEqual(action(dx: 4, dy: 12, atFit: true), .ignore, "a trackpad scroll must not zoom (or swallow the event) at fit")
    }

    func test_plainScrollWhenZoomedPansInBothAxes() {
        XCTAssertEqual(action(dx: -6, dy: 9, atFit: false), .pan(delta: CGSize(width: -6, height: 9)))
        XCTAssertEqual(action(dx: 0, dy: -3, atFit: false), .pan(delta: CGSize(width: 0, height: -3)))
        XCTAssertEqual(action(dx: 5, dy: 0, atFit: false), .pan(delta: CGSize(width: 5, height: 0)))
    }

    func test_zeroDeltaIsIgnoredWhenZoomed() {
        XCTAssertEqual(action(atFit: false), .ignore)
    }

    func test_commandScrollZoomsInAndOutAtAnyZoomLevel() {
        for atFit in [true, false] {
            guard case .zoom(let zoomIn) = action(.command, dy: 10, atFit: atFit),
                  case .zoom(let zoomOut) = action(.command, dy: -10, atFit: atFit) else {
                return XCTFail("⌘-scroll must zoom (atFit: \(atFit))")
            }
            XCTAssertGreaterThan(zoomIn, 1)
            XCTAssertLessThan(zoomOut, 1)
        }
    }

    func test_commandScrollZoomIsProportionalAndBounded() {
        guard case .zoom(let small) = action(.command, dy: 2, atFit: false),
              case .zoom(let large) = action(.command, dy: 20, atFit: false),
              case .zoom(let huge) = action(.command, dy: 5_000, atFit: false) else {
            return XCTFail("expected zoom actions")
        }
        XCTAssertLessThan(small, large)
        XCTAssertEqual(huge, exp(30 * 0.01), accuracy: 1e-9, "a flick must not jump the zoom")
    }

    func test_commandScrollNoiseIsIgnored() {
        XCTAssertEqual(action(.command, dy: 0.2, atFit: false), .ignore)
        XCTAssertEqual(action(.command, dx: 9, dy: 0, atFit: false), .ignore, "horizontal ⌘-scroll is not zoom")
    }

    func test_otherModifiersStillPanWhenZoomed() {
        XCTAssertEqual(action(.shift, dx: 3, dy: 3, atFit: false), .pan(delta: CGSize(width: 3, height: 3)))
        XCTAssertEqual(action(.shift, dx: 3, dy: 3, atFit: true), .ignore)
    }
}

@MainActor
final class ZoomStatePanTests: XCTestCase {
    private let viewSize = CGSize(width: 800, height: 600)
    private let imageSize = CGSize(width: 700, height: 500)

    func test_panDoesNothingAtFit() {
        let zoom = ZoomState()
        zoom.pan(by: CGSize(width: 40, height: 40), imageSize: imageSize, viewSize: viewSize)
        XCTAssertEqual(zoom.offset, .zero)
    }

    func test_panMovesZoomedImageAndAccumulates() {
        let zoom = ZoomState()
        zoom.scale = 3
        zoom.pan(by: CGSize(width: 30, height: -20), imageSize: imageSize, viewSize: viewSize)
        zoom.pan(by: CGSize(width: 10, height: -5), imageSize: imageSize, viewSize: viewSize)
        XCTAssertEqual(zoom.offset, CGSize(width: 40, height: -25))
    }

    func test_panClampsSoTheImageCannotLeaveTheViewport() {
        let zoom = ZoomState()
        zoom.scale = 2   // scaled 1400×1000 in 800×600 → max offset 300 / 200
        zoom.pan(by: CGSize(width: 10_000, height: -10_000), imageSize: imageSize, viewSize: viewSize)
        XCTAssertEqual(zoom.offset, CGSize(width: 300, height: -200))
    }
}
