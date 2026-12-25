import XCTest
import CoreGraphics
import FramerCore
@testable import FramerMobile

@MainActor
final class PreviewUXTests: XCTestCase {
    func test_comparisonPressRestoresPreviousModeWhenReleasedDuringPan() {
        var state = PreviewArea.ComparisonPressState()

        XCTAssertEqual(
            state.update(isPressing: true, isDragging: false, currentMode: false),
            true
        )
        XCTAssertEqual(
            state.update(isPressing: false, isDragging: true, currentMode: true),
            false
        )

        XCTAssertEqual(
            state.update(isPressing: true, isDragging: false, currentMode: true),
            true
        )
        XCTAssertEqual(
            state.update(isPressing: false, isDragging: false, currentMode: true),
            true
        )
    }

    func test_comparisonPressDoesNotOverrideExplicitSelectionOrStartDuringPan() {
        var state = PreviewArea.ComparisonPressState()

        XCTAssertNil(state.update(isPressing: true, isDragging: true, currentMode: false))
        XCTAssertEqual(state.select(false), false)
        XCTAssertNil(state.update(isPressing: false, isDragging: false, currentMode: false))

        XCTAssertEqual(
            state.update(isPressing: true, isDragging: false, currentMode: false),
            true
        )
        XCTAssertEqual(state.select(false), false)
        XCTAssertNil(state.update(isPressing: false, isDragging: false, currentMode: false))
    }

    func test_editDuringHoldFromBeforeDoesNotRestoreStaleBefore() {
        var state = PreviewArea.ComparisonPressState()

        // Before is selected; the user holds, then an edit resets it to After.
        XCTAssertEqual(state.update(isPressing: true, isDragging: false, currentMode: true), true)
        state.observe(showingOriginal: false)

        XCTAssertNil(state.update(isPressing: false, isDragging: false, currentMode: false))
    }

    func test_holdStillRestoresWhenNothingResetsComparisonDuringIt() {
        var state = PreviewArea.ComparisonPressState()

        XCTAssertEqual(state.update(isPressing: true, isDragging: false, currentMode: false), true)
        state.observe(showingOriginal: true)
        XCTAssertEqual(state.update(isPressing: false, isDragging: false, currentMode: true), false)

        // Observing with no hold in progress changes nothing.
        state.observe(showingOriginal: false)
        XCTAssertNil(state.update(isPressing: false, isDragging: false, currentMode: false))
    }

    func test_beforeReturnsToEditedOnlyForEditsThatChangeThePicture() {
        let base = ProcessingConfig(layers: [.border(BorderLayerParams())])

        var encodingOnly = base
        encodingOnly.outputFormat = .png
        encodingOnly.noMetadata = true
        encodingOnly.jpegOptimization = AdaptiveJPEGLayerParams(mode: .compact)
        XCTAssertFalse(PreviewComparison.isVisualChange(from: base, to: encodingOnly))
        XCTAssertFalse(PreviewComparison.isVisualChange(from: base, to: base))

        var edited = base
        edited.layers = [.border(BorderLayerParams(thickness: .pixels(40)))]
        XCTAssertTrue(PreviewComparison.isVisualChange(from: base, to: edited))

        var presetApplied = encodingOnly
        presetApplied.layers = []
        XCTAssertTrue(PreviewComparison.isVisualChange(from: base, to: presetApplied))
    }

    func test_exportSizeFollowsOrientationRotationAndLayerStack() {
        let layers: [CompositionLayer] = [
            .border(BorderLayerParams(thickness: .pixels(20))),
            .padding(PaddingLayerParams(thickness: 100))
        ]
        let source = CGSize(width: 6000, height: 4000)

        XCTAssertEqual(
            PreviewViewModel.exportSize(sourcePixels: source, exifOrientation: 1, rotation: 0, layers: layers),
            CGSize(width: 6240, height: 4240)
        )
        // EXIF 6 (portrait capture) and a 90° user rotation each swap the sides.
        XCTAssertEqual(
            PreviewViewModel.exportSize(sourcePixels: source, exifOrientation: 6, rotation: 0, layers: layers),
            CGSize(width: 4240, height: 6240)
        )
        XCTAssertEqual(
            PreviewViewModel.exportSize(sourcePixels: source, exifOrientation: 1, rotation: 270, layers: layers),
            CGSize(width: 4240, height: 6240)
        )
        XCTAssertEqual(
            PreviewViewModel.exportSize(sourcePixels: source, exifOrientation: 6, rotation: 90, layers: layers),
            CGSize(width: 6240, height: 4240)
        )
        XCTAssertEqual(
            PreviewViewModel.exportSize(
                sourcePixels: source, exifOrientation: 1, rotation: 0,
                layers: [.canvas(CanvasLayerParams(width: 1080, height: 1350))]
            ),
            CGSize(width: 1080, height: 1350)
        )
    }

