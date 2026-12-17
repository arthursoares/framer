import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import FramerCore
@testable import Framer

/// A multi-preset export is several jobs but one user request: progress,
/// result, retry and the Finder reveal are reported for the request, not for
/// whichever job happened to be first or last.
@MainActor
final class ExportRequestAggregationTests: XCTestCase {
    private let outputDirectory = URL(fileURLWithPath: "/tmp/framer-aggregation-out")

    // MARK: - Pure aggregation

    private func photos(_ count: Int) -> [PhotoItem] {
        (0..<count).map { PhotoItem(url: URL(fileURLWithPath: "/tmp/p\($0).jpg")) }
    }

    private func job(
        request: UUID?, photos count: Int, status: ExportJob.JobStatus,
        completed: Int = 0, succeeded: Int = 0, failedIndices: [Int] = []
    ) -> ExportJob {
        var job = ExportJob(items: photos(count), config: .default, outputDirectory: outputDirectory, label: "v")
        job.groupID = request
        job.status = status
        job.completedCount = completed
        job.succeededCount = succeeded
        job.failures = failedIndices.map {
            ExportItemFailure(index: $0, fileName: "p\($0).jpg", message: "boom", leftPartialFile: false)
        }
        return job
    }

    func test_partialFailureIsReportedAsOneResultNotAsTheLastJob() {
        let request = UUID()
        // The LAST job succeeded — the old footer would have said "Exported".
        let jobs = [
            job(request: request, photos: 15, status: .failed("2 of 15 failed"), failedIndices: [3, 9]),
            job(request: request, photos: 15, status: .done),
        ]
        let summary = ExportRequestSummary(requestID: request, jobs: jobs)

        XCTAssertEqual(summary.outcome, .hasFailures)
        XCTAssertEqual(summary.totalFiles, 30)
        XCTAssertEqual(summary.exportedFiles, 28)
        XCTAssertEqual(summary.failedFiles, 2)
        XCTAssertEqual(summary.resultText, "Exported 28 of 30 files · 2 failed")
        XCTAssertTrue(summary.canRetry)
        XCTAssertEqual(summary.outputDirectory, outputDirectory)
    }

    func test_fullSuccessReadsAsExportedFiles() {
        let request = UUID()
        let jobs = [job(request: request, photos: 2, status: .done), job(request: request, photos: 2, status: .done)]
        let summary = ExportRequestSummary(requestID: request, jobs: jobs)
        XCTAssertEqual(summary.outcome, .succeeded)
        XCTAssertEqual(summary.resultText, "Exported 4 files")
        XCTAssertFalse(summary.canRetry)

        let single = ExportRequestSummary(requestID: request, jobs: [job(request: request, photos: 1, status: .done)])
        XCTAssertEqual(single.resultText, "Exported 1 file")
    }

    func test_inProgressCountsFinishedSiblingsAndRunningFiles() {
        let request = UUID()
        let jobs = [
            job(request: request, photos: 10, status: .done),
            job(request: request, photos: 10, status: .running, completed: 4),
            job(request: request, photos: 10, status: .queued),
        ]
        let summary = ExportRequestSummary(requestID: request, jobs: jobs)
        XCTAssertEqual(summary.outcome, .inProgress)
        XCTAssertEqual(summary.processedFiles, 14)
        XCTAssertEqual(summary.totalFiles, 30)
        XCTAssertEqual(summary.progressText, "Exporting 14 of 30 files…")
    }

    func test_jobThatFailedBeforePlanningCountsEveryFileAsFailed() {
        let request = UUID()
        let jobs = [job(request: request, photos: 5, status: .failed("Could not inspect the export folder"))]
        let summary = ExportRequestSummary(requestID: request, jobs: jobs)
        XCTAssertEqual(summary.failedFiles, 5)
        XCTAssertEqual(summary.exportedFiles, 0)
        XCTAssertEqual(summary.resultText, "Exported 0 of 5 files · 5 failed")
    }

    func test_cancelledRequestIsNotReportedAsSuccessOrFailure() {
        let request = UUID()
        let jobs = [
            job(request: request, photos: 4, status: .done),
            job(request: request, photos: 4, status: .cancelled, completed: 1, succeeded: 1),
        ]
        let summary = ExportRequestSummary(requestID: request, jobs: jobs)
        XCTAssertEqual(summary.outcome, .cancelled)
        XCTAssertEqual(summary.resultText, "Exported 5 of 8 files · cancelled")
    }

