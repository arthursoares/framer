import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import FramerCore
@testable import FramerMobile

@MainActor
final class ShareExportTests: XCTestCase {
    private var scratch: [URL] = []

    override func tearDown() {
        for url in scratch { try? FileManager.default.removeItem(at: url) }
        scratch = []
        super.tearDown()
    }

    func test_renderUsesOriginalNameFormatAndFullResolution() async throws {
        let source = try makeJPEG(named: "IMG_0042.jpg", width: 1600, height: 1200)
        var config = ProcessingConfig.default
        config.outputFormat = .png

        let result = await ShareExporter.render(
            items: [PhotoItem(url: source)], config: config, maxConcurrency: 1, onProgress: { _ in }
        )
        scratch.append(result.workDirectory)

        XCTAssertEqual(result.failedCount, 0)
        XCTAssertFalse(result.wasCancelled)
        let file = try XCTUnwrap(result.files.first)
        XCTAssertEqual(file.lastPathComponent, "IMG_0042_framed.png")
        XCTAssertTrue(file.path.hasPrefix(result.workDirectory.path))
        let output = try XCTUnwrap(CGImageSourceCreateWithURL(file as CFURL, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(output, 0, nil) as? [CFString: Any])
        let width = try XCTUnwrap(properties[kCGImagePropertyPixelWidth] as? Int)
        // Full-resolution render: well above the ~1200 px preview size.
        XCTAssertGreaterThan(width, 1600)
    }

    func test_renderKeepsPhotosWithTheSameNameApart() async throws {
        let first = try makeJPEG(named: "same.jpg", width: 64, height: 48)
        let second = try makeJPEG(named: "same.jpg", width: 64, height: 48)

        let result = await ShareExporter.render(
            items: [PhotoItem(url: first), PhotoItem(url: second)],
            config: .default, maxConcurrency: 2, onProgress: { _ in }
        )
        scratch.append(result.workDirectory)

        XCTAssertEqual(result.files.count, 2)
        XCTAssertEqual(Set(result.files.map(\.path)).count, 2)
        XCTAssertEqual(Set(result.files.map(\.lastPathComponent)), ["same_framed.jpg"])
    }

    func test_cancelledRenderLeavesNoOutputBehind() async throws {
        let source = try makeJPEG(named: "cancel.jpg", width: 64, height: 48)
        let items = [PhotoItem(url: source), PhotoItem(url: source), PhotoItem(url: source)]

        let task = Task { () -> ShareRenderResult in
            withUnsafeCurrentTask { $0?.cancel() }
            return await ShareExporter.render(items: items, config: .default, maxConcurrency: 2, onProgress: { _ in })
        }
        let result = await task.value

        XCTAssertTrue(result.wasCancelled)
        XCTAssertTrue(result.files.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: result.workDirectory.path))
    }

    func test_coordinatorPublishesResultAndStopsRunning() async {
        let item = PhotoItem(url: URL(fileURLWithPath: "/tmp/a.jpg"))
        let coordinator = ShareCoordinator(renderer: { items, _, progress in
            await progress(items.count)
            return ShareRenderResult(
                workDirectory: URL(fileURLWithPath: "/tmp/none"), files: [], failedCount: 0, wasCancelled: false
            )
        })
        var finished: ShareRenderResult?

        let task = coordinator.start(items: [item], config: .default) { finished = $0 }
        XCTAssertTrue(coordinator.isRunning)
        await task?.value

        XCTAssertNotNil(finished)
        XCTAssertFalse(coordinator.isRunning)
    }

    func test_cancelHidesProgressAndSuppressesFinishCallback() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FramerShare-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let gate = Gate()
        let coordinator = ShareCoordinator(renderer: { _, _, _ in
            await gate.wait()
            return ShareRenderResult(workDirectory: directory, files: [], failedCount: 0, wasCancelled: false)
        })
        var finishCount = 0

        let task = coordinator.start(
            items: [PhotoItem(url: URL(fileURLWithPath: "/tmp/a.jpg"))], config: .default
        ) { _ in finishCount += 1 }
        coordinator.cancel()
        XCTAssertFalse(coordinator.isRunning)
        await gate.open()
        await task?.value

