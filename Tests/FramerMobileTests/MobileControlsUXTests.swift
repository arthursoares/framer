import SwiftUI
import UIKit
import XCTest
import FramerCore
@testable import FramerMobile

@MainActor
final class MobileControlsUXTests: XCTestCase {
    func test_visibilityMutationTargetsStableLayerIDThroughEditorLayers() throws {
        let state = AppState()
        let borderID = try XCTUnwrap(UUID(uuidString: "18BA5657-490E-4CA1-A332-990E012D875F"))
        let paddingID = try XCTUnwrap(UUID(uuidString: "C7059F32-0F4B-4B1E-87C8-24DF25893D27"))
        let original: [CompositionLayer] = [
            .border(BorderLayerParams(id: borderID, enabled: true)),
            .padding(PaddingLayerParams(id: paddingID, enabled: false))
        ]
        state.editorLayers = original

        var updated = state.editorLayers
        XCTAssertTrue(LayerListMutation.toggleVisibility(of: paddingID, in: &updated))
        state.editorLayers = updated

        XCTAssertEqual(state.editorLayers.map(\.id), [borderID, paddingID])
        XCTAssertTrue(state.editorLayers[0].isEnabled)
        XCTAssertTrue(state.editorLayers[1].isEnabled)
        XCTAssertEqual(state.currentConfig.layers, state.editorLayers)

        let missingID = UUID()
        updated = state.editorLayers
        XCTAssertFalse(LayerListMutation.toggleVisibility(of: missingID, in: &updated))
        XCTAssertEqual(updated, state.editorLayers)
    }

    func test_reorderMutationsFollowCurrentIDsRatherThanCapturedIndexes() throws {
        let firstID = try XCTUnwrap(UUID(uuidString: "233C5C4C-CB9A-40EE-965B-FB0895285F42"))
        let secondID = try XCTUnwrap(UUID(uuidString: "FB899E4C-7861-49CC-9EE6-C2DA0D95BE8F"))
        let thirdID = try XCTUnwrap(UUID(uuidString: "8070D0FB-9F66-48BF-8BB5-36C5F8F8FCF6"))
        var layers: [CompositionLayer] = [
            .border(BorderLayerParams(id: firstID)),
            .padding(PaddingLayerParams(id: secondID)),
            .orientation(OrientationLayerParams(id: thirdID))
        ]

        XCTAssertTrue(LayerListMutation.move(firstID, to: thirdID, in: &layers))
        XCTAssertEqual(layers.map(\.id), [secondID, thirdID, firstID])

        XCTAssertTrue(LayerListMutation.move(thirdID, direction: .up, in: &layers))
        XCTAssertEqual(layers.map(\.id), [thirdID, secondID, firstID])
        XCTAssertFalse(LayerListMutation.move(thirdID, direction: .up, in: &layers))
        XCTAssertEqual(layers.map(\.id), [thirdID, secondID, firstID])

        XCTAssertTrue(LayerListMutation.delete(secondID, in: &layers))
        XCTAssertEqual(layers.map(\.id), [thirdID, firstID])
    }