    func test_cancelAfterAFailureDoesNotCountTheFailedFileAsExported() {
        let request = UUID()
        // 6 files: 2 written, 1 failed (index 1), 3 never attempted. `completedCount`
        // is 3 — it counts the failed attempt too, which is what used to leak into "exported".
        let jobs = [job(
            request: request, photos: 6, status: .cancelled,
            completed: 3, succeeded: 2, failedIndices: [1]
        )]
        let summary = ExportRequestSummary(requestID: request, jobs: jobs)

        XCTAssertEqual(summary.exportedFiles, 2)
        XCTAssertEqual(summary.failedFiles, 1)
        XCTAssertEqual(summary.outcome, .hasFailures)
        XCTAssertEqual(summary.resultText, "Exported 2 of 6 files · 1 failed · cancelled")
        XCTAssertFalse(summary.canRetry, "A cancelled job is not retryable; only .failed jobs are")
    }

    func test_cancelAfterEveryFileWasAttemptedIsStillCancelledNotSuccess() {
        let request = UUID()
        let jobs = [job(request: request, photos: 3, status: .cancelled, completed: 3, succeeded: 3)]
        let summary = ExportRequestSummary(requestID: request, jobs: jobs)

        XCTAssertEqual(summary.outcome, .cancelled)
        XCTAssertEqual(summary.exportedFiles, 3)
        XCTAssertEqual(summary.resultText, "Exported 3 of 3 files · cancelled")
        // `visibleResult` in the footer only shows .succeeded / .hasFailures.
        XCTAssertNotEqual(ExportRequestSummary.latestFinished(in: jobs)?.outcome, .succeeded)
    }

    func test_cancelledSiblingKeepsAnOtherwiseSuccessfulRequestFromReadingAsSuccess() {
        let request = UUID()
        let jobs = [
            job(request: request, photos: 2, status: .done),
            job(request: request, photos: 2, status: .cancelled, completed: 2, succeeded: 2),
        ]
        XCTAssertEqual(ExportRequestSummary(requestID: request, jobs: jobs).outcome, .cancelled)
    }

    func test_retryingACancelledJobDoesNothing() {
        let state = AppState(initializeDefaults: false, defaults: UserDefaults(suiteName: "framer-agg-\(UUID())")!)
        var cancelled = job(request: UUID(), photos: 3, status: .cancelled, completed: 2, succeeded: 1, failedIndices: [0])
        cancelled.destinations = (0..<3).map { URL(fileURLWithPath: "/tmp/framer-agg-\($0).jpg") }
        state.exportQueue = [cancelled]

        state.retryJob(cancelled)
        state.retryFailedExports(inRequest: cancelled.requestID)

        XCTAssertEqual(state.exportQueue[0].status, .cancelled, "Unattempted files must not be marked done by a retry")
        XCTAssertEqual(state.exportQueue[0].succeededCount, 1)
    }

    func test_requestsAreSeparatedAndJobsWithoutAGroupStandAlone() {
        let a = UUID()
        let b = UUID()
        let loose = job(request: nil, photos: 1, status: .done)
        let jobs = [
            job(request: a, photos: 1, status: .done),
            job(request: b, photos: 1, status: .running, completed: 0),
            job(request: a, photos: 1, status: .done),
            loose,
        ]
        let summaries = ExportRequestSummary.requests(in: jobs)
        XCTAssertEqual(summaries.map(\.requestID), [a, b, loose.id])
        XCTAssertEqual(summaries.map(\.jobCount), [2, 1, 1])
    }

    func test_activeProgressCombinesRequestsAndLatestFinishedWaitsForThem() {
        let a = UUID()
        let b = UUID()
        let jobs = [
            job(request: a, photos: 10, status: .done),
            job(request: b, photos: 10, status: .running, completed: 3),
        ]
        let progress = ExportRequestSummary.activeProgress(in: jobs)
        XCTAssertEqual(progress?.processed, 3)
        XCTAssertEqual(progress?.total, 10)
        XCTAssertNil(ExportRequestSummary.latestFinished(in: jobs), "Nothing to confirm while an export runs")

        let finished = [job(request: a, photos: 10, status: .done), job(request: b, photos: 10, status: .done)]
        XCTAssertNil(ExportRequestSummary.activeProgress(in: finished))
        XCTAssertEqual(ExportRequestSummary.latestFinished(in: finished)?.requestID, b)
    }

    func test_clearFinishedKeepsJobsOfARequestThatIsStillExporting() {
        let state = AppState(initializeDefaults: false, defaults: UserDefaults(suiteName: "framer-agg-\(UUID())")!)
        let busy = UUID()
        let idle = UUID()
        state.exportQueue = [
            job(request: busy, photos: 1, status: .done),
            job(request: busy, photos: 1, status: .running),
            job(request: idle, photos: 1, status: .done),
            job(request: idle, photos: 1, status: .failed("x"), failedIndices: [0]),
        ]
        state.clearFinishedExports()
        XCTAssertEqual(state.exportQueue.map(\.requestID), [busy, busy])
    }

    // MARK: - Failure listing

