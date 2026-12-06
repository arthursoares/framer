import XCTest
@testable import FramerCore

final class PhotoImportTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoImportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    private func touch(_ relativePath: String) throws -> URL {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0]).write(to: url)
        return url
    }

    // MARK: - Classification

    func testKindClassifiesExtensionsCaseInsensitively() {
        XCTAssertEqual(PhotoImport.kind(forPathExtension: "JPG"), .supported)
        XCTAssertEqual(PhotoImport.kind(forPathExtension: "heic"), .supported)
        XCTAssertEqual(PhotoImport.kind(forPathExtension: "tif"), .supported)
        for raw in ["dng", "CR3", "arw", "NEF", "raf"] {
            XCTAssertEqual(PhotoImport.kind(forPathExtension: raw), .raw, raw)
        }
        XCTAssertEqual(PhotoImport.kind(forPathExtension: "webp"), .unsupportedImage)
        XCTAssertEqual(PhotoImport.kind(forPathExtension: "txt"), .other)
        XCTAssertEqual(PhotoImport.kind(forPathExtension: ""), .other)
    }

    // MARK: - Summary message

    func testMessageFormatting() {
        XCTAssertEqual(PhotoImportSummary(added: 12, rawSkipped: 3).message,
                       "Added 12 photos · 3 RAW files skipped (unsupported)")
        XCTAssertEqual(PhotoImportSummary(added: 1).message, "Added 1 photo")
        XCTAssertEqual(PhotoImportSummary(duplicates: 2, rawSkipped: 1).message,
                       "No photos added · 1 RAW file skipped (unsupported) · 2 already in library")
        XCTAssertEqual(PhotoImportSummary().message, "No supported photos found")
        XCTAssertFalse(PhotoImportSummary(added: 2).hasIssues)
        XCTAssertTrue(PhotoImportSummary(added: 2, unreadable: 1).hasIssues)
    }

    // MARK: - Planning

    func testPlanSeparatesSupportedRawAndUnsupportedFiles() throws {
        let jpg = try touch("a.jpg")
        let raw = try touch("b.DNG")
        let webp = try touch("c.webp")
        let txt = try touch("notes.txt")

        let plan = PhotoImport.plan(urls: [jpg, raw, webp, txt])

        XCTAssertEqual(plan.files, [jpg])
        XCTAssertEqual(plan.summary, PhotoImportSummary(
            added: 1, duplicates: 0, rawSkipped: 1, unsupportedSkipped: 2, unreadable: 0))
    }

    func testPlanCountsDuplicatesAgainstLibraryAndWithinBatch() throws {
        let a = try touch("a.jpg")
        let b = try touch("b.png")

        let plan = PhotoImport.plan(urls: [a, b, a], existing: [a])

        XCTAssertEqual(plan.files, [b])
        XCTAssertEqual(plan.summary.added, 1)
        XCTAssertEqual(plan.summary.duplicates, 2)
    }

    func testPlanReportsMissingFilesAsUnreadable() {
        let missing = root.appendingPathComponent("nope.jpg")
        let plan = PhotoImport.plan(urls: [missing])
        XCTAssertTrue(plan.files.isEmpty)
        XCTAssertEqual(plan.summary.unreadable, 1)
    }

    func testPlanRecursesIntoSubfoldersInStableOrder() throws {
        let top = try touch("shoot/b.jpg")
        let nested = try touch("shoot/day1/a.png")
        let deeper = try touch("shoot/day1/raw/c.jpeg")
        try touch("shoot/day1/raw/c.cr3")

        let plan = PhotoImport.plan(urls: [root.appendingPathComponent("shoot")])

        XCTAssertEqual(Set(plan.files.map(\.lastPathComponent)),
                       Set([top, nested, deeper].map(\.lastPathComponent)))
        XCTAssertEqual(plan.files, plan.files.sorted {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
        })
        XCTAssertEqual(plan.summary.added, 3)
        XCTAssertEqual(plan.summary.rawSkipped, 1)
    }

    func testPlanIgnoresUnrelatedFilesAndHiddenFilesInsideFolders() throws {
        let keep = try touch("folder/keep.jpg")
        try touch("folder/readme.txt")
        try touch("folder/.DS_Store")
        try touch("folder/.hidden.jpg")
        try touch("folder/.hiddendir/inner.jpg")

        let plan = PhotoImport.plan(urls: [root.appendingPathComponent("folder")])

        XCTAssertEqual(plan.files.map(\.lastPathComponent), [keep.lastPathComponent])
        XCTAssertEqual(plan.summary, PhotoImportSummary(added: 1))
    }

    func testPlanSkipsPackageContents() throws {
        try touch("folder/Photos.photoslibrary/Masters/inside.jpg")
        let plan = PhotoImport.plan(urls: [root.appendingPathComponent("folder")])
        XCTAssertTrue(plan.files.isEmpty)
        XCTAssertTrue(plan.summary.foundNothing)
    }

    func testPlanHonoursMaxDepth() throws {
        try touch("f/1.jpg")          // depth 1
        try touch("f/a/2.jpg")        // depth 2
        try touch("f/a/b/3.jpg")      // depth 3
        let folder = root.appendingPathComponent("f")

        XCTAssertEqual(PhotoImport.plan(urls: [folder], maxDepth: 1).files.count, 1)
        XCTAssertEqual(PhotoImport.plan(urls: [folder], maxDepth: 2).files.count, 2)
        XCTAssertEqual(PhotoImport.plan(urls: [folder], maxDepth: 3).files.count, 3)
        XCTAssertEqual(PhotoImport.plan(urls: [folder], maxDepth: 0).files.count, 0)
    }

    func testPlanOfFolderWithOnlyRawReportsRawSkipped() throws {
        try touch("raws/1.ARW")
        try touch("raws/2.NEF")
        let plan = PhotoImport.plan(urls: [root.appendingPathComponent("raws")])
        XCTAssertTrue(plan.files.isEmpty)
        XCTAssertEqual(plan.summary.rawSkipped, 2)
        XCTAssertEqual(plan.summary.message, "No photos added · 2 RAW files skipped (unsupported)")
    }
}
