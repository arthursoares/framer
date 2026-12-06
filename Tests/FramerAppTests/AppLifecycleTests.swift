import XCTest
@testable import Framer

@MainActor
final class AppLifecycleTests: XCTestCase {
    func test_closingTheLastWindowQuitsWhenNothingIsExporting() {
        XCTAssertTrue(AppLifecyclePolicy.shouldTerminateAfterLastWindowClosed(hasActiveExports: false))
    }

    func test_closingTheLastWindowKeepsTheAppAliveWhileExporting() {
        XCTAssertFalse(AppLifecyclePolicy.shouldTerminateAfterLastWindowClosed(hasActiveExports: true))
    }

    func test_hasActiveExportsTracksQueuedAndRunningJobsOnly() {
        let state = AppState(presetStore: .init(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)), initializeDefaults: false)
        XCTAssertFalse(state.hasActiveExports)

        func job(_ status: ExportJob.JobStatus) -> ExportJob {
            var job = ExportJob(items: [], config: .default, outputDirectory: URL(fileURLWithPath: "/tmp"))
            job.status = status
            return job
        }
        state.exportQueue = [job(.done), job(.cancelled), job(.failed("x"))]
        XCTAssertFalse(state.hasActiveExports)

        state.exportQueue.append(job(.running))
        XCTAssertTrue(state.hasActiveExports)

        state.exportQueue = [job(.queued)]
        XCTAssertTrue(state.hasActiveExports)
    }
}
