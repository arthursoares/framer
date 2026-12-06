import XCTest
import AppKit
import FramerCore
@testable import Framer

@MainActor
final class FilmstripKeyboardPolicyTests: XCTestCase {
    private let active = FilmstripKeyboardPolicy.Context(
        isEditorWindowActive: true, isTextInputActive: false, hasPhotos: true, hasSelection: true
    )

    private func action(
        _ keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = [],
        isRepeat: Bool = false,
        context: FilmstripKeyboardPolicy.Context? = nil
    ) -> FilmstripKeyAction? {
        FilmstripKeyboardPolicy.action(
            keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat, context: context ?? active
        )
    }

    func test_bareKeysMapToActions() {
        XCTAssertEqual(action(51), .deleteSelected)
        XCTAssertEqual(action(117), .deleteSelected)
        XCTAssertEqual(action(123), .previousPhoto)
        XCTAssertEqual(action(124), .nextPhoto)
    }

    func test_unrelatedKeysPassThrough() {
        XCTAssertNil(action(49), "space is not a filmstrip key")
        XCTAssertNil(action(126), "up arrow")
        XCTAssertNil(action(0), "letter A")
    }

    func test_functionAndNumericPadFlagsOnArrowsDoNotBlock() {
        // AppKit tags plain arrow / forward-delete presses with these flags.
        XCTAssertEqual(action(123, modifiers: [.function, .numericPad]), .previousPhoto)
        XCTAssertEqual(action(124, modifiers: [.function, .numericPad]), .nextPhoto)
        XCTAssertEqual(action(117, modifiers: [.function]), .deleteSelected)
        XCTAssertEqual(action(123, modifiers: [.capsLock]), .previousPhoto)
    }

    func test_modifiedKeysPassThrough() {
        for modifier: NSEvent.ModifierFlags in [.command, .option, .control, .shift] {
            XCTAssertNil(action(51, modifiers: modifier), "\(modifier)")
            XCTAssertNil(action(123, modifiers: modifier), "\(modifier)")
            XCTAssertNil(action(124, modifiers: [modifier, .function, .numericPad]), "\(modifier)")
        }
        XCTAssertNil(action(51, modifiers: .command), "⌘⌫ stays the Delete All menu command")
    }

    func test_textInputKeepsItsKeys() {
        var context = active
        context.isTextInputActive = true
        for key: UInt16 in [51, 117, 123, 124] {
            XCTAssertNil(action(key, context: context))
        }
    }

    func test_inactiveWindowKeepsItsKeys() {
        var context = active
        context.isEditorWindowActive = false  // sheet, alert, panel, other window
        for key: UInt16 in [51, 117, 123, 124] {
            XCTAssertNil(action(key, context: context))
        }
    }

    func test_deleteNeedsSelectionAndIgnoresKeyRepeat() {
        var context = active
        context.hasSelection = false
        XCTAssertNil(action(51, context: context))
        XCTAssertEqual(action(123, context: context), .previousPhoto, "arrows do not need a selection")
        XCTAssertNil(action(51, isRepeat: true), "holding ⌫ must not drain the library")
        XCTAssertEqual(action(124, isRepeat: true), .nextPhoto, "holding → keeps stepping")
    }

    func test_emptyLibraryHandlesNothing() {
        var context = active
        context.hasPhotos = false
        context.hasSelection = false
        for key: UInt16 in [51, 117, 123, 124] {
            XCTAssertNil(action(key, context: context))
        }
    }

    func test_textInputDetection() {
        XCTAssertTrue(FilmstripKeyboardPolicy.isTextInput(NSTextField()))
        XCTAssertTrue(FilmstripKeyboardPolicy.isTextInput(NSTextView()))
        XCTAssertTrue(FilmstripKeyboardPolicy.isTextInput(NSComboBox()))
        XCTAssertFalse(FilmstripKeyboardPolicy.isTextInput(NSSlider()))
        XCTAssertFalse(FilmstripKeyboardPolicy.isTextInput(NSButton()))
        XCTAssertFalse(FilmstripKeyboardPolicy.isTextInput(NSView()))
        XCTAssertFalse(FilmstripKeyboardPolicy.isTextInput(nil))
    }

    func test_focusedControlThatUsesArrowsKeepsThem() {
        var context = active
        context.firstResponderConsumesArrows = true
        XCTAssertNil(action(123, modifiers: [.function, .numericPad], context: context))
        XCTAssertNil(action(124, modifiers: [.function, .numericPad], context: context))
        XCTAssertEqual(action(51, context: context), .deleteSelected, "⌫ is unaffected by arrow consumers")
        XCTAssertEqual(action(117, context: context), .deleteSelected)
    }

    func test_focusedTableKeepsDeleteKeys() {
        var context = active
        context.firstResponderConsumesDelete = true
        XCTAssertNil(action(51, context: context))
        XCTAssertNil(action(117, context: context))
        XCTAssertEqual(action(123, context: context), .previousPhoto, "delete consumers don't claim arrows by themselves")
        XCTAssertEqual(action(124, context: context), .nextPhoto)
    }

    func test_arrowConsumerClassifier() {
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesArrowKeys(NSSlider()))
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesArrowKeys(NSStepper()))
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesArrowKeys(NSTableView()))
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesArrowKeys(NSOutlineView()))
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesArrowKeys(NSSegmentedControl()))
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesArrowKeys(NSPopUpButton()))
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesArrowKeys(NSCollectionView()))
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesArrowKeys(NSButton()), "plain buttons ignore arrows")
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesArrowKeys(NSView()))
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesArrowKeys(NSScrollView()))
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesArrowKeys(nil))
    }

    func test_deleteConsumerClassifier() {
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesDeleteKeys(NSTableView()))
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesDeleteKeys(NSOutlineView()))
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesDeleteKeys(NSSlider()))
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesDeleteKeys(NSPopUpButton()))
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesDeleteKeys(NSCollectionView()))
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesDeleteKeys(nil))
    }

    // MARK: - Selection after delete (what repeated ⌫ relies on)

    private func makeState(count: Int) -> (AppState, [PhotoItem]) {
        let state = AppState()
        let photos = (0..<count).map { PhotoItem(url: URL(fileURLWithPath: "/tmp/photo-\($0).jpg")) }
        state.library = photos
        return (state, photos)
    }

    func test_removeSelectedSelectsNextThenPreviousSoRepeatedDeleteKeepsWorking() {
        let (state, photos) = makeState(count: 3)
        state.selectedItems = [photos[1].id]

        state.removeSelected()
        XCTAssertEqual(state.library.map(\.id), [photos[0].id, photos[2].id])
        XCTAssertEqual(state.selectedItems, [photos[2].id], "next photo slides into the slot")

        state.removeSelected()
        XCTAssertEqual(state.selectedItems, [photos[0].id], "no next photo → previous")

        state.removeSelected()
        XCTAssertTrue(state.library.isEmpty)
        XCTAssertTrue(state.selectedItems.isEmpty)
    }

    func test_removeSelectedMultiSelectionLeavesOneNeighbour() {
        let (state, photos) = makeState(count: 4)
        state.selectedItems = [photos[1].id, photos[2].id]

        state.removeSelected()
        XCTAssertEqual(state.library.map(\.id), [photos[0].id, photos[3].id])
        XCTAssertEqual(state.selectedItems, [photos[3].id])
    }
}
