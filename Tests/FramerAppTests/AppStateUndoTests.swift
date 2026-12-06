import XCTest
import FramerCore
@testable import Framer

@MainActor
final class AppStateUndoTests: XCTestCase {
    private var undoManager: UndoManager!

    override func setUp() {
        super.setUp()
        undoManager = UndoManager()
        // No event loop closes run-loop undo groups in a unit test; group
        // each user action explicitly instead (see `act`).
        undoManager.groupsByEvent = false
    }

    private func makeState(count: Int) -> (AppState, [PhotoItem]) {
        let store = PresetStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString))
        let state = AppState(presetStore: store, initializeDefaults: false)
        state.undoManager = undoManager
        let photos = (0..<count).map { PhotoItem(url: URL(fileURLWithPath: "/tmp/photo-\($0).jpg")) }
        state.library = photos
        state.selectedItems = [photos[0].id]
        return (state, photos)
    }

    /// One user action = one undo group, as the app's event loop provides.
    private func act(_ body: () -> Void) {
        undoManager.beginUndoGrouping()
        body()
        undoManager.endUndoGrouping()
    }

    // MARK: - Photo removal

    func test_removeSelected_isUndoableAndNamed() {
        let (state, photos) = makeState(count: 3)
        state.selectedItems = [photos[1].id]
        act { state.removeSelected() }

        XCTAssertEqual(state.library.map(\.id), [photos[0].id, photos[2].id])
        XCTAssertEqual(undoManager.undoActionName, "Remove from Framer")

        undoManager.undo()
        XCTAssertEqual(state.library.map(\.id), photos.map(\.id), "the photo returns to its original slot")
        XCTAssertEqual(state.selectedItems, [photos[1].id], "…and is selected again")
        XCTAssertTrue(undoManager.canRedo)

        undoManager.redo()
        XCTAssertEqual(state.library.map(\.id), [photos[0].id, photos[2].id])
    }

    func test_removeMultiple_undoRestoresEveryPhotoAndSelection() {
        let (state, photos) = makeState(count: 4)
        state.selectedItems = [photos[1].id, photos[2].id]
        act { state.removeSelected() }
        XCTAssertEqual(state.library.count, 2)

        undoManager.undo()
        XCTAssertEqual(state.library.map(\.id), photos.map(\.id))
        XCTAssertEqual(state.selectedItems, [photos[1].id, photos[2].id])
    }

    func test_removeAll_isUndoable() {
        let (state, photos) = makeState(count: 3)
        act { state.removeAllPhotos() }
        XCTAssertTrue(state.library.isEmpty)
        XCTAssertEqual(undoManager.undoActionName, "Remove All from Framer")

        undoManager.undo()
        XCTAssertEqual(state.library.map(\.id), photos.map(\.id))
        XCTAssertEqual(state.selectedItems, [photos[0].id])
    }

    func test_removingNothingRegistersNoUndo() {
        let (state, _) = makeState(count: 2)
        // Nothing registers, so nothing may open a group either (an empty
        // group would itself make `canUndo` true).
        state.removeItems([UUID()])
        state.removeItems([])
        state.library = []
        state.removeAllPhotos()
        XCTAssertFalse(undoManager.canUndo)
    }

    // MARK: - Rotation

    func test_rotate_isUndoableAndNamed() {
        let (state, photos) = makeState(count: 2)
        act { state.rotateItem(photos[0].id, clockwise: true) }
        XCTAssertEqual(state.library[0].rotation, 90)
        XCTAssertEqual(undoManager.undoActionName, "Rotate Right")

        undoManager.undo()
        XCTAssertEqual(state.library[0].rotation, 0)
        XCTAssertEqual(undoManager.redoActionName, "Rotate Right")

        undoManager.redo()
        XCTAssertEqual(state.library[0].rotation, 90)
    }

    func test_rotateLeftName() {
        let (state, photos) = makeState(count: 1)
        act { state.rotateItem(photos[0].id, clockwise: false) }
        XCTAssertEqual(state.library[0].rotation, 270)
        XCTAssertEqual(undoManager.undoActionName, "Rotate Left")
    }

    func test_rotatingSeveralPhotosInOneActionUndoesTogether() {
        let (state, photos) = makeState(count: 3)
        act { for photo in photos { state.rotateItem(photo.id, clockwise: true) } }

        undoManager.undo()
        XCTAssertEqual(state.library.map(\.rotation), [0, 0, 0])
    }

    // MARK: - Preset application

    private func config(padding: Int) -> ProcessingConfig {
        var config = ProcessingConfig.default
        config.padding = padding
        return config
    }

    /// Mirrors ContentView's `onChange(of: currentConfig)` hook.
    private func runHook(_ state: AppState, coalescer: ConfigUndoCoalescer, old: ProcessingConfig) {
        act {
            coalescer.configChanged(
                from: old,
                to: state.currentConfig,
                undoManager: undoManager,
                actionName: state.takePendingConfigUndoName(),
                current: { state.currentConfig },
                restore: { state.restoreConfigFromUndo($0) }
            )
        }
    }

    func test_applyPreset_isNamedAndUndoRestoresPreviousPresetAndName() {
        let (state, _) = makeState(count: 1)
        let coalescer = ConfigUndoCoalescer()
        let before = config(padding: 111)
        state.currentConfig = before
        state.activePresetName = "Before"
        state.appliedPresetConfig = before
        let after = config(padding: 222)

        state.applyPreset(Preset(name: "After", config: after))
        runHook(state, coalescer: coalescer, old: before)

        XCTAssertEqual(state.activePresetName, "After")
        XCTAssertEqual(undoManager.undoActionName, "Apply Preset")

        undoManager.undo()
        XCTAssertEqual(state.currentConfig, before)
        XCTAssertEqual(state.activePresetName, "Before", "undo must not leave old settings under the new preset's name")
        XCTAssertEqual(state.appliedPresetConfig, before)
        XCTAssertFalse(state.isPresetModified)

        undoManager.redo()
        XCTAssertEqual(state.currentConfig, after)
        XCTAssertEqual(state.activePresetName, "After")
        XCTAssertEqual(state.appliedPresetConfig, after)
    }

    func test_undoingPresetApplied_whenNoPresetWasActive_clearsTheName() {
        let (state, _) = makeState(count: 1)
        let coalescer = ConfigUndoCoalescer()
        let before = state.currentConfig
        XCTAssertNil(state.activePresetName)

        state.applyPreset(Preset(name: "Film", config: config(padding: 300)))
        runHook(state, coalescer: coalescer, old: before)
        XCTAssertEqual(state.activePresetName, "Film")

        undoManager.undo()
        XCTAssertEqual(state.currentConfig, before)
        XCTAssertNil(state.activePresetName)
        XCTAssertNil(state.appliedPresetConfig)
    }

    func test_undoingAnEditMadeAfterAPreset_keepsThePresetActive() async {
        let (state, _) = makeState(count: 1)
        let coalescer = ConfigUndoCoalescer()
        let start = state.currentConfig
        let presetConfig = config(padding: 300)

        state.applyPreset(Preset(name: "Film", config: presetConfig))
        runHook(state, coalescer: coalescer, old: start)

        // A manual tweak ("Modified"), as its own undo step: it must start a
        // new burst, so let the preset's 300 ms burst end first.
        try? await Task.sleep(for: .milliseconds(450))
        let tweaked = config(padding: 320)
        state.currentConfig = tweaked
        runHook(state, coalescer: coalescer, old: presetConfig)
        XCTAssertTrue(state.isPresetModified)

        undoManager.undo()
        XCTAssertEqual(state.currentConfig, presetConfig)
        XCTAssertEqual(state.activePresetName, "Film")
        XCTAssertFalse(state.isPresetModified)
    }

    func test_applyingAnIdenticalPresetLeavesNoPendingName() {
        let (state, _) = makeState(count: 1)
        state.applyPreset(Preset(name: "Same", config: state.currentConfig))
        XCTAssertEqual(state.activePresetName, "Same")
        XCTAssertNil(state.takePendingConfigUndoName(), "no config change → no step to name, nothing must leak into the next edit")
    }

    func test_pendingNameIsConsumedOnce() {
        let (state, _) = makeState(count: 1)
        state.applyPreset(Preset(name: "A", config: config(padding: 400)))
        XCTAssertEqual(state.takePendingConfigUndoName(), "Apply Preset")
        XCTAssertNil(state.takePendingConfigUndoName())
    }
}
