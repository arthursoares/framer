import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import FramerCore
@testable import Framer

@MainActor
final class ExportJobRetryTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("framer-retry-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suite = "framer-retry-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        addTeardownBlock { [directory, defaults] in
            try? FileManager.default.removeItem(at: directory!)
            defaults?.removePersistentDomain(forName: suite)
        }
    }

    // MARK: - retryDestination (pure collision rules)

    func test_retryReusesFreePlannedPath() throws {
        let planned = directory.appendingPathComponent("a_framed.jpg")
        let result = try AppState.retryDestination(
            planned: planned, leftPartialFile: false,
            item: PhotoItem(url: URL(fileURLWithPath: "/src/a.jpg")), config: .default,
            directory: directory, suffix: "framed", reservedPaths: []
        )
        XCTAssertEqual(result, planned)
    }

    func test_retryOverwritesOnlyThePartialFileTheFailedAttemptLeft() throws {
        let planned = directory.appendingPathComponent("a_framed.jpg")
        try Data("partial".utf8).write(to: planned)
        let result = try AppState.retryDestination(
            planned: planned, leftPartialFile: true,
            item: PhotoItem(url: URL(fileURLWithPath: "/src/a.jpg")), config: .default,
            directory: directory, suffix: "framed", reservedPaths: []
        )
        XCTAssertEqual(result, planned)
    }

    func test_retryNeverOverwritesAFileSomeoneElseCreatedOnThePlannedPath() throws {
        let planned = directory.appendingPathComponent("a_framed.jpg")
        try Data("user file".utf8).write(to: planned)
        let result = try AppState.retryDestination(
            planned: planned, leftPartialFile: false,
            item: PhotoItem(url: URL(fileURLWithPath: "/src/a.jpg")), config: .default,
            directory: directory, suffix: "framed", reservedPaths: []
        )
        XCTAssertEqual(result.lastPathComponent, "a_framed_2.jpg")
        XCTAssertEqual(try Data(contentsOf: planned), Data("user file".utf8))
    }

    func test_retryAvoidsAPathAnotherRunningJobNowReserves() throws {
        let planned = directory.appendingPathComponent("a_framed.jpg")
        let reserved: Set<String> = [
            planned.resolvingSymlinksInPath().standardizedFileURL.path
                .precomposedStringWithCanonicalMapping.lowercased()
        ]
        let result = try AppState.retryDestination(
            planned: planned, leftPartialFile: false,
            item: PhotoItem(url: URL(fileURLWithPath: "/src/a.jpg")), config: .default,
            directory: directory, suffix: "framed", reservedPaths: reserved
        )
        XCTAssertEqual(result.lastPathComponent, "a_framed_2.jpg")
    }

    // MARK: - End to end

    func test_failedItemsAreRecordedAndOnlyTheyAreRetriedOntoTheirPlannedPaths() async throws {
        let good = try makeJPEG(named: "good.jpg")
        let missingURL = directory.appendingPathComponent("late.jpg")
        let output = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        let state = AppState(initializeDefaults: false, defaults: defaults)
        defaults.set(false, forKey: ExportPreferences.openFinderKey)
        let items = [PhotoItem(url: good), PhotoItem(url: missingURL)]

        state.exportItems(items, to: output)
        try await waitForFinish(state)

        var job = try XCTUnwrap(state.exportQueue.first)
        guard case .failed(let message) = job.status else { return XCTFail("Expected failure, got \(job.status)") }
        XCTAssertEqual(message, "1 of 2 failed")
        XCTAssertEqual(job.failures.map(\.fileName), ["late.jpg"])
        XCTAssertFalse(job.failures[0].message.isEmpty, "The underlying error must be surfaced")

        let goodOutput = output.appendingPathComponent("good_framed.jpg")
        let goodStamp = try FileManager.default.attributesOfItem(atPath: goodOutput.path)[.modificationDate] as? Date

        // The missing source arrives; only that item is retried.
        _ = try makeJPEG(named: "late.jpg")
        state.retryJob(job)
        try await waitForFinish(state)

        job = try XCTUnwrap(state.exportQueue.first)
        XCTAssertEqual(job.status, .done)
        XCTAssertTrue(job.failures.isEmpty)
        XCTAssertEqual(state.exportQueue.count, 1, "Retry reuses the queue entry")
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: output.path).sorted(),
            ["good_framed.jpg", "late_framed.jpg"],
            "No _2 duplicates"
        )
        XCTAssertEqual(
            try FileManager.default.attributesOfItem(atPath: goodOutput.path)[.modificationDate] as? Date,
            goodStamp, "Items that already succeeded are not re-rendered"
        )
    }

    func test_finishingSuccessfullyRevealsTheFolderOnlyWhenPreferenceIsOn() async throws {
        let good = try makeJPEG(named: "good.jpg")
        let output = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let state = AppState(initializeDefaults: false, defaults: defaults)
        var revealed: [URL] = []
        state.revealFolder = { revealed.append($0) }

        defaults.set(false, forKey: ExportPreferences.openFinderKey)
        state.exportItems([PhotoItem(url: good)], to: output)
        try await waitForFinish(state)
        XCTAssertTrue(revealed.isEmpty)

        defaults.set(true, forKey: ExportPreferences.openFinderKey)
        state.exportItems([PhotoItem(url: good)], to: output)
        try await waitForFinish(state, jobIndex: 1)
        XCTAssertEqual(revealed, [output])
    }

    // MARK: - Helpers

    private func waitForFinish(_ state: AppState, jobIndex: Int = 0) async throws {
        for _ in 0..<400 {
            if state.exportQueue.indices.contains(jobIndex), state.exportQueue[jobIndex].status.isFinished { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTFail("Export did not finish in time")
    }

    @discardableResult
    private func makeJPEG(named name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 32, height: 24, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.8, green: 0.4, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 24))
        let image = try XCTUnwrap(context.makeImage())
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }
}