    func test_exportSizeIsUnknownForLegacyConfigsAndMissingFiles() {
        let missing = URL(fileURLWithPath: "/tmp/does-not-exist-\(UUID().uuidString).jpg")

        XCTAssertNil(PreviewViewModel.exportSize(for: missing, config: .default, rotation: 0))
        XCTAssertNil(PreviewViewModel.exportSize(
            for: missing, config: ProcessingConfig(layers: []), rotation: 0
        ))
    }

    func test_requestStateClearsDifferentPhotoButRetainsSamePhotoPreview() async throws {
        let renderer = ControlledMobileUXRenderer()
        let viewModel = PreviewViewModel(renderer: { url, config, rotation in
            try await renderer.render(url: url, config: config, rotation: rotation)
        })
        let first = PhotoItem(url: URL(fileURLWithPath: "/tmp/mobile-first.jpg"))
        let second = PhotoItem(url: URL(fileURLWithPath: "/tmp/mobile-second.jpg"))

        let firstTask = try XCTUnwrap(viewModel.updatePreview(for: first, config: .default))
        XCTAssertTrue(viewModel.isLoading)
        await renderer.waitUntilStarted(requestCount: 1)
        await renderer.finish(request: 0, result: .success(Self.image(width: 4, height: 3)))
        await firstTask.value

        let samePhotoTask = try XCTUnwrap(viewModel.updatePreview(for: first, config: .default))
        XCTAssertNotNil(viewModel.previewImage)
        XCTAssertTrue(viewModel.isLoading)

        let differentPhotoTask = try XCTUnwrap(viewModel.updatePreview(for: second, config: .default))
        XCTAssertNil(viewModel.previewImage)
        XCTAssertNil(viewModel.exportSize)
        XCTAssertTrue(viewModel.isLoading)

        XCTAssertNil(viewModel.updatePreview(for: nil, config: .default))
        await samePhotoTask.value
        await differentPhotoTask.value
    }

    func test_editsDuringARenderPublishItThenRenderOnlyTheNewestConfig() async throws {
        let renderer = ControlledMobileUXRenderer()
        let viewModel = PreviewViewModel(
            renderer: { url, config, rotation in
                try await renderer.render(url: url, config: config, rotation: rotation)
            }
        )
        let item = PhotoItem(url: URL(fileURLWithPath: "/tmp/live.jpg"))
        func config(_ thickness: Int) -> ProcessingConfig {
            ProcessingConfig(layers: [.padding(PaddingLayerParams(thickness: thickness))])
        }

        let task = try XCTUnwrap(viewModel.updatePreview(for: item, config: config(1)))
        await renderer.waitUntilStarted(requestCount: 1)
        // A slider drag while the first render is still running.
        for thickness in 2...9 { viewModel.updatePreview(for: item, config: config(thickness)) }

        await renderer.finish(request: 0, result: .success(Self.image(width: 4, height: 3)))
        await renderer.waitUntilStarted(requestCount: 2)
        XCTAssertEqual(viewModel.previewImage?.cgImage?.width, 4, "published mid-drag, not discarded")
        XCTAssertTrue(viewModel.isLoading)

        await renderer.finish(request: 1, result: .success(Self.image(width: 6, height: 3)))
        await task.value
        XCTAssertEqual(viewModel.previewImage?.cgImage?.width, 6)
        XCTAssertFalse(viewModel.isLoading)
        let rendered = await renderer.thicknesses
        XCTAssertEqual(rendered, [1, 9], "intermediate values are skipped")
    }

