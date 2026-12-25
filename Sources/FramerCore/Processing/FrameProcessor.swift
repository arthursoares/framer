import Foundation
import CoreGraphics
import ImageIO

/// Orchestrates the full image processing pipeline.
/// Runs on a background actor to keep the main thread free.
public actor FrameProcessor {
    public static let presetThumbnailMaxDimension = 320

    /// - Parameter cachesPreviewSource: Keeps the last previewed photo decoded
    ///   in memory, so live edits to one photo don't decode the file for every
    ///   render. That is a full-resolution bitmap: turn it on only for the
    ///   processor behind the interactive preview.
    public init(cachesPreviewSource: Bool = false) {
        self.cachesPreviewSource = cachesPreviewSource
    }

    private struct PreviewSourceKey: Equatable {
        let url: URL
        let rotation: Int
        let modified: Date?
    }

    private let cachesPreviewSource: Bool
    private var previewSource: (key: PreviewSourceKey, image: CGImage)?
    private var exifCache: [URL: ExifData] = [:]
    private let maxExifCacheEntries = 256

    // MARK: - Preview (downscaled, no disk I/O)

    public func previewCGImage(
        for url: URL,
        config: ProcessingConfig,
        rotation: Int = 0,
        maxDimension: Int? = nil
    ) throws -> sending CGImage {
        let rotated = try previewSourceImage(for: url, rotation: rotation)
        try Task.checkCancellation()
        let computedMax = previewMaxDimension(for: config, imageWidth: rotated.width, imageHeight: rotated.height)
        let previewMax: Int
        if let maxDimension {
            previewMax = max(64, min(3000, maxDimension))
        } else {
            previewMax = computedMax
        }
        // Only ENABLED GPU effects force the full-resolution preview path; a
        // hidden effect renders nothing, so it must not change how the rest of
        // the stack is previewed.
        let containsGPUEffect = config.layers?.contains { layer in
            if case .gpuEffect = layer { return layer.isEnabled }
            return false
        } ?? false

        // Choose the working image from the EXPORT OUTPUT size, not the source
        // size. Every layer is linear in geometry once the source and the
        // absolute-pixel layer params are scaled by the same factor `s`, so the
        // preview is exactly export × s. Picking s so the export output's long
        // side lands on `previewMax` gives a preview whose pixel size is
        // min(previewMax, export size) — not a source-sized image that a
        // canvas/resize layer then shrinks to a handful of pixels.
        //
        // A resize layer is a geometry reset (its output size does not depend
        // on the input's scale), so stacks containing one use two scales: the
        // layers before it are bounded by the preview budget, the resize and
        // everything after it by the export size. See
        // `BorderRenderer.PreviewScalePlan` (canvas is deliberately not a reset).
        //
        //   - GPU-effect stacks stay full-resolution (s = 1) and downscale at
        //     the end, because bucket shaders are resolution-dependent.
        //   - Legacy configs without `layers` keep the source-sized downscale;
        //     that path has no geometryScale support.
        let cgImage: CGImage
        var scalePlan: BorderRenderer.PreviewScalePlan?
        if containsGPUEffect {
            cgImage = rotated
        } else if let layers = config.layers {
            let plan = BorderRenderer.previewScalePlan(
                for: layers,
                inputSize: CGSize(width: rotated.width, height: rotated.height),
                previewMax: previewMax
            )
            scalePlan = plan
            cgImage = plan.preScale < 1 ? downscale(rotated, scale: plan.preScale) : rotated
        } else {
            cgImage = downscale(rotated, maxDimension: previewMax)
        }
        try Task.checkCancellation()
        let exif = exifData(for: url)

        // Scale-sensitive layers (GPU effects, Dither, LUT, ShaderRenderer)
        // interpret `previewBaseDimension` as "the resolution this stack was
        // tuned at" and scale their pattern/cell sizes by
        // currentDimension / base. The canonical tuning base is `computedMax`
        // — the size the main canvas preview renders at natively.
        //
        //   - `.gpuEffect` stacks keep the working image at full resolution,
        //     so they ALWAYS need the base passed explicitly or patterns
        //     sample at full-pixel rate (WYSIWYG mismatch vs. export).
        //   - When the caller requests a different size than the canvas
        //     base (preset thumbnails at 320), the base must still be
        //     `computedMax`, not the requested size — otherwise effect
        //     proportions in the thumbnail don't match the canvas (the
        //     reported "thumbnail doesn't match the screen" bug: passing
        //     `previewMax` here scaled GPU-effect cells by full/320 instead
        //     of full/computedMax, and nil made CPU patterns render
        //     native-pixel on a 320px image).
        //
        // Layers carry absolute-pixel sizes (padding, pixel borders, canvas,
        // resize, caption font/offsets) authored against the full-resolution
        // photo that export renders. When the working image was downscaled
        // above, shrink those sizes by the same factor so frame proportions
        // match the export. The GPU-effect path renders at full resolution
        // and downscales at the end, so it is already proportional (scale 1).
        let preScale = Self.geometryScale(working: cgImage, original: rotated)
        // Layers from the first resize onward run at the plan's post scale;
        // without a resize there is a single scale (the measured one).
        let resetIndex = scalePlan?.resetIndex
        let postScale = resetIndex != nil ? (scalePlan?.postScale ?? preScale) : preScale

        // When a layer runs at full scale (small export output, e.g. a 1080×1350
        // canvas from a 6000px photo) it renders at export resolution, so
        // scale-sensitive layers must see the same base export gives them;
        // `nil` would sample them at native-pixel rate on a full-size image.
        let canvasBase = computedMax
        func layerScaling(at index: Int) -> (geometryScale: Double, previewBase: Int?) {
            let scale = (resetIndex.map { index >= $0 } ?? false) ? postScale : preScale
            let base: Int? = (containsGPUEffect || previewMax != computedMax || scale == 1) ? canvasBase : nil
            return (scale, base)
        }

        let borderResult: BorderResult
        if let layers = config.layers {
            borderResult = try applyConfiguredLayers(
                layers,
                to: cgImage,
                sourceImage: cgImage,
                exif: exif,
                previewBaseDimension: nil,
                layerScaling: layerScaling(at:),
                sourceIdentity: url.lastPathComponent
            )
        } else {
            borderResult = try BorderRenderer.applyBorder(to: cgImage, config: config, style: config.borderStyle)
        }

        if containsGPUEffect {
            return downscale(borderResult.image, maxDimension: previewMax)
        }

        return borderResult.image
    }

    public func presetThumbnailCGImage(
        for url: URL,
        config: ProcessingConfig,
        rotation: Int = 0
    ) throws -> sending CGImage {
        try previewCGImage(
            for: url,
            config: config,
            rotation: rotation,
            maxDimension: Self.presetThumbnailMaxDimension
        )
    }

    // MARK: - Full Export

    public func process(input: URL, output: URL, config: ProcessingConfig, rotation: Int = 0) throws {
        let cgImage = applyRotation(try loadImage(from: input), degrees: rotation)
        let exif = exifData(for: input)

        // Compute the preview base dimension so DitherRenderer can match pixel scale
        let previewBase = previewMaxDimension(for: config, imageWidth: cgImage.width, imageHeight: cgImage.height)

        let borderResult: BorderResult
        if let layers = config.layers {
            borderResult = try applyConfiguredLayers(
                layers,
                to: cgImage,
                sourceImage: cgImage,
                exif: exif,
                previewBaseDimension: previewBase,
                sourceIdentity: input.lastPathComponent
            )
        } else {
            borderResult = try BorderRenderer.applyBorder(to: cgImage, config: config, style: config.borderStyle)
        }

        try MetadataWriter.encode(
            borderResult.image,
            to: output,
            format: config.outputFormat,
            sourceURL: input,
            borderStyle: config.borderStyle,
            preserveMetadata: !config.noMetadata,
            adaptiveJPEG: config.adaptiveJPEG
        )
    }

    // MARK: - EXIF Cache

    public func exifData(for url: URL) -> ExifData {
        if let cached = exifCache[url] {
            return cached
        }

        let exif = (try? EXIFReader.read(from: url)) ?? ExifData()
        if exifCache.count >= maxExifCacheEntries {
            exifCache.removeAll(keepingCapacity: true)
        }
        exifCache[url] = exif
        return exif
    }

    // MARK: - Helpers

    /// Decodes the user's photo upright (EXIF orientation baked in). User
    /// rotation is applied afterwards by the callers.
    private func loadImage(from url: URL) throws -> CGImage {
        try OrientedImageLoader.loadUpright(from: url)
    }

    /// The upright, user-rotated photo a preview starts from, served from the
    /// one-entry cache when enabled. The key includes the file's modification
    /// date so a photo re-saved by another app is decoded again.
    private func previewSourceImage(for url: URL, rotation: Int) throws -> CGImage {
        guard cachesPreviewSource else {
            return applyRotation(try loadImage(from: url), degrees: rotation)
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let key = PreviewSourceKey(
            url: url,
            rotation: rotation,
            modified: attributes?[.modificationDate] as? Date
        )
        if let previewSource, previewSource.key == key { return previewSource.image }
        // Drop the old photo first so two full-size bitmaps never overlap.
        previewSource = nil
        let image = applyRotation(try loadImage(from: url), degrees: rotation)
        previewSource = (key, image)
        return image
    }

    /// Frees the decoded photo kept by `cachesPreviewSource`.
    public func releasePreviewSource() {
        previewSource = nil
    }

    private func applyConfiguredLayers(
        _ layers: [CompositionLayer],
        to image: CGImage,
        sourceImage: CGImage,
        exif: ExifData,
        previewBaseDimension: Int?,
        geometryScale: Double = 1,
        layerScaling: ((Int) -> (geometryScale: Double, previewBase: Int?))? = nil,
        sourceIdentity: String? = nil
    ) throws -> BorderResult {
        var result = BorderResult(image: image, imageOrigin: nil, imageSize: nil)

        for (index, layer) in layers.enumerated() {
            try Task.checkCancellation()
            // Per-layer scale (preview with a resize reset) or the uniform one.
            let scaling: (geometryScale: Double, previewBase: Int?) =
                layerScaling?(index) ?? (geometryScale: geometryScale, previewBase: previewBaseDimension)

            // Hidden layers render nothing. BorderRenderer.applyLayers filters
            // its own layers, but `.gpuEffect` is dispatched here, so the
            // check must happen before any renderer dispatch.
            guard layer.isEnabled else { continue }

            switch layer {
            case .adaptiveJPEG:
                // Legacy layer: the policy now lives in `ProcessingConfig.jpegOptimization`
                // and decoding strips these. A hand-built stack that still carries one
                // is a no-op here. Keep the prior result intact.
                continue
            case .gpuEffect(let params):
                // Stateless dispatch — no Metal device required upfront. The
                // bucket path is GPU-only (PR #12 + the CPU-path retirement,
                // docs/adr/2026-07-09-retire-cpu-effect-path.md): on a
                // Metal-less host this throws `MetalEffectError` rather than
                // silently rendering something different. Only the hidden
                // legacy variants (textCell `.ascii`, printSampling
                // `.halftone`/`.dithering`) still route to kept CPU loops.
                let rendered = try GPUEffectsPlatform.dispatchRenderPreview(
                    input: result.image,
                    effect: params.kind,
                    parameters: params.params,
                    outputSize: CGSize(width: result.image.width, height: result.image.height)
                )
                // Compose with layer-level blend mode + opacity. At defaults
                // (.normal, 1.0) the compositor short-circuits to a direct
                // return of `rendered`, so pre-blend-modes presets render
                // identically to before this commit.
                let composed = try LayerCompositor.compose(
                    base: result.image,
                    over: rendered,
                    mode: params.blendMode,
                    opacity: params.opacity
                )
                result = BorderResult(image: composed, imageOrigin: result.imageOrigin, imageSize: result.imageSize)

            default:
                result = try BorderRenderer.applyLayers(
                    [layer],
                    to: result.image,
                    sourceImage: sourceImage,
                    exif: exif,
                    previewBaseDimension: scaling.previewBase,
                    geometryScale: scaling.geometryScale,
                    sourceIdentity: sourceIdentity
                )
            }
        }

        return result
    }

    /// Ratio of the (possibly downscaled) working image to the full-resolution
    /// rotated source — the factor by which absolute-pixel layer sizes must be
    /// shrunk for a preview to match export proportions. Exactly 1 when the
    /// working image IS the full-resolution image (export, GPU-effect preview,
    /// small photos).
    static func geometryScale(working: CGImage, original: CGImage) -> Double {
        let workingLong = max(working.width, working.height)
        let originalLong = max(original.width, original.height)
        guard originalLong > 0, workingLong < originalLong else { return 1 }
        return Double(workingLong) / Double(originalLong)
    }

    /// Compute preview downscale target based on layer requirements.
    /// Simulates all size-mutating layers to determine the largest intermediate
    /// dimension the photo reaches, so the preview is scaled appropriately.
    private func previewMaxDimension(for config: ProcessingConfig, imageWidth: Int, imageHeight: Int) -> Int {
        let baseDimension = 1200
        let layers = config.layers ?? CompositionLayer.defaultLayers()

        // Walk the layer stack, simulating size changes to find the max intermediate dimension.
        // This ensures aspectRatio, resize, canvas, border, and padding are all accounted for.
        var w = CGFloat(imageWidth)
        var h = CGFloat(imageHeight)
        var maxDim: CGFloat = 0

        for layer in layers {
            switch layer {
            case .adaptiveJPEG:
                // Don't count the input dimensions before a subsequent resize.
                continue
            case .aspectRatio(let p):
                let cropped = p.croppedSize(for: CGSize(width: w, height: h))
                w = cropped.width
                h = cropped.height

            case .border(let p):
                let shorter = Int(min(w, h))
                let t = CGFloat(p.thickness.resolved(relativeTo: shorter))
                w += t * 2
                h += t * 2

            case .padding(let p):
                let t = CGFloat(p.thickness)
                w += t * 2
                h += t * 2

            case .canvas(let p):
                w = CGFloat(p.width)
                h = CGFloat(p.height)

            case .resize(let p):
                let maxW = CGFloat(p.maxWidth)
                let maxH = CGFloat(p.maxHeight)
                if w > maxW || h > maxH {
                    let scale = min(maxW / w, maxH / h)
                    w = (w * scale).rounded(.down)
                    h = (h * scale).rounded(.down)
                }

            case .shader:
                break

            case .gpuEffect:
                break

            default:
                break
            }
            maxDim = max(maxDim, w, h)
        }

        let needed = Int(maxDim)
        guard needed > baseDimension else { return baseDimension }
        return min(needed, 3000)
    }

    private func applyRotation(_ image: CGImage, degrees: Int) -> CGImage {
        let normalized = ((degrees % 360) + 360) % 360
        guard normalized != 0 else { return image }
        let radians = Double(normalized) * .pi / 180.0
        let swapDims = (normalized == 90 || normalized == 270)
        let newW = swapDims ? image.height : image.width
        let newH = swapDims ? image.width : image.height
        guard let ctx = CGContext(data: nil, width: newW, height: newH,
                                  bitsPerComponent: 8,
                                  bytesPerRow: 0,
                                  space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.translateBy(x: CGFloat(newW) / 2, y: CGFloat(newH) / 2)
        ctx.rotate(by: -radians)
        ctx.draw(image, in: CGRect(x: -CGFloat(image.width) / 2, y: -CGFloat(image.height) / 2,
                                    width: CGFloat(image.width), height: CGFloat(image.height)))
        return ctx.makeImage() ?? image
    }

    /// Uniformly scales an image by `scale` (< 1). Truncates to whole pixels
    /// exactly like `downscale(_:maxDimension:)`, so a stack whose export size
    /// equals the source size (no size-changing layers) previews at precisely
    /// the dimensions it always did.
    private func downscale(_ image: CGImage, scale: Double) -> CGImage {
        guard scale < 1 else { return image }
        let newW = max(1, Int(Double(image.width) * scale))
        let newH = max(1, Int(Double(image.height) * scale))
        guard let ctx = CGContext(data: nil, width: newW, height: newH,
                                  bitsPerComponent: 8,
                                  bytesPerRow: 0,
                                  space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: newW, height: newH))
        return ctx.makeImage() ?? image
    }

    private func downscale(_ image: CGImage, maxDimension: Int) -> CGImage {
        let w = image.width, h = image.height
        guard max(w, h) > maxDimension else { return image }
        let scale = Double(maxDimension) / Double(max(w, h))
        let newW = Int(Double(w) * scale)
        let newH = Int(Double(h) * scale)
        guard let ctx = CGContext(data: nil, width: newW, height: newH,
                                  bitsPerComponent: 8,
                                  bytesPerRow: 0,
                                  space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: newW, height: newH))
        return ctx.makeImage() ?? image
    }

}
