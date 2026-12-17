import XCTest
import AppKit
import SwiftUI
import FramerCore
@testable import Framer

@MainActor
final class ExportBarSummaryTests: XCTestCase {
    func test_summaryShowsFormatQualityMetadataAndFirstFileName() {
        var config = ProcessingConfig(outputFormat: .jpeg(quality: 90))
        XCTAssertEqual(
            ExportSummary.text(config: config, suffix: "film", sourceName: "IMG_0001.heic"),
            "JPEG 90% · EXIF kept · IMG_0001_film.jpg"
        )

        config.outputFormat = .png
        config.noMetadata = true
        XCTAssertEqual(
            ExportSummary.text(config: config, suffix: "framed", sourceName: nil),
            "PNG · EXIF removed · photo_framed.png"
        )
    }

    func test_summaryNameMatchesTheNameTheExportActuallyUses() {
        let config = ProcessingConfig(outputFormat: .jpeg(quality: 80))
        let item = PhotoItem(url: URL(fileURLWithPath: "/shots/DSC 12.tif"))
        let actual = AppState.outputURL(
            for: item, config: config, directory: URL(fileURLWithPath: "/out"), suffix: "framed"
        ).lastPathComponent
        XCTAssertEqual(
            ExportSummary.sampleFileName(config: config, suffix: "framed", sourceName: item.url.lastPathComponent),
            actual
        )
    }

    // MARK: - Adaptive JPEG

    /// With an active Adaptive JPEG layer the Output slider is a ceiling, so
    /// the summary must not claim every file is written at a fixed quality.
    func test_summaryShowsAdaptivePolicyWithQualityAsCeiling() {
        var config = ProcessingConfig(outputFormat: .jpeg(quality: 90))
        config.layers = [.adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .balanced))]
        XCTAssertEqual(ExportSummary.settingsText(config: config), "JPEG Balanced, max 90% · EXIF kept")

        config.layers = [.adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .targetSize, targetKB: 2500))]
        XCTAssertEqual(ExportSummary.settingsText(config: config), "JPEG ~2500 KB, max 90% · EXIF kept")
    }

    func test_summaryIgnoresAdaptiveLayerForPNGAndWhenHidden() {
        var config = ProcessingConfig(outputFormat: .png)
        config.layers = [.adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .compact))]
        XCTAssertEqual(ExportSummary.formatText(config: config), "PNG")

        config.outputFormat = .jpeg(quality: 80)
        config.layers = [.adaptiveJPEG(AdaptiveJPEGLayerParams(enabled: false, mode: .compact))]
        XCTAssertEqual(ExportSummary.formatText(config: config), "JPEG 80%")
    }

    /// Last enabled layer wins — the summary names that layer's policy.
    func test_summaryUsesLastEnabledAdaptiveLayer() {
        var config = ProcessingConfig(outputFormat: .jpeg(quality: 95))
        config.layers = [
            .adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .preserve)),
            .adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .compact)),
            .adaptiveJPEG(AdaptiveJPEGLayerParams(enabled: false, mode: .balanced)),
        ]
        XCTAssertEqual(ExportSummary.formatText(config: config), "JPEG Compact, max 95%")
    }

    func test_outputQualityLabelBecomesCeilingOnlyWhileAdaptiveIsActive() {
        var config = ProcessingConfig(outputFormat: .jpeg(quality: 90))
        XCTAssertEqual(InspectorOutputControlState.qualityLabel(for: config), "Quality")
        XCTAssertEqual(InspectorOutputControlState.qualityHelp(for: config), "")

        config.layers = [.adaptiveJPEG(AdaptiveJPEGLayerParams())]
        XCTAssertEqual(InspectorOutputControlState.qualityLabel(for: config), "Max Quality")
        XCTAssertEqual(InspectorOutputControlState.qualityHelp(for: config), AdaptiveJPEGCopy.ceiling)
    }
}
