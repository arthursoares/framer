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

    // MARK: - Optimize JPEG (Adaptive JPEG)

    /// With Optimize JPEG on, the Output slider is a ceiling, so the summary
    /// must not claim every file is written at a fixed quality.
    func test_summaryShowsOptimizeJPEGPolicyWithQualityAsUpperLimit() {
        var config = ProcessingConfig(outputFormat: .jpeg(quality: 90))
        config.jpegOptimization = AdaptiveJPEGLayerParams(mode: .balanced)
        XCTAssertEqual(ExportSummary.settingsText(config: config), "JPEG 90% · Optimized (Balanced) · EXIF kept")

        config.jpegOptimization = AdaptiveJPEGLayerParams(mode: .targetSize, targetKB: 800)
        XCTAssertEqual(ExportSummary.settingsText(config: config), "JPEG 90% · Target ~800 KB · EXIF kept")

        config.noMetadata = true
        XCTAssertEqual(ExportSummary.settingsText(config: config), "JPEG 90% · Target ~800 KB · EXIF removed")
    }

    func test_summaryIgnoresOptimizeJPEGForPNGAndWhenOff() {
        var config = ProcessingConfig(outputFormat: .png)
        config.jpegOptimization = AdaptiveJPEGLayerParams(mode: .compact)
        XCTAssertEqual(ExportSummary.formatText(config: config), "PNG")

        config.outputFormat = .jpeg(quality: 80)
        config.jpegOptimization = nil
        XCTAssertEqual(ExportSummary.formatText(config: config), "JPEG 80%")
    }

    func test_outputQualityLabelBecomesCeilingOnlyWhileOptimizeJPEGIsOn() {
        var config = ProcessingConfig(outputFormat: .jpeg(quality: 90))
        XCTAssertEqual(InspectorOutputControlState.qualityLabel(for: config), "Quality")
        XCTAssertEqual(InspectorOutputControlState.qualityHelp(for: config), "")

        config.jpegOptimization = AdaptiveJPEGLayerParams()
        XCTAssertEqual(InspectorOutputControlState.qualityLabel(for: config), "Max Quality")
        XCTAssertEqual(InspectorOutputControlState.qualityHelp(for: config), "Sets the upper quality limit.")
    }

    func test_optimizeJPEGControlIsOnlyShownForJPEG_andFootnoteFollowsTheMode() {
        var config = ProcessingConfig(outputFormat: .jpeg(quality: 90))
        XCTAssertTrue(InspectorOutputControlState.showsJPEGOptimization(for: config))
        XCTAssertNil(InspectorOutputControlState.jpegOptimizationFootnote(for: config))

        config.setJPEGCompression(.balanced)
        XCTAssertEqual(InspectorOutputControlState.jpegOptimizationFootnote(for: config),
                       AdaptiveJPEGCopy.exportOnlyFootnote)
        config.setJPEGCompression(.targetSize)
        XCTAssertEqual(InspectorOutputControlState.jpegOptimizationFootnote(for: config),
                       AdaptiveJPEGCopy.targetSizeFootnote)

        config.outputFormat = .png
        XCTAssertFalse(InspectorOutputControlState.showsJPEGOptimization(for: config))
    }
}
