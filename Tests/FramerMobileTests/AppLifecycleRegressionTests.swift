import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import FramerCore
@testable import FramerMobile

@MainActor
final class AppLifecycleRegressionTests: XCTestCase {
    private var scratch: [URL] = []

    override func tearDown() {
        for url in scratch { try? FileManager.default.removeItem(at: url) }
        scratch = []
        super.tearDown()
    }

    // MARK: - Default layer stack

    func test_newSessionStartsWithTheExplicitStackTheLayersTabShows() throws {
        let state = AppState()
        let layers = try XCTUnwrap(state.currentConfig.layers, "the editor must not start on the legacy path")

        XCTAssertEqual(layers.count, 2)
        guard case .border(let border) = layers[0], case .padding(let padding) = layers[1] else {
            return XCTFail("expected border then padding, got \(layers)")
        }
        XCTAssertEqual(border.thickness, .pixels(20))
        XCTAssertEqual(border.color, .white)
        XCTAssertEqual(padding.thickness, 150)
        XCTAssertEqual(padding.fill, .color(.white))
        XCTAssertFalse(layers.contains { if case .caption = $0 { return true } else { return false } })

        // What the tab shows is exactly what renders, with stable identity.
        XCTAssertEqual(state.editorLayers, layers)
        XCTAssertEqual(state.editorLayers.map(\.id), layers.map(\.id))
    }

    func test_firstEditChangesOnlyTheTouchedSetting() throws {
        let state = AppState()
        let before = state.currentConfig

        var layers = state.editorLayers
        guard case .padding(var padding) = layers[1] else { return XCTFail("expected padding") }
        padding.thickness = 40
        layers[1] = .padding(padding)
        state.editorLayers = layers

        var expected = before
        expected.layers?[1] = .padding(padding)
        XCTAssertEqual(state.currentConfig, expected)
        XCTAssertEqual(state.editorLayers.count, 2, "editing must not materialize extra layers")
        XCTAssertEqual(state.editorLayers[0], before.layers?[0])
    }

    func test_initialStackRendersLikeTheLegacyDefault() async throws {
        let source = try makeSourcePNG()

        let legacy = try await renderedPixels(.default, source: source)
        let layered = try await renderedPixels(AppState().currentConfig, source: source)

        XCTAssertEqual(layered.width, legacy.width)
        XCTAssertEqual(layered.height, legacy.height)
        XCTAssertEqual(layered.bytes, legacy.bytes)
    }

    // MARK: - Legacy presets

    func test_legacyPresetIsConvertedOnceOnApplyAndRendersIdentically() async throws {
        var legacy = ProcessingConfig.default
        legacy.borderThickness = .pixels(35)
        legacy.borderColor = .black
        legacy.padding = 60
        XCTAssertNil(legacy.layers)
        let preset = Preset(name: "Legacy", config: legacy)
        let state = AppState()

        state.applyPreset(preset)

        let layers = try XCTUnwrap(state.currentConfig.layers)
        XCTAssertEqual(layers.count, 2)
        XCTAssertEqual(state.editorLayers, layers)
        XCTAssertEqual(state.appliedPresetConfig, state.currentConfig)
        XCTAssertEqual(state.activePresetName, "Legacy")
        XCTAssertFalse(state.isPresetModified)

        let source = try makeSourcePNG()
        let before = try await renderedPixels(legacy, source: source)
        let after = try await renderedPixels(state.currentConfig, source: source)
        XCTAssertEqual(after.width, before.width)
        XCTAssertEqual(after.height, before.height)
        XCTAssertEqual(after.bytes, before.bytes)

        // The first edit afterwards touches only that setting.
        let applied = state.currentConfig
        state.editorLayers[0].isEnabled.toggle()
        XCTAssertTrue(state.isPresetModified)
        XCTAssertEqual(state.editorLayers.count, 2)
        XCTAssertEqual(state.editorLayers[1], applied.layers?[1])
    }

