import SwiftUI
import ImageIO
import FramerCore

@MainActor
@Observable
final class PreviewViewModel {
    typealias Renderer = @Sendable (URL, ProcessingConfig, Int) async throws -> CGImage
    typealias OriginalLoader = @Sendable (URL, Int) async throws -> CGImage
    /// Pixel size the export will have for (photo, config, user rotation), or nil if unknown.
    typealias ExportSizer = @Sendable (URL, ProcessingConfig, Int) -> CGSize?

    var previewImage: UIImage?
    var originalImage: UIImage?
    var isLoading = false
    /// True once a single render has taken long enough to be worth a progress
    /// indicator. Quick live updates never set it, so the indicator can't flash.
    var isRenderSlow = false
    var error: String?
    var isOriginalLoading = false
    var originalError: String?
    /// Final export dimensions of the previewed photo (not the preview bitmap's).
    var exportSize: CGSize?

    private var renderTask: Task<Void, Never>?
    /// Newest config not yet rendered; the running loop takes it next.
    private var pendingConfig: ProcessingConfig?
    private var originalLoadTask: Task<Void, Never>?
    private let processor: FrameProcessor
    private let renderer: Renderer
    private let originalLoader: OriginalLoader
    private let exportSizer: ExportSizer
    private var renderGeneration: UInt64 = 0
    private var originalLoadGeneration: UInt64 = 0
    private var previewPhotoID: PhotoItem.ID?
    private var previewRotation: Int?
    private var originalPhotoID: PhotoItem.ID?
    private var originalRotation: Int?

    init(
        renderer: Renderer? = nil,
        originalLoader: OriginalLoader? = nil,
        exportSizer: ExportSizer? = nil
    ) {
        self.exportSizer = exportSizer ?? { url, config, rotation in
            Self.exportSize(for: url, config: config, rotation: rotation)
        }
        let processor = FrameProcessor(cachesPreviewSource: true)
        self.processor = processor
        let originalProcessor = FrameProcessor()
        if let renderer {
            self.renderer = renderer
        } else {
            self.renderer = { url, config, rotation in
                try await processor.previewCGImage(for: url, config: config, rotation: rotation)
            }
        }
        self.originalLoader = originalLoader ?? { url, rotation in
            try await originalProcessor.previewCGImage(
                for: url,
                config: ProcessingConfig(layers: []),
                rotation: rotation,
                maxDimension: 1200
            )
        }
    }

    @discardableResult
    func updatePreview(
        for item: PhotoItem?,
        config: ProcessingConfig,
        includeOriginal: Bool = false
    ) -> Task<Void, Never>? {
        guard let item else {
            renderTask?.cancel()
            renderGeneration &+= 1
            renderTask = nil
            pendingConfig = nil
            isRenderSlow = false
            previewPhotoID = nil
            previewRotation = nil
            previewImage = nil
            error = nil
            exportSize = nil
            isLoading = false
            resetOriginalState()
            return nil
        }

        let selectionChanged = previewPhotoID != item.id || previewRotation != item.rotation
        previewPhotoID = item.id
        previewRotation = item.rotation
        if selectionChanged {
            previewImage = nil
            exportSize = nil
            resetOriginalState()
        }
        isLoading = true
        error = nil

        if includeOriginal {
            loadOriginalIfNeeded(for: item)
        }

        // Live edits: never cancel a render of the same photo. The running loop
        // publishes it, then picks up only the newest config, so a slider drag
        // updates continuously instead of waiting for the drag to pause.
        pendingConfig = config
        if !selectionChanged, let renderTask { return renderTask }

        renderTask?.cancel()
        renderGeneration &+= 1
        let generation = renderGeneration

        let task = Task {
            defer {
                if generation == renderGeneration {
                    isLoading = false
                    isRenderSlow = false
                    renderTask = nil
                }
            }
            // No suspension between the final check and `defer`, so a config
            // queued at the last moment is never lost.
            while !Task.isCancelled, generation == renderGeneration, let config = pendingConfig {
                pendingConfig = nil
                await render(item, config: config, generation: generation)
            }
        }
        renderTask = task
        return task
    }