    func test_originalLoaderUsesRotationAndRejectsStaleABACompletion() async throws {
        let loader = ControlledMobileOriginalLoader()
        let viewModel = PreviewViewModel(
            renderer: { _, _, _ in Self.image(width: 1, height: 1) },
            originalLoader: { url, rotation in
                try await loader.load(url: url, rotation: rotation)
            }
        )
        var item = PhotoItem(url: URL(fileURLWithPath: "/tmp/mobile-original.jpg"))

        let firstTask = try XCTUnwrap(viewModel.loadOriginalIfNeeded(for: item))
        await loader.waitUntilStarted(requestCount: 1)
        item.rotation = 90
        let secondTask = try XCTUnwrap(viewModel.loadOriginalIfNeeded(for: item))
        await loader.waitUntilStarted(requestCount: 2)
        item.rotation = 0
        let thirdTask = try XCTUnwrap(viewModel.loadOriginalIfNeeded(for: item))
        await loader.waitUntilStarted(requestCount: 3)
        let rotations = await loader.rotations
        XCTAssertEqual(rotations, [0, 90, 0])

        await loader.finish(request: 0, result: .success(Self.image(width: 7, height: 1)))
        await firstTask.value
        XCTAssertNil(viewModel.originalImage)
        XCTAssertTrue(viewModel.isOriginalLoading)

        await loader.finish(request: 1, result: .failure(MobileUXTestError.failed))
        await secondTask.value
        XCTAssertNil(viewModel.originalError)

        await loader.finish(request: 2, result: .success(Self.image(width: 3, height: 2)))
        await thirdTask.value
        XCTAssertEqual(viewModel.originalImage?.size, CGSize(width: 3, height: 2))
        XCTAssertFalse(viewModel.isOriginalLoading)
        XCTAssertNil(viewModel.originalError)
    }

    func test_previewAndOriginalFailuresCanBeRetried() async throws {
        let renderer = ControlledMobileUXRenderer()
        let loader = ControlledMobileOriginalLoader()
        let viewModel = PreviewViewModel(
            renderer: { url, config, rotation in
                try await renderer.render(url: url, config: config, rotation: rotation)
            },
            originalLoader: { url, rotation in
                try await loader.load(url: url, rotation: rotation)
            },
            exportSizer: { _, _, _ in CGSize(width: 5, height: 4) }
        )
        let item = PhotoItem(url: URL(fileURLWithPath: "/tmp/mobile-retry.jpg"))

        let failedPreviewTask = try XCTUnwrap(viewModel.updatePreview(for: item, config: .default))
        await renderer.waitUntilStarted(requestCount: 1)
        await renderer.finish(request: 0, result: .failure(MobileUXTestError.failed))
        await failedPreviewTask.value
        XCTAssertNotNil(viewModel.error)

        let retryPreviewTask = try XCTUnwrap(viewModel.updatePreview(for: item, config: .default))
        XCTAssertNil(viewModel.error)
        await renderer.waitUntilStarted(requestCount: 2)
        await renderer.finish(request: 1, result: .success(Self.image(width: 5, height: 4)))
        await retryPreviewTask.value
        XCTAssertEqual(viewModel.exportSize, CGSize(width: 5, height: 4))

        let failedOriginalTask = try XCTUnwrap(viewModel.loadOriginalIfNeeded(for: item))
        await loader.waitUntilStarted(requestCount: 1)
        await loader.finish(request: 0, result: .failure(MobileUXTestError.failed))
        await failedOriginalTask.value
        XCTAssertNotNil(viewModel.originalError)

        let retryOriginalTask = try XCTUnwrap(viewModel.loadOriginalIfNeeded(for: item))
        XCTAssertNil(viewModel.originalError)
        XCTAssertTrue(viewModel.isOriginalLoading)
        await loader.waitUntilStarted(requestCount: 2)
        await loader.finish(request: 1, result: .success(Self.image(width: 2, height: 3)))
        await retryOriginalTask.value
        XCTAssertEqual(viewModel.originalImage?.size, CGSize(width: 2, height: 3))
        XCTAssertFalse(viewModel.isOriginalLoading)
    }

    private nonisolated static func image(width: Int, height: Int) -> CGImage {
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

private enum MobileUXTestError: Error {
    case failed
}

private actor ControlledMobileUXRenderer {
    private var continuations: [Int: CheckedContinuation<CGImage, Error>] = [:]
    private var startedCount = 0
    private(set) var thicknesses: [Int] = []
    private var startWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func render(url: URL, config: ProcessingConfig, rotation: Int) async throws -> CGImage {
        _ = url
        if case .padding(let params)? = config.layers?.first { thicknesses.append(params.thickness) }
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

private actor ControlledMobileOriginalLoader {
    private var continuations: [Int: CheckedContinuation<CGImage, Error>] = [:]
    private var startedCount = 0
    private var startWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private(set) var rotations: [Int] = []

    func load(url: URL, rotation: Int) async throws -> CGImage {
        _ = url
        rotations.append(rotation)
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