    func test_legacyDominantBackgroundConvertsToDominantPadding() async throws {
        var legacy = ProcessingConfig.default
        legacy.backgroundMode = .dominant
        let converted = EditorConfigDefaults.editable(legacy)

        guard case .padding(let padding)? = converted.layers?.last else { return XCTFail("expected padding") }
        XCTAssertEqual(padding.fill, .dominantColor())

        let source = try makeSourcePNG()
        let before = try await renderedPixels(legacy, source: source)
        let after = try await renderedPixels(converted, source: source)
        XCTAssertEqual(after.bytes, before.bytes)
    }

    func test_presetsThatAlreadyHaveLayersAreAppliedUnchanged() {
        var config = ProcessingConfig.default
        config.layers = [.caption(CaptionLayerParams())]
        let state = AppState()

        state.applyPreset(Preset(name: "Captioned", config: config))

        XCTAssertEqual(state.currentConfig, config)
        XCTAssertEqual(state.editorLayers, config.layers)
    }

    func test_legacyInstagramFrameKeepsRenderingThroughTheLegacyPath() {
        var config = ProcessingConfig.default
        config.borderStyle = .instagram
        let state = AppState()

        state.applyPreset(Preset(name: "Instagram", config: config))

        // No exact layer equivalent exists, so it is not approximated.
        XCTAssertEqual(state.currentConfig, config)
        XCTAssertNil(state.currentConfig.layers)
        XCTAssertTrue(state.editorLayers.isEmpty)
        XCTAssertTrue(state.usesLegacyFrame)

        // Adding a layer would silently drop the frame, so edits are refused.
        state.editorLayers = [.caption(CaptionLayerParams())]
        XCTAssertEqual(state.currentConfig, config)
        XCTAssertNil(state.currentConfig.layers)

        // Applying a layered preset leaves the legacy frame and unlocks layers.
        state.applyPreset(Preset(name: "Normal", config: .default))
        XCTAssertFalse(state.usesLegacyFrame)
        state.editorLayers.append(.caption(CaptionLayerParams()))
        XCTAssertEqual(state.editorLayers.count, 3)
    }

    func test_addingPhotosSelectsTheFirstNewOne() {
        let state = AppState()
        let first = PhotoItem(url: URL(fileURLWithPath: "/tmp/a.jpg"))
        let second = PhotoItem(url: URL(fileURLWithPath: "/tmp/b.jpg"))
        let third = PhotoItem(url: URL(fileURLWithPath: "/tmp/c.jpg"))

        state.addPhotos([])
        XCTAssertEqual(state.selectedIndex, 0)

        state.addPhotos([first])
        XCTAssertEqual(state.selectedPhoto?.id, first.id)

        state.addPhotos([second, third])
        XCTAssertEqual(state.library.map(\.id), [first.id, second.id, third.id])
        XCTAssertEqual(state.selectedPhoto?.id, second.id, "lands on the first photo just added")
    }

    func test_applyingAPresetReturnsFromBeforeToTheEditedImage() {
        let state = AppState()
        state.showingOriginal = true

        state.applyPreset(Preset(name: "Any", config: .default))

        XCTAssertFalse(state.showingOriginal)
    }

    func test_applyingAPresetNeverTurnsOffStripMetadata() {
        let state = AppState()
        state.currentConfig.noMetadata = true

        state.applyPreset(Preset(name: "Keeps metadata", config: .default))

        XCTAssertTrue(state.currentConfig.noMetadata)
    }

    // MARK: - Helpers

