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
}
