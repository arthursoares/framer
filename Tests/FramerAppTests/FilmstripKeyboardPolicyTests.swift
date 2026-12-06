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
        characters: String? = nil,
        context: FilmstripKeyboardPolicy.Context? = nil
    ) -> FilmstripKeyAction? {
        FilmstripKeyboardPolicy.action(
            keyCode: keyCode, modifiers: modifiers, isRepeat: isRepeat,
            charactersIgnoringModifiers: characters, context: context ?? active
        )
    }

    func test_bareKeysMapToActions() {
        XCTAssertEqual(action(51), .deleteSelected)
        XCTAssertEqual(action(117), .deleteSelected)
        XCTAssertEqual(action(123), .previousPhoto)
        XCTAssertEqual(action(124), .nextPhoto)
    }

    func test_unrelatedKeysPassThrough() {
        XCTAssertNil(action(126), "up arrow")
        XCTAssertNil(action(0), "bare letter A")
        XCTAssertNil(action(0, characters: "a"), "bare letter A")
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

    // MARK: - Space (Before/After)

    func test_spaceTogglesOriginal() {
        XCTAssertEqual(action(49), .toggleOriginal)
    }

    func test_spaceNeedsASelectedPhotoAndIgnoresKeyRepeat() {
        var context = active
        context.hasSelection = false
        XCTAssertNil(action(49, context: context))
        XCTAssertNil(action(49, isRepeat: true), "holding space must not strobe the preview")
    }

    func test_spaceStaysWithTextAndFocusedControls() {
        var text = active
        text.isTextInputActive = true
        XCTAssertNil(action(49, context: text), "space types a space in a text field")

        var control = active
        control.firstResponderConsumesSpace = true
        XCTAssertNil(action(49, context: control), "space activates a focused button (Full Keyboard Access)")

        var inactive = active
        inactive.isEditorWindowActive = false
        XCTAssertNil(action(49, context: inactive), "sheets, alerts and panels keep space")
    }

    func test_modifiedSpacePassesThrough() {
        for modifier: NSEvent.ModifierFlags in [.command, .option, .control, .shift] {
            XCTAssertNil(action(49, modifiers: modifier), "\(modifier)")
        }
    }

    func test_spaceConsumerClassifier() {
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesSpace(NSButton()))
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesSpace(NSPopUpButton()))
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesSpace(NSSegmentedControl()))
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesSpace(NSTableView()))
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesSpace(NSView()), "the hosting view / canvas")
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesSpace(NSScrollView()))
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesSpace(nil))
    }

    // MARK: - ⌘A (Select All Photos)

    func test_commandASelectsAllPhotos() {
        XCTAssertEqual(action(0, modifiers: .command, characters: "a"), .selectAllPhotos)
        XCTAssertEqual(action(12, modifiers: .command, characters: "a"), .selectAllPhotos, "AZERTY: 'a' is on another physical key")
        XCTAssertEqual(action(0, modifiers: [.command, .capsLock], characters: "A"), .selectAllPhotos)
    }

    func test_commandAStaysWithTextFieldsSoStandardSelectAllWorks() {
        var context = active
        context.isTextInputActive = true
        XCTAssertNil(action(0, modifiers: .command, characters: "a", context: context))
    }

    func test_commandAStaysWithTablesAndSheets() {
        var table = active
        table.firstResponderConsumesSelectAll = true
        XCTAssertNil(action(0, modifiers: .command, characters: "a", context: table))

        var inactive = active
        inactive.isEditorWindowActive = false
        XCTAssertNil(action(0, modifiers: .command, characters: "a", context: inactive))
    }

    func test_commandARequiresPhotosAndNoRepeat() {
        var empty = active
        empty.hasPhotos = false
        XCTAssertNil(action(0, modifiers: .command, characters: "a", context: empty))
        XCTAssertNil(action(0, modifiers: .command, isRepeat: true, characters: "a"))
    }

    func test_otherCommandChordsAndModifiedAPassThrough() {
        XCTAssertNil(action(8, modifiers: .command, characters: "c"))
        XCTAssertNil(action(0, modifiers: [.command, .shift], characters: "a"), "⇧⌘A is not Select All")
        XCTAssertNil(action(0, modifiers: [.command, .option], characters: "a"))
        XCTAssertNil(action(0, modifiers: .control, characters: "a"))
    }

    func test_selectAllConsumerClassifier() {
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesSelectAll(NSTableView()))
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesSelectAll(NSOutlineView()))
        XCTAssertTrue(FilmstripKeyboardPolicy.consumesSelectAll(NSCollectionView()))
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesSelectAll(NSView()))
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesSelectAll(NSSlider()))
        XCTAssertFalse(FilmstripKeyboardPolicy.consumesSelectAll(nil))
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
