import XCTest
@testable import FramerCore

@MainActor
final class ConfigUndoActionNameTests: XCTestCase {
    private func config(_ layers: [CompositionLayer]?) -> ProcessingConfig {
        var c = ProcessingConfig()
        c.layers = layers
        return c
    }

    private let a = CompositionLayer.border(BorderLayerParams())
    private let b = CompositionLayer.padding(PaddingLayerParams())
    private let c = CompositionLayer.canvas(CanvasLayerParams())

    func test_add() {
        XCTAssertEqual(ConfigUndoCoalescer.actionName(from: config([a]), to: config([a, b])), "Add Layer")
        XCTAssertEqual(ConfigUndoCoalescer.actionName(from: config(nil), to: config([a])), "Add Layer")
    }

    func test_delete() {
        XCTAssertEqual(ConfigUndoCoalescer.actionName(from: config([a, b]), to: config([a])), "Delete Layer")
    }

    func test_reorder() {
        XCTAssertEqual(ConfigUndoCoalescer.actionName(from: config([a, b, c]), to: config([b, a, c])), "Reorder Layers")
    }

    func test_valueEditsAndWholesaleReplacementStayGenericEdit() {
        var edited = a
        edited.isEnabled = false
        XCTAssertEqual(ConfigUndoCoalescer.actionName(from: config([a]), to: config([edited])), "Edit")
        // Preset application swaps every layer id at once.
        XCTAssertEqual(ConfigUndoCoalescer.actionName(from: config([a, b]), to: config([c])), "Edit")
        XCTAssertEqual(ConfigUndoCoalescer.actionName(from: config([a]), to: config([a])), "Edit")
    }

    func test_undoManagerReceivesTheLayerActionName() async throws {
        let manager = UndoManager()
        manager.groupsByEvent = false
        let coalescer = ConfigUndoCoalescer()
        var live = config([a])
        let next = config([a, b])
        manager.beginUndoGrouping()
        coalescer.configChanged(
            from: live, to: next, undoManager: manager,
            current: { live }, restore: { live = $0 }
        )
        manager.endUndoGrouping()
        XCTAssertEqual(manager.undoActionName, "Add Layer")
    }
}