    private func render(_ item: PhotoItem, config: ProcessingConfig, generation: UInt64) async {
        let slowNotice = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, generation == renderGeneration else { return }
            isRenderSlow = true
        }
        defer { slowNotice.cancel() }

        do {
            let cgPreview = try await renderer(item.url, config, item.rotation)
            guard !Task.isCancelled, generation == renderGeneration else { return }
            previewImage = UIImage(cgImage: cgPreview)
            exportSize = exportSizer(item.url, config, item.rotation)
        } catch is CancellationError {
            return
        } catch {
            // A newer config is about to render; let that one decide.
            guard !Task.isCancelled, generation == renderGeneration, pendingConfig == nil else { return }
            self.error = error.localizedDescription
        }
    }

    /// Frees the decoded photo kept for live edits. The next edit decodes it again.
    func handleMemoryWarning() {
        Task { await processor.releasePreviewSource() }
    }

    @discardableResult
    func loadOriginalIfNeeded(for item: PhotoItem?) -> Task<Void, Never>? {
        guard let item else {
            resetOriginalState()
            return nil
        }

        let matchesRequest = originalPhotoID == item.id && originalRotation == item.rotation
        if matchesRequest, originalImage != nil || isOriginalLoading {
            return originalLoadTask
        }

        originalLoadTask?.cancel()
        originalLoadGeneration &+= 1
        let generation = originalLoadGeneration
        let photoID = item.id
        let itemURL = item.url
        let rotation = item.rotation
        originalPhotoID = photoID
        originalRotation = rotation
        originalImage = nil
        originalError = nil
        isOriginalLoading = true

        let task = Task(priority: .utility) {
            defer {
                if generation == originalLoadGeneration {
                    isOriginalLoading = false
                    originalLoadTask = nil
                }
            }
            do {
                let cgImage = try await originalLoader(itemURL, rotation)
                guard !Task.isCancelled,
                      generation == originalLoadGeneration,
                      originalPhotoID == photoID,
                      originalRotation == rotation else { return }
                originalImage = UIImage(cgImage: cgImage)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      generation == originalLoadGeneration,
                      originalPhotoID == photoID,
                      originalRotation == rotation else { return }
                originalError = error.localizedDescription
            }
        }
        originalLoadTask = task
        return task
    }

    /// Export dimensions from the photo's header plus the layer stack's size
    /// rules (`BorderRenderer.outputSize`), without rendering anything.
    ///
    /// Returns nil for legacy configs without layers: their size comes from the
    /// legacy border path, which this does not model, so no badge is better than
    /// a wrong one.
    nonisolated static func exportSize(for url: URL, config: ProcessingConfig, rotation: Int) -> CGSize? {
        guard let layers = config.layers,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        let exifOrientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        return exportSize(
            sourcePixels: CGSize(width: width, height: height),
            exifOrientation: exifOrientation,
            rotation: rotation,
            layers: layers
        )
    }

    /// Pure core of `exportSize(for:config:rotation:)`: EXIF orientations 5–8
    /// and user rotations of 90°/270° swap the photo's sides before the layers run.
    nonisolated static func exportSize(
        sourcePixels: CGSize,
        exifOrientation: Int,
        rotation: Int,
        layers: [CompositionLayer]
    ) -> CGSize {
        var size = sourcePixels
        if (5...8).contains(exifOrientation) {
            size = CGSize(width: size.height, height: size.width)
        }
        if ((rotation % 360) + 360) % 180 != 0 {
            size = CGSize(width: size.height, height: size.width)
        }
        return BorderRenderer.outputSize(for: layers, inputSize: size)
    }

    private func resetOriginalState() {
        originalLoadTask?.cancel()
        originalLoadGeneration &+= 1
        originalLoadTask = nil
        originalPhotoID = nil
        originalRotation = nil
        originalImage = nil
        originalError = nil
        isOriginalLoading = false
    }
}