        XCTAssertEqual(finishCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path), "stale output must be removed")
    }

    // MARK: - Partial failure decision

    func test_renderReportsWhichPhotosFailedAndWhy() async throws {
        let good = try makeJPEG(named: "good.jpg", width: 64, height: 48)
        let missing = PhotoItem(url: good.deletingLastPathComponent().appendingPathComponent("missing.jpg"))

        let result = await ShareExporter.render(
            items: [PhotoItem(url: good), missing], config: .default, maxConcurrency: 2, onProgress: { _ in }
        )
        scratch.append(result.workDirectory)

        XCTAssertEqual(result.files.count, 1)
        XCTAssertEqual(result.failedCount, 1)
        XCTAssertEqual(result.failures.map(\.fileName), ["missing.jpg"])
        XCTAssertEqual(result.failures.map(\.itemID), [missing.id])
        XCTAssertFalse(result.failures[0].reason.contains("/"), "reasons must not expose file paths")
    }

    func test_renderRefusesOversizedOutputAsAPerPhotoFailure() async throws {
        let good = try makeJPEG(named: "ok.jpg", width: 64, height: 48)
        var config = ProcessingConfig.default
        config.layers = [.canvas(CanvasLayerParams(width: 12_000, height: 12_000))]

        let result = await ShareExporter.render(
            items: [PhotoItem(url: good)], config: config, maxConcurrency: 1, onProgress: { _ in }
        )
        scratch.append(result.workDirectory)

        XCTAssertTrue(result.files.isEmpty)
        XCTAssertEqual(result.failedCount, 1)
        XCTAssertEqual(result.failures.map(\.fileName), ["ok.jpg"])
        XCTAssertEqual(result.failures.first?.reason, "Output would be too large (144 megapixels).")
    }

    func test_shareRenderConcurrencyStaysBounded() {
        XCTAssertEqual(ShareExporter.concurrency(itemCount: 0), 1)
        XCTAssertEqual(ShareExporter.concurrency(itemCount: 1), 1)
        XCTAssertEqual(ShareExporter.concurrency(itemCount: 50), 2)
    }

    func test_decisionSharesImmediatelyWhenEveryPhotoRendered() {
        XCTAssertEqual(BatchShareCompletion.decision(okCount: 3, totalCount: 3, failures: []), .shareNow)
        XCTAssertEqual(BatchShareCompletion.decision(okCount: 1, totalCount: 1, failures: []), .shareNow)
    }

    func test_decisionIsErrorOnlyWhenNothingRendered() {
        let failure = ShareFailure(itemID: UUID(), fileName: "a.jpg", reason: "Couldn’t be opened.")
        XCTAssertEqual(BatchShareCompletion.decision(okCount: 0, totalCount: 1, failures: [failure]), .allFailed)
        XCTAssertEqual(BatchShareCompletion.decision(okCount: 0, totalCount: 4, failures: []), .allFailed)
    }

    func test_decisionAsksBeforeSharingPartialResults() {
        let failures = [
            ShareFailure(itemID: UUID(), fileName: "IMG_1.jpg", reason: "Couldn’t be opened."),
            ShareFailure(itemID: UUID(), fileName: "IMG_2.jpg", reason: "Couldn’t be processed.")
        ]
        guard case .confirmPartial(let prompt) = BatchShareCompletion.decision(
            okCount: 3, totalCount: 5, failures: failures
        ) else { return XCTFail("expected a confirmation") }

        XCTAssertEqual(prompt.title, "3 of 5 Photos Ready")
        XCTAssertEqual(prompt.shareTitle, "Share 3 Photos")
        XCTAssertEqual(prompt.retryTitle, "Retry Failed")
        XCTAssertEqual(prompt.cancelTitle, "Cancel")
        XCTAssertEqual(
            prompt.message,
            "2 photos couldn’t be prepared.\nIMG_1.jpg — Couldn’t be opened.\nIMG_2.jpg — Couldn’t be processed."
        )
    }

    func test_confirmationListsAtMostThreeFailuresAndCountsTheRest() {
        let failures = (1...5).map {
            ShareFailure(itemID: UUID(), fileName: "IMG_\($0).jpg", reason: "Couldn’t be opened.")
        }
        let message = BatchShareCompletion.failureMessage(failedCount: 5, failures: failures)
        XCTAssertEqual(message.split(separator: "\n").count, 5, "header + 3 names + summary")
        XCTAssertTrue(message.hasPrefix("5 photos couldn’t be prepared."))
        XCTAssertTrue(message.hasSuffix("and 2 more"))
        XCTAssertFalse(message.contains("IMG_4.jpg"))

        XCTAssertEqual(
            BatchShareCompletion.failureMessage(failedCount: 1, failures: []),
            "1 photo couldn’t be prepared."
        )
    }

    func test_shareMenuCopyNamesTheBatchScope() {
        XCTAssertNil(ShareScopeCopy.editsNote(photoCount: 0))
        XCTAssertNil(ShareScopeCopy.editsNote(photoCount: 1))
        XCTAssertEqual(ShareScopeCopy.editsNote(photoCount: 4), "Edits apply to all 4 photos")
        XCTAssertEqual(ShareScopeCopy.allActionTitle(photoCount: 4), "Share All 4 Photos")
        XCTAssertEqual(ShareScopeCopy.singleActionTitle, "Share")
    }

    func test_retryMergeKeepsRenderedPhotosAndReplacesFailures() {
        let firstDirectory = URL(fileURLWithPath: "/tmp/first")
        let retryDirectory = URL(fileURLWithPath: "/tmp/retry")
        let stillFailing = ShareFailure(itemID: UUID(), fileName: "b.jpg", reason: "Couldn’t be opened.")
        let original = PendingShare(
            result: ShareRenderResult(
                workDirectory: firstDirectory,
                files: [URL(fileURLWithPath: "/tmp/first/a.jpg")],
                failedCount: 2,
                wasCancelled: false,
                failures: [
                    stillFailing,
                    ShareFailure(itemID: UUID(), fileName: "c.jpg", reason: "Couldn’t be opened.")
                ]
            ),
            totalCount: 3
        )

        let merged = original.merging(retry: ShareRenderResult(
            workDirectory: retryDirectory,
            files: [URL(fileURLWithPath: "/tmp/retry/c.jpg")],
            failedCount: 1,
            wasCancelled: false,
            failures: [stillFailing]
        ))

        XCTAssertEqual(merged.files.map(\.lastPathComponent), ["a.jpg", "c.jpg"])
        XCTAssertEqual(merged.failures, [stillFailing])
        XCTAssertEqual(merged.workDirectories, [firstDirectory, retryDirectory])
        XCTAssertNotEqual(merged.id, original.id)
        XCTAssertEqual(
            BatchShareCompletion.decision(
                okCount: merged.files.count, totalCount: merged.totalCount, failures: merged.failures
            ),
            .confirmPartial(ShareConfirmationPrompt(
                title: "2 of 3 Photos Ready",
                message: "1 photo couldn’t be prepared.\nb.jpg — Couldn’t be opened.",
                shareTitle: "Share 2 Photos"
            ))
        )
    }

    // MARK: - Helpers

    private func makeJPEG(named name: String, width: Int, height: Int) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShareExportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        scratch.append(folder)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let url = folder.appendingPathComponent(name)
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }
}

private actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}