    private func makeSourcePNG() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppLifecycleRegressionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        scratch.append(folder)
        let width = 120, height = 80
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        for y in 0..<height {
            context.setFillColor(CGColor(red: CGFloat(y) / CGFloat(height), green: 0.4, blue: 0.7, alpha: 1))
            context.fill(CGRect(x: 0, y: y, width: width, height: 1))
        }
        let image = try XCTUnwrap(context.makeImage())
        let url = folder.appendingPathComponent("source.png")
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    /// Full-resolution export of `source`, decoded to RGBA bytes.
    private func renderedPixels(
        _ config: ProcessingConfig,
        source: URL
    ) async throws -> (width: Int, height: Int, bytes: [UInt8]) {
        var config = config
        config.outputFormat = .png
        let output = source.deletingLastPathComponent().appendingPathComponent("\(UUID().uuidString).png")
        try await FrameProcessor().process(input: source, output: output, config: config)

        let imageSource = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(imageSource, 0, nil))
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        XCTAssertTrue(drawn)
        return (image.width, image.height, bytes)
    }

    // MARK: - Lifecycle

    func test_presetRenderKeyTracksPhotoRotationAndPresetConfiguration() {
        let photoID = UUID()
        let presetID = UUID()
        let original = Preset(id: presetID, name: "Preset", config: .default)
        var changedConfig = ProcessingConfig.default
        changedConfig.outputFormat = .png
        let changed = Preset(id: presetID, name: "Preset", config: changedConfig)

        let baseline = MobilePresetPreviewRenderKey(
            photoID: photoID,
            photoRotation: 0,
            presets: [original]
        )

        XCTAssertNotEqual(
            baseline,
            MobilePresetPreviewRenderKey(photoID: UUID(), photoRotation: 0, presets: [original])
        )
        XCTAssertNotEqual(
            baseline,
            MobilePresetPreviewRenderKey(photoID: photoID, photoRotation: 90, presets: [original])
        )
        XCTAssertNotEqual(
            baseline,
            MobilePresetPreviewRenderKey(photoID: photoID, photoRotation: 0, presets: [changed])
        )
    }

    func test_stalePresetBatchCannotWriteAfterReplacement() async throws {
        let renderer = ControlledPresetRenderer()
        let cache = PresetPreviewCache(
            debounce: nil,
            renderer: { url, rotation, preset, maxDimension in
                try await renderer.render(
                    url: url,
                    rotation: rotation,
                    preset: preset,
                    maxDimension: maxDimension
                )
            }
        )
        let photo = PhotoItem(url: URL(fileURLWithPath: "/tmp/photo.jpg"))
        let presetID = UUID()
        let oldPreset = Preset(id: presetID, name: "Preset", config: .default)
        var replacementConfig = ProcessingConfig.default
        replacementConfig.outputFormat = .png
        let newPreset = Preset(id: presetID, name: "Preset", config: replacementConfig)

        let oldTask = cache.regenerate(for: photo, presets: [oldPreset])
        await renderer.waitUntilStarted(requestCount: 1)
        let newTask = cache.regenerate(for: photo, presets: [newPreset])
        await renderer.waitUntilStarted(requestCount: 2)

        await renderer.finish(request: 1, image: Self.image(width: 2, height: 2))
        await newTask.value
        await renderer.finish(request: 0, image: Self.image(width: 1, height: 1))
        await oldTask.value

        XCTAssertEqual(cache.previews[presetID]?.cgImage?.width, 2)
    }

    func test_replacingPresetBatchCancelsInFlightRenderer() async {
        let replacementImage = Self.image(width: 2, height: 2)
        let renderer = CancellationAwarePresetRenderer(replacementImage: replacementImage)
        let cache = PresetPreviewCache(
            debounce: nil,
            renderer: { url, rotation, preset, maxDimension in
                try await renderer.render(
                    url: url,
                    rotation: rotation,
                    preset: preset,
                    maxDimension: maxDimension
                )
            }
        )
        let photo = PhotoItem(url: URL(fileURLWithPath: "/tmp/photo.jpg"))
        let oldPreset = Preset(name: "Old", config: .default)
        let newPreset = Preset(name: "New", config: .default)

        let oldTask = cache.regenerate(for: photo, presets: [oldPreset])
        await renderer.waitUntilOldRenderStarted()
        let newTask = cache.regenerate(for: photo, presets: [newPreset])
        await renderer.releaseOldRender()
        await oldTask.value
        await newTask.value

        let oldRenderWasCancelled = await renderer.oldRenderWasCancelled
        XCTAssertTrue(oldRenderWasCancelled)
        XCTAssertEqual(cache.previews[newPreset.id]?.cgImage?.width, 2)
    }

    func test_stalePhotoImportCleansFilesWithoutClearingNewImportState() async throws {
        let firstGate = ControlledImportOperation()
        let secondGate = ControlledImportOperation()
        let coordinator = PhotoImportCoordinator()
        let staleURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try Data([1]).write(to: staleURL)
        var completions: [[PhotoItem]] = []
        var clearCount = 0

        let firstTask = coordinator.start(
            operation: { await firstGate.result() },
            onComplete: { completions.append($0) },
            clearSelection: { clearCount += 1 }
        )
        await firstGate.waitUntilStarted()

        let secondTask = coordinator.start(
            operation: { await secondGate.result() },
            onComplete: { completions.append($0) },
            clearSelection: { clearCount += 1 }
        )
        await secondGate.waitUntilStarted()
        await firstGate.finish(PhotoImportResult(items: [], temporaryURLs: [staleURL]))
        await firstTask.value

        XCTAssertTrue(coordinator.isLoading)
        XCTAssertEqual(clearCount, 0)
        XCTAssertTrue(completions.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staleURL.path))

        let imported = PhotoItem(url: URL(fileURLWithPath: "/tmp/new.jpg"))
        await secondGate.finish(PhotoImportResult(items: [imported], temporaryURLs: []))
        await secondTask.value

        XCTAssertFalse(coordinator.isLoading)
        XCTAssertEqual(clearCount, 1)
        XCTAssertEqual(completions.flatMap { $0 }.map(\.id), [imported.id])
    }

    func test_staleMobilePreviewCannotClearOrOverwriteNewerRender() async throws {
        let renderer = ControlledPreviewRenderer()
        let viewModel = PreviewViewModel(renderer: { url, config, rotation in
            try await renderer.render(url: url, config: config, rotation: rotation)
        }, exportSizer: { _, _, _ in CGSize(width: 3, height: 2) })
        let sharedURL = URL(fileURLWithPath: "/tmp/shared.jpg")
        let first = PhotoItem(url: sharedURL)
        var second = PhotoItem(url: sharedURL)
        second.rotation = 90

        let firstTask = try XCTUnwrap(viewModel.updatePreview(for: first, config: .default))
        await renderer.waitUntilStarted(requestCount: 1)
        let secondTask = try XCTUnwrap(viewModel.updatePreview(for: second, config: .default))
        await renderer.waitUntilStarted(requestCount: 2)

        await renderer.finish(request: 0, result: .failure(TestError.stale))
        await firstTask.value
        XCTAssertTrue(viewModel.isLoading)
        XCTAssertNil(viewModel.error)

        await renderer.finish(request: 1, result: .success(Self.image(width: 3, height: 2)))
        await secondTask.value
        XCTAssertFalse(viewModel.isLoading)
        XCTAssertNil(viewModel.error)
        XCTAssertEqual(viewModel.exportSize, CGSize(width: 3, height: 2))
    }

    func test_nilSelectionInvalidatesMobilePreviewRender() async throws {
        let renderer = ControlledPreviewRenderer()
        let viewModel = PreviewViewModel(renderer: { url, config, rotation in
            try await renderer.render(url: url, config: config, rotation: rotation)
        })
        let item = PhotoItem(url: URL(fileURLWithPath: "/tmp/first.jpg"))

        let renderTask = try XCTUnwrap(viewModel.updatePreview(for: item, config: .default))
        await renderer.waitUntilStarted(requestCount: 1)
        XCTAssertNil(viewModel.updatePreview(for: nil, config: .default))
        await renderer.finish(request: 0, result: .success(Self.image(width: 4, height: 4)))
        await renderTask.value

        XCTAssertNil(viewModel.previewImage)
        XCTAssertNil(viewModel.exportSize)
        XCTAssertFalse(viewModel.isLoading)
    }

    private static func image(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return context.makeImage()!
    }
}