    func test_failureListingShowsFirstFiveUntilExpanded() {
        let failures = (0..<8).map {
            ExportItemFailure(index: $0, fileName: "p\($0).jpg", message: "x", leftPartialFile: false)
        }
        XCTAssertEqual(ExportFailureListing.visible(failures, expanded: false).count, 5)
        XCTAssertEqual(ExportFailureListing.visible(failures, expanded: true).count, 8)
        XCTAssertTrue(ExportFailureListing.isCollapsible(total: 8))
        XCTAssertFalse(ExportFailureListing.isCollapsible(total: 5))
    }

    // MARK: - Single reveal / retry, end to end

    private var directory: URL!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("framer-agg-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suite = "framer-agg-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        addTeardownBlock { [directory, defaults] in
            try? FileManager.default.removeItem(at: directory!)
            defaults?.removePersistentDomain(forName: suite)
        }
    }

    func test_finderOpensOncePerRequestNotOncePerVersion() async throws {
        let good = try makeJPEG(named: "good.jpg")
        let output = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defaults.set(true, forKey: ExportPreferences.openFinderKey)
        let state = AppState(initializeDefaults: false, defaults: defaults)
        var revealed: [URL] = []
        state.revealFolder = { revealed.append($0) }

        let versions: [(name: String, config: ProcessingConfig)] = [
            ("Film", .default), ("Noir", .default), ("Fade", .default),
        ]
        let request = state.exportItems([PhotoItem(url: good)], to: output, withPresets: versions)
        try await waitUntilAllFinished(state, expecting: 3)

        XCTAssertEqual(state.exportQueue.map(\.requestID), [request, request, request])
        XCTAssertEqual(revealed, [output], "One Finder window for the request, not one per version")
    }

    func test_cancelledRequestNeverRevealsTheFolderOrTurnsIntoSuccess() async throws {
        let good = try makeJPEG(named: "good.jpg")
        let output = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defaults.set(true, forKey: ExportPreferences.openFinderKey)
        let state = AppState(initializeDefaults: false, defaults: defaults)
        var revealed: [URL] = []
        state.revealFolder = { revealed.append($0) }

        let request = state.exportItems(
            [PhotoItem(url: good), PhotoItem(url: good)], to: output,
            withPresets: [("Film", .default), ("Noir", .default)]
        )
        // Cancel one version before its task has started; the other runs to completion.
        state.cancelJob(state.exportQueue[0])
        try await waitUntilAllFinished(state, expecting: 2)
        try await Task.sleep(for: .milliseconds(300)) // let the cancelled task wind down

        XCTAssertEqual(state.exportQueue[0].status, .cancelled, "The task must not overwrite a cancel with .done")
        let summary = ExportRequestSummary(requestID: request, jobs: state.exportQueue)
        XCTAssertEqual(summary.outcome, .cancelled)
        XCTAssertTrue(revealed.isEmpty, "A cancelled request must not open Finder")
    }

    func test_requestWithAFailureDoesNotRevealUntilRetrySucceeds() async throws {
        let good = try makeJPEG(named: "good.jpg")
        let lateURL = directory.appendingPathComponent("late.jpg")
        let output = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defaults.set(true, forKey: ExportPreferences.openFinderKey)
        let state = AppState(initializeDefaults: false, defaults: defaults)
        var revealed: [URL] = []
        state.revealFolder = { revealed.append($0) }

        let items = [PhotoItem(url: good), PhotoItem(url: lateURL)]
        let request = state.exportItems(items, to: output, withPresets: [("Film", .default), ("Noir", .default)])
        try await waitUntilAllFinished(state, expecting: 2)

        var summary = ExportRequestSummary(requestID: request, jobs: state.exportQueue)
        XCTAssertEqual(summary.outcome, .hasFailures)
        XCTAssertEqual(summary.resultText, "Exported 2 of 4 files · 2 failed")
        XCTAssertTrue(revealed.isEmpty, "A request with failures must not look finished")

        _ = try makeJPEG(named: "late.jpg")
        state.retryFailedExports(inRequest: request)
        try await waitUntilAllFinished(state, expecting: 2)

        summary = ExportRequestSummary(requestID: request, jobs: state.exportQueue)
        XCTAssertEqual(summary.outcome, .succeeded)
        XCTAssertEqual(summary.resultText, "Exported 4 files")
        XCTAssertEqual(revealed, [output], "Revealed once, when the whole request completed")
        XCTAssertEqual(state.exportQueue.count, 2, "Retry reuses the queue entries")
    }

    // MARK: - Helpers

    private func waitUntilAllFinished(_ state: AppState, expecting jobCount: Int) async throws {
        for _ in 0..<600 {
            if state.exportQueue.count == jobCount, state.exportQueue.allSatisfy({ $0.status.isFinished }) {
                // Let the final bookkeeping (reveal) run.
                try await Task.sleep(for: .milliseconds(50))
                return
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTFail("Exports did not finish in time")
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