    func test_modeTabUsesItsFullWidthRegionAndAccessibleMinimumHeight() {
        let proposedWidth: CGFloat = 160
        let size = hostedSize(
            of: MobileModeTabButton(title: "Presets", isSelected: true, action: {}),
            width: proposedWidth
        )

        XCTAssertEqual(size.width, proposedWidth, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(size.height, 44)
    }

    func test_layerVisibilityButtonMeetsMinimumHitTargetAtLargeDynamicType() {
        let size = hostedSize(
            of: LayerVisibilityButton(layerName: "Border", isEnabled: true, action: {}),
            width: 100
        )

        XCTAssertGreaterThanOrEqual(size.width, 44)
        XCTAssertGreaterThanOrEqual(size.height, 44)
    }

    // MARK: - Layer drop indicator

    func test_dropIndicatorSitsWhereTheDraggedLayerLands() throws {
        let ids = (0..<3).map { _ in UUID() }
        var layers: [CompositionLayer] = [
            .border(BorderLayerParams(id: ids[0])),
            .padding(PaddingLayerParams(id: ids[1])),
            .orientation(OrientationLayerParams(id: ids[2]))
        ]

        // Dragging down lands below the hovered row; dragging up lands above it.
        XCTAssertEqual(LayerListMutation.dropPlacement(dragged: ids[0], target: ids[2], in: layers), .after)
        XCTAssertEqual(LayerListMutation.dropPlacement(dragged: ids[2], target: ids[0], in: layers), .before)
        XCTAssertNil(LayerListMutation.dropPlacement(dragged: ids[1], target: ids[1], in: layers))
        XCTAssertNil(LayerListMutation.dropPlacement(dragged: UUID(), target: ids[1], in: layers))

        // And the placement agrees with what the move actually does.
        XCTAssertTrue(LayerListMutation.move(ids[0], to: ids[2], in: &layers))
        XCTAssertEqual(layers.map(\.id), [ids[1], ids[2], ids[0]], "moved below the target")
        XCTAssertTrue(LayerListMutation.move(ids[0], to: ids[1], in: &layers))
        XCTAssertEqual(layers.map(\.id), [ids[0], ids[1], ids[2]], "moved above the target")
    }

    func test_layerEditorPreviewShrinksWhenTheKeyboardTakesSpace() {
        XCTAssertGreaterThan(LayerDetailView.previewHeight(available: 730), 200)
        XCTAssertLessThan(LayerDetailView.previewHeight(available: 380), 130)
        XCTAssertGreaterThanOrEqual(LayerDetailView.previewHeight(available: 100), 96)
    }

    // MARK: - Dimension input

    func test_dimensionInputAcceptsOnlyPositiveValuesWithinTheLimit() {
        XCTAssertEqual(DimensionInput.validate("1080"), .valid(1080))
        XCTAssertEqual(DimensionInput.validate(" 12000 "), .valid(DimensionInput.maxPixels))
        XCTAssertEqual(DimensionInput.validate("1"), .valid(1))

        XCTAssertEqual(DimensionInput.validate(""), .empty)
        XCTAssertEqual(DimensionInput.validate("   "), .empty)
        XCTAssertEqual(DimensionInput.validate("0"), .invalid(message: "Must be at least 1 px."))
        XCTAssertEqual(DimensionInput.validate("12001"), .invalid(message: "Must be 12000 px or less."))
        XCTAssertEqual(DimensionInput.validate("99999999999999999999"), .invalid(message: "Enter a whole number."))
        XCTAssertEqual(DimensionInput.validate("-5"), .invalid(message: "Must be at least 1 px."))
        XCTAssertEqual(DimensionInput.validate("12a"), .invalid(message: "Enter a whole number."))
        XCTAssertEqual(DimensionInput.validate("3.5"), .invalid(message: "Enter a whole number."))
    }

    func test_dimensionPairsStayWithinTheOutputBudget() {
        // 7000 × 7000 = 49 MP fits; 7100 × 7100 = 50.4 MP does not.
        XCTAssertEqual(DimensionInput.validate("7000", pairedValue: 7000), .valid(7000))
        XCTAssertEqual(
            DimensionInput.validate("7100", pairedValue: 7100),
            .invalid(message: "Width × height can be at most 50 megapixels.")
        )
        // 12000 × 12000 was allowed by the per-side limit alone.
        XCTAssertNotEqual(DimensionInput.validate("12000", pairedValue: 12000), .valid(12000))
        XCTAssertEqual(DimensionInput.validate("12000", pairedValue: 4000), .valid(12000))
        // A preset with an enormous other side cannot be made worse or hidden by overflow.
        XCTAssertNotEqual(DimensionInput.validate("12000", pairedValue: Int.max / 100_000), .valid(12000))
    }

    func test_outputBudgetRefusesOversizedStacksButAllowsNormalFraming() {
        let frame: [CompositionLayer] = [
            .border(BorderLayerParams(thickness: .pixels(20))),
            .padding(PaddingLayerParams(thickness: 150))
        ]
        let phone = CGSize(width: 4032, height: 3024)
        XCTAssertNil(OutputBudget.refusalReason(sourcePixels: phone, rotation: 0, layers: frame))

        // A 48 MP photo plus default framing is ~58 MP and must keep exporting.
        let fortyEightMP = CGSize(width: 8064, height: 6048)
        XCTAssertNil(OutputBudget.refusalReason(sourcePixels: fortyEightMP, rotation: 0, layers: frame))

        // A preset canvas of 12000 × 12000 (144 MP) is refused with a reason.
        let huge = [CompositionLayer.canvas(CanvasLayerParams(width: 12_000, height: 12_000))]
        XCTAssertEqual(
            OutputBudget.refusalReason(sourcePixels: phone, rotation: 0, layers: huge),
            "Output would be too large (144 megapixels)."
        )
        // So is a huge intermediate that a later resize would shrink again.
        let spike: [CompositionLayer] = huge + [.resize(ResizeLayerParams(maxWidth: 1000, maxHeight: 1000))]
        XCTAssertNotNil(OutputBudget.refusalReason(sourcePixels: phone, rotation: 0, layers: spike))
    }

    func test_dimensionInputRatioTermsHaveNoUnitInMessages() {
        let range = DimensionInput.ratioRange
        XCTAssertEqual(DimensionInput.validate("16", range: range, unit: ""), .valid(16))
        XCTAssertEqual(DimensionInput.validate("0", range: range, unit: ""), .invalid(message: "Must be at least 1."))
        XCTAssertEqual(
            DimensionInput.validate("101", range: range, unit: ""),
            .invalid(message: "Must be 100 or less.")
        )
    }

    // MARK: - Caption colour

    func test_customCaptionColorStartsReadableAgainstTheFrame() {
        let white = CompositionLayer.padding(PaddingLayerParams(thickness: 100, fill: .color(.white)))
        let black = CompositionLayer.padding(PaddingLayerParams(thickness: 100, fill: .color(.black)))
        let hiddenBlack = CompositionLayer.padding(PaddingLayerParams(enabled: false, thickness: 100, fill: .color(.black)))
        let gradient = CompositionLayer.padding(PaddingLayerParams(thickness: 100, fill: .gradientLinear()))

        XCTAssertEqual(CaptionColorDefaults.startColor(behind: [white]), .black)
        XCTAssertEqual(CaptionColorDefaults.startColor(behind: [black]), .white)
        XCTAssertEqual(CaptionColorDefaults.startColor(behind: [white, hiddenBlack]), .black, "hidden layers are ignored")
        XCTAssertEqual(CaptionColorDefaults.startColor(behind: [gradient]), .black, "no solid frame: default")
        XCTAssertEqual(CaptionColorDefaults.startColor(behind: []), .black)
    }

    // MARK: - Preset strip order

    func test_presetShelfOrdersSavedThenFramingThenEffects() {
        let framing = PresetStore.framingPresetIDs
        let effectID = PresetStore.builtInPresetIDs.subtracting(framing).first!
        let saved = Preset(name: "Zed mine", config: .default)
        let alsoSaved = Preset(name: "Alpha mine", config: .default)
        let effect = Preset(id: effectID, name: "GPU Something", config: .default)
        // Store order is by name, so effects (capitalised) come first.
        var store = [effect, alsoSaved, saved]
        store += framing.reversed().enumerated().map { Preset(id: $1, name: "framing \($0)", config: .default) }

        let ordered = MobilePresetShelf.ordered(store)

        XCTAssertEqual(ordered.map(\.id), [alsoSaved.id, saved.id] + framing + [effectID])
    }

    func test_presetShelfKeepsRenamedBuiltInsInTheirGroup() {
        let renamed = Preset(id: PresetStore.framingPresetIDs[0], name: "My Minimal", config: .default)
        let saved = Preset(name: "Mine", config: .default)

        XCTAssertEqual(MobilePresetShelf.ordered([renamed, saved]).map(\.id), [saved.id, renamed.id])
    }

    private func hostedSize<Content: View>(of content: Content, width: CGFloat) -> CGSize {
        let controller = UIHostingController(
            rootView: content.environment(\.dynamicTypeSize, .accessibility5)
        )
        controller.loadViewIfNeeded()
        return controller.sizeThatFits(in: CGSize(width: width, height: 1_000))
    }
}