private enum TestError: Error {
    case stale
}

private actor ControlledPreviewRenderer {
    private var continuations: [Int: CheckedContinuation<CGImage, Error>] = [:]
    private var startedCount = 0
    private var startWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func render(url: URL, config: ProcessingConfig, rotation: Int) async throws -> CGImage {
        _ = config
        _ = rotation
        return try await withCheckedThrowingContinuation { continuation in
            continuations[startedCount] = continuation
            startedCount += 1
            resumeStartWaiters()
        }
    }

    func waitUntilStarted(requestCount: Int) async {
        guard startedCount < requestCount else { return }
        await withCheckedContinuation { continuation in
            startWaiters.append((requestCount, continuation))
        }
    }

    func finish(request: Int, result: Result<CGImage, Error>) {
        continuations.removeValue(forKey: request)?.resume(with: result)
    }

    private func resumeStartWaiters() {
        let ready = startWaiters.filter { startedCount >= $0.count }
        startWaiters.removeAll { startedCount >= $0.count }
        ready.forEach { $0.continuation.resume() }
    }
}

private actor ControlledPresetRenderer {
    private var continuations: [Int: CheckedContinuation<CGImage, Error>] = [:]
    private var startedCount = 0
    private var startWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func render(
        url: URL,
        rotation: Int,
        preset: Preset,
        maxDimension: Int
    ) async throws -> CGImage {
        _ = url
        _ = rotation
        _ = maxDimension
        return try await withCheckedThrowingContinuation { continuation in
            continuations[startedCount] = continuation
            startedCount += 1
            resumeStartWaiters()
        }
    }

    func waitUntilStarted(requestCount: Int) async {
        guard startedCount < requestCount else { return }
        await withCheckedContinuation { continuation in
            startWaiters.append((requestCount, continuation))
        }
    }

    func finish(request: Int, image: CGImage) {
        continuations.removeValue(forKey: request)?.resume(returning: image)
    }

    private func resumeStartWaiters() {
        let ready = startWaiters.filter { startedCount >= $0.count }
        startWaiters.removeAll { startedCount >= $0.count }
        ready.forEach { $0.continuation.resume() }
    }
}

