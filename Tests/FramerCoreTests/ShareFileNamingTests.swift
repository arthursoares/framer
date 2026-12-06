import XCTest
@testable import FramerCore

final class ShareFileNamingTests: XCTestCase {
    func test_importedFileNameKeepsOriginalNameAndExtension() {
        XCTAssertEqual(
            ShareFileNaming.importedFileName(suggested: "IMG_1234.HEIC", fallbackExtension: "jpg", fallbackIndex: 1),
            "IMG_1234.HEIC"
        )
    }

    func test_importedFileNameStripsDirectoriesAndUnsafeCharacters() {
        XCTAssertEqual(
            ShareFileNaming.importedFileName(suggested: "../../etc/pass:wd?.png", fallbackExtension: nil, fallbackIndex: 1),
            "pass_wd_.png"
        )
    }

    func test_importedFileNameFallsBackToPhotoNumberWhenNameMissing() {
        XCTAssertEqual(
            ShareFileNaming.importedFileName(suggested: nil, fallbackExtension: "heic", fallbackIndex: 3),
            "Photo 3.heic"
        )
        XCTAssertEqual(
            ShareFileNaming.importedFileName(suggested: "   ", fallbackExtension: ".png", fallbackIndex: 2),
            "Photo 2.png"
        )
        XCTAssertEqual(
            ShareFileNaming.importedFileName(suggested: ".jpg", fallbackExtension: nil, fallbackIndex: 0),
            "Photo 1.jpg"
        )
    }

    func test_importedFileNameAddsFallbackExtensionWhenNameHasNone() {
        XCTAssertEqual(
            ShareFileNaming.importedFileName(suggested: "Holiday", fallbackExtension: "heic", fallbackIndex: 1),
            "Holiday.heic"
        )
        XCTAssertEqual(
            ShareFileNaming.importedFileName(suggested: "Holiday", fallbackExtension: nil, fallbackIndex: 1),
            "Holiday.jpg"
        )
    }

    func test_importedFileNameLimitsStemLength() {
        let name = String(repeating: "a", count: 300) + ".jpg"
        let result = ShareFileNaming.importedFileName(suggested: name, fallbackExtension: nil, fallbackIndex: 1)
        XCTAssertEqual(result, String(repeating: "a", count: ShareFileNaming.maxStemLength) + ".jpg")
    }

    func test_exportFileNameFollowsFormatAndKeepsStem() {
        XCTAssertEqual(
            ShareFileNaming.exportFileName(sourceName: "IMG_1234.HEIC", format: .jpeg(quality: 90)),
            "IMG_1234_framed.jpg"
        )
        XCTAssertEqual(
            ShareFileNaming.exportFileName(sourceName: "Photo 2.jpg", format: .png),
            "Photo 2_framed.png"
        )
        XCTAssertEqual(
            ShareFileNaming.exportFileName(sourceName: "", format: .png),
            "Photo_framed.png"
        )
    }
}

final class OutputOptionsTests: XCTestCase {
    func test_switchingToJPEGResetsQualityTo100AndPNGHasNoQuality() {
        var config = ProcessingConfig.default
        OutputOptions.applyFormatSelection("png", to: &config)
        XCTAssertEqual(config.outputFormat, .png)
        XCTAssertNil(OutputOptions.jpegQuality(for: config.outputFormat))

        OutputOptions.applyFormatSelection("jpeg", to: &config)
        XCTAssertEqual(config.outputFormat, .jpeg(quality: 100))
    }

    func test_reselectingJPEGKeepsChosenQuality() {
        var config = ProcessingConfig.default
        OutputOptions.setJPEGQuality(80, on: &config)
        OutputOptions.applyFormatSelection("jpeg", to: &config)
        XCTAssertEqual(config.outputFormat, .jpeg(quality: 80))
    }

    func test_qualityIsClampedToSupportedRange() {
        var config = ProcessingConfig.default
        OutputOptions.setJPEGQuality(10, on: &config)
        XCTAssertEqual(config.outputFormat, .jpeg(quality: 60))
        OutputOptions.setJPEGQuality(500, on: &config)
        XCTAssertEqual(config.outputFormat, .jpeg(quality: 100))
    }

    func test_formatSelectionReflectsConfig() {
        XCTAssertEqual(OutputOptions.formatSelection(for: .png), "png")
        XCTAssertEqual(OutputOptions.formatSelection(for: .jpeg(quality: 70)), "jpeg")
    }
}
