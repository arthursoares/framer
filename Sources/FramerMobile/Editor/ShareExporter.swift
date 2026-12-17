import Foundation
import FramerCore

/// Outcome of rendering photos for the share sheet.
///
/// Every rendered file lives under `workDirectory`; removing that one
/// directory cleans up everything this render produced.
struct ShareRenderResult: Sendable {
    let workDirectory: URL
    /// Rendered files, in the same order as the input photos.
    let files: [URL]
    let failedCount: Int
    let wasCancelled: Bool
    /// Which photos failed and why, in input order.
    let failures: [ShareFailure]

    init(
        workDirectory: URL,
        files: [URL],
        failedCount: Int,
        wasCancelled: Bool,
        failures: [ShareFailure] = []
    ) {
        self.workDirectory = workDirectory
        self.files = files
        self.failedCount = failedCount
        self.wasCancelled = wasCancelled
        self.failures = failures
    }
}

/// One photo that could not be prepared for sharing.
struct ShareFailure: Sendable, Equatable {
    /// The library photo that failed, so "Retry Failed" can render just those.
    let itemID: PhotoItem.ID
    let fileName: String
    /// Short, user-facing reason, e.g. "Couldn’t be opened."
    let reason: String

    /// Maps a render error to a brief reason; never exposes file paths.
    nonisolated static func reason(for error: Error) -> String {
        switch error as? FramerError {
        case .invalidImage: return "Couldn’t be opened."
        case .encodingFailed, .unsupportedFormat: return "Couldn’t be exported in this format."
        default: return "Couldn’t be processed."
        }
    }
}

/// Owns one in-flight share render: progress for the overlay, and Cancel.
@MainActor
@Observable
final class ShareCoordinator {
    typealias Renderer = @Sendable (
        [PhotoItem], ProcessingConfig, @escaping @Sendable (Int) async -> Void
    ) async -> ShareRenderResult

    private(set) var isRunning = false
    private(set) var completed = 0
    private(set) var total = 0
    private var task: Task<Void, Never>?
    private var generation: UInt64 = 0
    @ObservationIgnored private let renderer: Renderer

    init(renderer: @escaping Renderer = { items, config, progress in
        await ShareExporter.render(
            items: items,
            config: config,
            maxConcurrency: ShareExporter.concurrency(itemCount: items.count),
            onProgress: progress
        )
    }) {
        self.renderer = renderer
    }

    /// Starts rendering `items`; ignored while another render is running.
    /// `onFinish` is not called for a cancelled render, whose files are
    /// already deleted.
    @discardableResult
    func start(
        items: [PhotoItem],
        config: ProcessingConfig,
        onFinish: @escaping @MainActor (ShareRenderResult) -> Void
    ) -> Task<Void, Never>? {
        guard !isRunning, !items.isEmpty else { return nil }
        generation &+= 1
        let requestGeneration = generation
        isRunning = true
        completed = 0
        total = items.count

        let renderer = self.renderer
        let progress: @Sendable (Int) async -> Void = { [weak self] count in
            await self?.updateProgress(count, generation: requestGeneration)
        }
        let newTask = Task { [weak self] in
            let result = await renderer(items, config, progress)
            guard let self else {
                try? FileManager.default.removeItem(at: result.workDirectory)
                return
            }
            guard !result.wasCancelled, !Task.isCancelled, requestGeneration == self.generation else {
                try? FileManager.default.removeItem(at: result.workDirectory)
                return
            }
            self.isRunning = false
            self.task = nil
            onFinish(result)
        }
        task = newTask
        return newTask
    }

    /// Hides the progress UI immediately; the render stops after any photo
    /// already in flight and removes everything it wrote.
    func cancel() {
        generation &+= 1
        task?.cancel()
        task = nil
        isRunning = false
    }

    private func updateProgress(_ count: Int, generation requestGeneration: UInt64) {
        guard requestGeneration == generation else { return }
        completed = count
    }
}

