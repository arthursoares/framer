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
