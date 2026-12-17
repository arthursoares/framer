import XCTest
@testable import FramerCore

final class PresetOutputSummaryTests: XCTestCase {
    func test_identicalOutputSettingsProduceNoDescription() {
        var preset = ProcessingConfig.default
        preset.padding = 400 // look changes are not output changes
        XCTAssertEqual(PresetOutputSummary.changes(applying: preset, over: .default), [])
        XCTAssertNil(PresetOutputSummary.description(applying: preset, over: .default))
    }

    func test_formatSwitchToPNGIsReported() {
        var preset = ProcessingConfig.default
        preset.outputFormat = .png
        XCTAssertEqual(PresetOutputSummary.description(applying: preset, over: .default), "Sets output: PNG")
    }

    func test_jpegQualityChangeIsReported() {
        var preset = ProcessingConfig.default
        preset.outputFormat = .jpeg(quality: 80)
        XCTAssertEqual(PresetOutputSummary.description(applying: preset, over: .default), "Sets output: JPEG 80%")
    }

    func test_adaptiveJPEG_reportsOnlyEffectiveExportChanges() {
        let current = ProcessingConfig(jpegOptimization: .init())
        var preset = ProcessingConfig(jpegOptimization: .init(targetKB: 500))
        // Same mode; an inactive size budget or a different UUID is not a change.
        XCTAssertNil(PresetOutputSummary.description(applying: preset, over: current))
        preset.jpegOptimization = .init(mode: .targetSize, targetKB: 500)
        XCTAssertEqual(PresetOutputSummary.changes(applying: preset, over: current),
                       ["JPEG 100% · Target ~500 KB"])
        XCTAssertEqual(PresetOutputSummary.changes(applying: .default, over: current), ["JPEG 100%"])
    }

    func test_adaptiveJPEG_turningItOnIsReported_andPNGPresetsIgnoreIt() {
        let preset = ProcessingConfig(jpegOptimization: .init(mode: .balanced))
        XCTAssertEqual(PresetOutputSummary.changes(applying: preset, over: .default),
                       ["JPEG 100% · Optimized (Balanced)"])

        var png = preset
        png.outputFormat = .png
        XCTAssertEqual(PresetOutputSummary.changes(applying: png, over: .default), ["PNG"])
    }

    func test_exifStrippingIsReportedOnlyWhenApplyingTurnsItOn() {
        var strips = ProcessingConfig.default
        strips.noMetadata = true
        XCTAssertEqual(PresetOutputSummary.changes(applying: strips, over: .default), ["removes metadata"])
        XCTAssertEqual(PresetOutputSummary.changes(applying: strips, over: strips), [])
    }

    func test_neverReportsKeepsExifBecauseStrippingIsSticky() {
        var strips = ProcessingConfig.default
        strips.noMetadata = true
        // Applying a keep-EXIF preset over a stripping config leaves stripping on: no note.
        XCTAssertEqual(PresetOutputSummary.changes(applying: .default, over: strips), [])
        XCTAssertNil(PresetOutputSummary.description(applying: .default, over: strips))
    }

    func test_formatChangeStillReportedWhileStickyStrippingHolds() {
        var strips = ProcessingConfig.default
        strips.noMetadata = true
        var preset = ProcessingConfig.default
        preset.outputFormat = .png
        XCTAssertEqual(PresetOutputSummary.description(applying: preset, over: strips), "Sets output: PNG")
    }

    func test_formatAndExifAreCombined() {
        var preset = ProcessingConfig.default
        preset.outputFormat = .png
        preset.noMetadata = true
        XCTAssertEqual(
            PresetOutputSummary.description(applying: preset, over: .default),
            "Sets output: PNG, removes metadata"
        )
    }
}