private actor CancellationAwarePresetRenderer {
    let replacementImage: CGImage
    private(set) var oldRenderWasCancelled = false
    private var oldRenderStarted = false
    private var startWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseContinuation: CheckedContinuation<Void, Never>?

    init(replacementImage: CGImage) {
        self.replacementImage = replacementImage
    }

    func render(
        url: URL,
        rotation: Int,
        preset: Preset,
        maxDimension: Int
    ) async throws -> CGImage {
        _ = url
        _ = rotation
        _ = maxDimension
        guard preset.name == "Old" else { return replacementImage }

        oldRenderStarted = true
        startWaiters.forEach { $0.resume() }
        startWaiters.removeAll()
        await withCheckedContinuation { releaseContinuation = $0 }
        oldRenderWasCancelled = Task.isCancelled
        return replacementImage
    }

    func waitUntilOldRenderStarted() async {
        guard !oldRenderStarted else { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func releaseOldRender() {
        releaseContinuation?.resume()
        releaseContinuation = nil
    }
}

private actor ControlledImportOperation {
    private var continuation: CheckedContinuation<PhotoImportResult, Never>?
    private var started = false
    private var startWaiters: [CheckedContinuation<Void, Never>] = []

    func result() async -> PhotoImportResult {
        started = true
        startWaiters.forEach { $0.resume() }
        startWaiters.removeAll()
        return await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilStarted() async {
        guard !started else { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func finish(_ result: PhotoImportResult) {
        continuation?.resume(returning: result)
        continuation = nil
    }
}