/// Full-resolution rendering for "Share Current" and "Share All Processed".
///
/// Both actions run the same `FrameProcessor.process` path the macOS export
/// uses, so the output format, JPEG quality and metadata settings apply to
/// whatever is shared. Output files are named after the original photo
/// (`IMG_1234_framed.jpg`), each inside its own folder so identical names
/// never collide.
enum ShareExporter {
    nonisolated static func concurrency(itemCount: Int) -> Int {
        guard itemCount > 0 else { return 1 }
        return min(2, itemCount)
    }

    /// Renders `items`. Cancelling the calling task stops scheduling new
    /// photos and deletes everything already written, so a cancelled run
    /// leaves no partial output behind.
    nonisolated static func render(
        items: [PhotoItem],
        config: ProcessingConfig,
        maxConcurrency: Int,
        onProgress: @escaping @Sendable (Int) async -> Void
    ) async -> ShareRenderResult {
        let workDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FramerShare-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        } catch {
            return ShareRenderResult(
                workDirectory: workDirectory, files: [], failedCount: items.count, wasCancelled: false,
                failures: items.map {
                    ShareFailure(itemID: $0.id, fileName: $0.url.lastPathComponent, reason: "Couldn’t be processed.")
                }
            )
        }

        var rendered: [(index: Int, url: URL)] = []
        var failed: [(index: Int, failure: ShareFailure)] = []
        var failedCount = 0
        var completedCount = 0

        await withTaskGroup(of: (Int, RenderOutcome).self) { group in
            var nextIndex = 0

            func enqueue() {
                guard nextIndex < items.count, !Task.isCancelled else { return }
                let index = nextIndex
                let item = items[index]
                nextIndex += 1
                group.addTask {
                    (index, await renderOne(item: item, config: config, workDirectory: workDirectory))
                }
            }

            for _ in 0..<max(1, maxConcurrency) { enqueue() }

            while let (index, outcome) = await group.next() {
                completedCount += 1
                switch outcome {
                case .rendered(let url):
                    rendered.append((index, url))
                case .failed(let reason):
                    if !Task.isCancelled {
                        failedCount += 1
                        failed.append((index, ShareFailure(
                            itemID: items[index].id,
                            fileName: items[index].url.lastPathComponent,
                            reason: reason
                        )))
                    }
                case .cancelled:
                    break
                }
                await onProgress(completedCount)
                enqueue()
            }
        }

        if Task.isCancelled {
            try? FileManager.default.removeItem(at: workDirectory)
            return ShareRenderResult(workDirectory: workDirectory, files: [], failedCount: 0, wasCancelled: true)
        }

        return ShareRenderResult(
            workDirectory: workDirectory,
            files: rendered.sorted { $0.index < $1.index }.map(\.url),
            failedCount: failedCount,
            wasCancelled: false,
            failures: failed.sorted { $0.index < $1.index }.map(\.failure)
        )
    }

    private enum RenderOutcome: Sendable {
        case rendered(URL)
        case failed(reason: String)
        case cancelled
    }

    private nonisolated static func renderOne(
        item: PhotoItem,
        config: ProcessingConfig,
        workDirectory: URL
    ) async -> RenderOutcome {
        guard !Task.isCancelled else { return .cancelled }
        // Presets and imports can carry sizes the size fields would have refused.
        if let reason = OutputBudget.refusalReason(for: item.url, config: config, rotation: item.rotation) {
            return .failed(reason: reason)
        }
        let folder = workDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let output = folder.appendingPathComponent(
            ShareFileNaming.exportFileName(sourceName: item.url.lastPathComponent, format: config.outputFormat)
        )
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try await FrameProcessor().process(
                input: item.url, output: output, config: config, rotation: item.rotation
            )
            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: folder)
                return .cancelled
            }
            return .rendered(output)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return .failed(reason: ShareFailure.reason(for: error))
        }
    }
}
