import Foundation
import CoreGraphics
import ImageIO

/// Orchestrates the full image processing pipeline.
/// Runs on a background actor to keep the main thread free.
public actor FrameProcessor {
    public static let presetThumbnailMaxDimension = 320

    public init() {}
    private var exifCache: [URL: ExifData] = [:]
    private let maxExifCacheEntries = 256

    // MARK: - Preview (downscaled, no disk I/O)

    public func previewCGImage(
        for url: URL,
        config: ProcessingConfig,
        rotation: Int = 0,
        maxDimension: Int? = nil
    ) throws -> sending CGImage {
        let fullImage = try loadImage(from: url)
        let rotated = applyRotation(fullImage, degrees: rotation)
        try Task.checkCancellation()
        let computedMax = previewMaxDimension(for: config, imageWidth: rotated.width, imageHeight: rotated.height)
        let previewMax: Int
        if let maxDimension {
            previewMax = max(64, min(3000, maxDimension))
        } else {
            previewMax = computedMax
        }
        let containsGPUEffect = config.layers?.contains { layer in
            if case .gpuEffect = layer { return true }
            return false
        } ?? false
        let cgImage = containsGPUEffect ? rotated : downscale(rotated, maxDimension: previewMax)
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
        let layerPreviewBase: Int?
        if containsGPUEffect || previewMax != computedMax {
            layerPreviewBase = computedMax
        } else {
            layerPreviewBase = nil
        }

        let borderResult: BorderResult
        if let layers = config.layers {
            borderResult = try applyConfiguredLayers(
                layers,
                to: cgImage,
                sourceImage: cgImage,
                exif: exif,
                previewBaseDimension: layerPreviewBase,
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

    private func applyConfiguredLayers(
        _ layers: [CompositionLayer],
        to image: CGImage,
        sourceImage: CGImage,
        exif: ExifData,
        previewBaseDimension: Int?,
        sourceIdentity: String? = nil
    ) throws -> BorderResult {
        var result = BorderResult(image: image, imageOrigin: nil, imageSize: nil)

        for layer in layers {
            try Task.checkCancellation()

            switch layer {
            case .adaptiveJPEG:
                // Export policy, not a pixel operation. Keep the prior result intact.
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
                    previewBaseDimension: previewBaseDimension,
                    sourceIdentity: sourceIdentity
                )
            }
        }

        return result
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
