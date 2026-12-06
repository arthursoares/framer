import XCTest
@testable import FramerCore

@MainActor
final class ConfigUndoCoalescerTests: XCTestCase {

    // MARK: - Helpers

    private func config(padding: Int) -> ProcessingConfig {
        var config = ProcessingConfig.default
        config.padding = padding
        return config
    }

    /// A minimal model of the app: live config + the undo manager + the hook.
    @MainActor
    private final class Harness {
        let undoManager = UndoManager()
        let coalescer = ConfigUndoCoalescer()
        var live: ProcessingConfig

        init(_ start: ProcessingConfig) { live = start }

        /// Applies an edit and feeds the hook like `onChange(of: currentConfig)`.
        func edit(to new: ProcessingConfig, actionName: String? = nil) {
            let old = live
            live = new
            coalescer.configChanged(
                from: old,
                to: new,
                undoManager: undoManager,
                actionName: actionName,
                current: { [unowned self] in self.live },
                restore: { [unowned self] in self.live = $0 }
            )
            endEvent()
        }

        /// Closes the run-loop undo group the way the app's event loop does
        /// between user events (an open group would merge separate edits).
        func endEvent() {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
    }

    private func waitForBurstToEnd() async {
        try? await Task.sleep(for: .milliseconds(450))
    }

    // MARK: - Naming

    func test_unnamedEditUsesTheDerivedName() {
        // No override: the name comes from `ConfigUndoCoalescer.actionName(from:to:)`.
        let plain = Harness(config(padding: 100))
        plain.edit(to: config(padding: 120))
        XCTAssertEqual(plain.undoManager.undoActionName, "Edit")

        var withLayer = config(padding: 100)
        withLayer.layers = [.border(BorderLayerParams())]
        let layered = Harness(config(padding: 100))
        layered.edit(to: withLayer)
        XCTAssertEqual(layered.undoManager.undoActionName, "Add Layer")
    }

    func test_explicitNameOverridesTheDerivedName() {
        // Same layer-adding change as above, but the caller names it.
        var withLayer = config(padding: 100)
        withLayer.layers = [.border(BorderLayerParams())]
        let harness = Harness(config(padding: 100))
        harness.edit(to: withLayer, actionName: "Apply Preset")
        XCTAssertEqual(harness.undoManager.undoActionName, "Apply Preset")
    }

    func test_explicitActionNameNamesTheStep() {
        let harness = Harness(config(padding: 100))
        harness.edit(to: config(padding: 120), actionName: "Apply Preset")
        XCTAssertEqual(harness.undoManager.undoActionName, "Apply Preset")
    }

    func test_redoKeepsTheOriginalName() {
        let harness = Harness(config(padding: 100))
        harness.edit(to: config(padding: 120), actionName: "Apply Preset")

        harness.undoManager.undo()
        XCTAssertEqual(harness.undoManager.redoActionName, "Apply Preset")

        harness.undoManager.redo()
        XCTAssertEqual(harness.undoManager.undoActionName, "Apply Preset")
    }

    func test_onlyTheFirstEditOfABurstNamesTheStep() {
        let harness = Harness(config(padding: 100))
        harness.edit(to: config(padding: 110), actionName: "Apply Preset")
        harness.edit(to: config(padding: 120), actionName: "Something Else")
        XCTAssertEqual(harness.undoManager.undoActionName, "Apply Preset")
    }

    // MARK: - Undo / redo

    func test_undoRestoresConfigAndRedoReappliesIt() {
        let before = config(padding: 100)
        let after = config(padding: 150)
        let harness = Harness(before)
        harness.edit(to: after)

        harness.undoManager.undo()
        XCTAssertEqual(harness.live, before)

        harness.undoManager.redo()
        XCTAssertEqual(harness.live, after)
    }

    func test_burstOfEditsCollapsesIntoOneUndoStep() {
        let start = config(padding: 100)
        let harness = Harness(start)
        for padding in [110, 120, 130, 140] {
            harness.edit(to: config(padding: padding))
        }
        harness.undoManager.undo()
        XCTAssertEqual(harness.live, start, "one ⌘Z must undo the whole drag")
        XCTAssertFalse(harness.undoManager.canUndo)
    }

    func test_separateBurstsAreSeparateUndoSteps() async {
        let start = config(padding: 100)
        let harness = Harness(start)
        harness.edit(to: config(padding: 120))
        await waitForBurstToEnd()
        harness.edit(to: config(padding: 140))

        harness.undoManager.undo()
        XCTAssertEqual(harness.live, config(padding: 120))
        harness.undoManager.undo()
        XCTAssertEqual(harness.live, start)
    }

    func test_restoreIsNotRecordedAsANewEdit() {
        let start = config(padding: 100)
        let harness = Harness(start)
        harness.edit(to: config(padding: 120))
        harness.undoManager.undo()

        // The app's onChange fires for the restore; the coalescer must swallow it.
        harness.edit(to: start)
        XCTAssertFalse(harness.undoManager.canUndo, "the restore echo must not register a fresh undo step")
        XCTAssertTrue(harness.undoManager.canRedo, "…and must not wipe the redo stack")
    }

    func test_unchangedConfigRegistersNothing() {
        let harness = Harness(config(padding: 100))
        harness.edit(to: config(padding: 100))
        XCTAssertFalse(harness.undoManager.canUndo)
    }

    func test_noUndoManagerIsANoOp() {
        let coalescer = ConfigUndoCoalescer()
        var restored = false
        coalescer.configChanged(
            from: config(padding: 100), to: config(padding: 120), undoManager: nil,
            actionName: "Apply Preset", current: { .default }, restore: { _ in restored = true }
        )
        XCTAssertFalse(restored)
    }
}
