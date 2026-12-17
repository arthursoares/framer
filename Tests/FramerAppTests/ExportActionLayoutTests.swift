import XCTest
import FramerCore
@testable import Framer

final class ExportActionLayoutTests: XCTestCase {
    func test_strictSubsetSelectionMakesExportSelectedPrimary() {
        XCTAssertEqual(
            ExportActionLayout.resolve(libraryCount: 10, selectedCount: 3),
            .pair(primary: .exportSelected)
        )
        XCTAssertEqual(
            ExportActionLayout.resolve(libraryCount: 2, selectedCount: 1),
            .pair(primary: .exportSelected)
        )
    }

    func test_exportAllIsPrimaryWhenNothingOrEverythingIsSelected() {
        XCTAssertEqual(ExportActionLayout.resolve(libraryCount: 10, selectedCount: 0), .pair(primary: .exportAll))
        XCTAssertEqual(ExportActionLayout.resolve(libraryCount: 10, selectedCount: 10), .pair(primary: .exportAll))
    }

    func test_onePhotoGetsASingleExportAction() {
        XCTAssertEqual(ExportActionLayout.resolve(libraryCount: 1, selectedCount: 0), .single)
        XCTAssertEqual(ExportActionLayout.resolve(libraryCount: 1, selectedCount: 1), .single)
    }

    func test_emptyLibraryHasNoPrimaryAction() {
        XCTAssertEqual(ExportActionLayout.resolve(libraryCount: 0, selectedCount: 0), .pair(primary: nil))
    }
}

final class ExportAssetWarningTests: XCTestCase {
    private func missing(_ kind: LayerAssetKind, _ reference: String, display: String? = nil) -> MissingLayerAsset {
        MissingLayerAsset(
            layerID: UUID(), layerIndex: 0, kind: kind,
            reference: reference, displayName: display ?? reference
        )
    }

    func test_copyNamesTheKindAndTheMissingFile() {
        XCTAssertEqual(
            LayerAssetWarningCopy.missingText(for: missing(.lut, "kodak.cube", display: "Kodak 400")),
            "Missing LUT: Kodak 400"
        )
        XCTAssertEqual(
            LayerAssetWarningCopy.missingText(for: missing(.overlay, "dust_03")),
            "Missing overlay: dust_03"
        )
    }

    func test_sameMissingFileUsedByManyVersionsIsListedOnce() {
        let assets = [
            missing(.lut, "a.cube"), missing(.lut, "a.cube"),
            missing(.overlay, "a.cube"), missing(.lut, "b.cube"),
        ]
        XCTAssertEqual(ExportAssetWarning.unique(assets).count, 3)
        let detail = ExportAssetWarning.detailText(for: assets)
        XCTAssertEqual(detail.components(separatedBy: "Missing LUT: a.cube").count - 1, 1)
        XCTAssertTrue(detail.contains("Missing overlay: a.cube"))
        XCTAssertTrue(detail.hasSuffix(ExportAssetWarning.footnote))
    }

    func test_checkReportsOnlyEnabledLayersWhoseFileIsGone() async {
        let gone = "framer-test-missing-\(UUID().uuidString).cube"
        var enabled = ProcessingConfig.default
        enabled.layers = [.lut(LUTLayerParams(lutName: "Gone", lutFileName: gone))]
        var disabled = ProcessingConfig.default
        disabled.layers = [.lut(LUTLayerParams(enabled: false, lutName: "Gone", lutFileName: gone))]
        var unchosen = ProcessingConfig.default
        unchosen.layers = [.lut(LUTLayerParams())]

        let found = await ExportAssetWarning.missingAssets(in: [enabled, enabled, disabled, unchosen, .default])
        XCTAssertEqual(found.count, 1, "Duplicates across versions collapse; disabled/unchosen layers are not reported")
        XCTAssertEqual(found.first?.kind, .lut)
        XCTAssertEqual(found.first?.reference, gone)
        XCTAssertEqual(found.first?.displayName, "Gone")

        let clean = await ExportAssetWarning.missingAssets(in: [disabled, unchosen, .default])
        XCTAssertTrue(clean.isEmpty)
    }
}
