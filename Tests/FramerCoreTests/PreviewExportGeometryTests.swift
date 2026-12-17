import XCTest
import CoreGraphics
import ImageIO
@testable import FramerCore

/// Preview must frame a photo with the same PROPORTIONS the export does.
///
/// Layers such as `.padding`, pixel `.border`, `.canvas`, `.resize` and caption
/// sizes are authored in absolute pixels against the full-resolution photo.
/// The preview downscales the photo first, so those sizes have to be scaled by
/// the same factor (`geometryScale`) or frames look far thicker in previews and
/// thumbnails than in the exported file (the built-in `film` preset on a 6000px
/// photo: ~25% per side in a 320px thumbnail vs ~2.7% in the export).
final class PreviewExportGeometryTests: XCTestCase {

    // MARK: - Fixtures

    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("framer_geometry_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
        super.tearDown()
    }

    private func solidImage(width: Int, height: Int, gray: UInt8 = 128) -> CGImage {
        let ctx = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(srgbRed: Double(gray) / 255, green: 0.3, blue: 0.2, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }

    private func pixelSize(of url: URL) throws -> CGSize {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let w = try XCTUnwrap(props[kCGImagePropertyPixelWidth] as? Int)
        let h = try XCTUnwrap(props[kCGImagePropertyPixelHeight] as? Int)
        return CGSize(width: w, height: h)
    }

    private func bytes(_ image: CGImage) -> [UInt8] {
        let w = image.width, h = image.height
        var out = [UInt8](repeating: 0, count: w * h * 4)
        out.withUnsafeMutableBytes { buf in
            let ctx = CGContext(
                data: buf.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return out
    }

    // MARK: - Built-in framing presets: preview == export proportions

    /// Presets that frame the photo with absolute-pixel layers. (Shader/GPU
    /// presets are covered by the effect suites.)
    private let framingPresetNames = ["film", "instagram", "minimal", "print 10x15", "dark gradient"]

    func test_builtinFramingPresets_previewProportionsMatchExport() async throws {
        let presetDir = tempDir.appendingPathComponent("presets", isDirectory: true)
        try FileManager.default.createDirectory(at: presetDir, withIntermediateDirectories: true)
        let store = PresetStore(directory: presetDir)
        XCTAssertTrue(store.initializeDefaults())
        let presets = try store.list()

        // A large source so the preview path genuinely downscales (6000 -> 3000
        // for the computed canvas size, 6000 -> 320 for thumbnails).
        let sourceW = 6000, sourceH = 4000
        let sourceURL = tempDir.appendingPathComponent("large.png")
        try writePNG(solidImage(width: sourceW, height: sourceH), to: sourceURL)

        let processor = FrameProcessor()
        for name in framingPresetNames {
            let preset = try XCTUnwrap(presets.first { $0.name == name }, "missing built-in preset \(name)")
            var config = preset.config
            config.outputFormat = .png

            let exportURL = tempDir.appendingPathComponent("export_\(UUID().uuidString).png")
            try await processor.process(input: sourceURL, output: exportURL, config: config)
            let export = try pixelSize(of: exportURL)
            try? FileManager.default.removeItem(at: exportURL)

            for maxDimension: Int? in [FrameProcessor.presetThumbnailMaxDimension, nil] {
                let preview = try await processor.previewCGImage(
                    for: sourceURL, config: config, maxDimension: maxDimension
                )
                let context = "\(name) @ maxDimension=\(String(describing: maxDimension))"

                // The preview budget is `maxDimension`, or the computed canvas size
                // (3000 for these 6000px stacks). The preview's long side is
                // min(budget, export long side): never upscaled, never shrunk
                // below what the budget allows. (Pre-fix, canvas presets came out
                // at ~58x72 / ~540x675 instead of the budget or export size.)
                let budget = maxDimension ?? 3000
                let exportLong = max(export.width, export.height)
                let expectedLong = min(Double(budget), exportLong)
                let previewLong = Double(max(preview.width, preview.height))
                XCTAssertEqual(previewLong, expectedLong, accuracy: 2,
                               "\(context): preview long side \(previewLong) vs min(\(budget), \(exportLong))")

                // And it is the export uniformly scaled, give or take ~2px of
                // rounding per frame edge.
                let scale = expectedLong / exportLong
                XCTAssertEqual(Double(preview.width), export.width * scale, accuracy: 4,
                               "\(context): width \(preview.width) vs export \(Int(export.width)) x \(scale)")
                XCTAssertEqual(Double(preview.height), export.height * scale, accuracy: 4,
                               "\(context): height \(preview.height) vs export \(Int(export.height)) x \(scale)")

                // Same statement as a fraction: the frame's share of the output
                // width must agree to well under 1% (pre-fix: 20+ points apart).
                if name == "film" || name == "minimal" || name == "dark gradient" {
                    let previewPhotoWidth = Double(sourceW) * scale
                    let previewFrame = (Double(preview.width) - previewPhotoWidth) / Double(preview.width)
                    let exportFrame = (export.width - Double(sourceW)) / export.width
                    XCTAssertEqual(previewFrame, exportFrame, accuracy: 0.01,
                                   "\(context): frame fraction of width")
                }
            }
        }
    }

    // MARK: - Layer-level scaling

    private func apply(_ layers: [CompositionLayer], to image: CGImage, scale: Double = 1) throws -> CGImage {
        try BorderRenderer.applyLayers(
            layers, to: image, sourceImage: image, exif: ExifData(), geometryScale: scale
        ).image
    }

    func test_defaultScale_leavesExportGeometryUntouched() throws {
        let image = solidImage(width: 400, height: 300)
        let out = try apply([
            .border(BorderLayerParams(thickness: .pixels(8), color: .black)),
            .padding(PaddingLayerParams(thickness: 50, fill: .color(.white))),
        ], to: image)
        XCTAssertEqual(out.width, 400 + 2 * 8 + 2 * 50)
        XCTAssertEqual(out.height, 300 + 2 * 8 + 2 * 50)

        let canvas = try apply([.canvas(CanvasLayerParams(width: 500, height: 700, fill: .color(.white)))], to: image)
        XCTAssertEqual(canvas.width, 500)
        XCTAssertEqual(canvas.height, 700)

        let resized = try apply([.resize(ResizeLayerParams(maxWidth: 200, maxHeight: 200))], to: image)
        XCTAssertEqual(resized.width, 200)
        XCTAssertEqual(resized.height, 150)
    }

    // MARK: - Size-only dry run

    /// The dry run must agree with what `applyLayers` actually produces, at
    /// export scale and at preview scales, for every size-changing layer kind.
    func test_outputSize_matchesRenderedSize() throws {
        let image = solidImage(width: 400, height: 300)
        var disabledPadding = PaddingLayerParams(thickness: 99, fill: .color(.white))
        disabledPadding.enabled = false
        let stacks: [(String, [CompositionLayer])] = [
            ("padding+border", [
                .border(BorderLayerParams(thickness: .pixels(8), color: .black)),
                .padding(PaddingLayerParams(thickness: 50, fill: .color(.white))),
            ]),
            ("percent border", [.border(BorderLayerParams(thickness: .percent(7), color: .black))]),
            ("gradient padding", [.padding(PaddingLayerParams(thickness: 40, fill: .gradientRadial()))]),
            ("canvas", [
                .border(BorderLayerParams(thickness: .pixels(4), color: .white)),
                .canvas(CanvasLayerParams(width: 1080, height: 1350, fill: .color(.white))),
            ]),
            ("resize", [
                .padding(PaddingLayerParams(thickness: 60, fill: .color(.white))),
                .resize(ResizeLayerParams(maxWidth: 250, maxHeight: 250)),
            ]),
            ("orientation+aspect", [
                .orientation(OrientationLayerParams(target: .portrait)),
                .aspectRatio(AspectRatioLayerParams(ratioWidth: 4, ratioHeight: 5)),
                .padding(PaddingLayerParams(thickness: 10, fill: .color(.white))),
            ]),
            ("disabled ignored", [.padding(disabledPadding), .border(BorderLayerParams(thickness: .pixels(5), color: .black))]),
            ("caption no-op", [
                .caption(CaptionLayerParams(mode: .custom("x"))),
                .padding(PaddingLayerParams(thickness: 12, fill: .color(.white))),
            ]),
            ("empty", []),
        ]
        for (name, layers) in stacks {
            for scale in [1.0, 0.5, 0.2] {
                let predicted = BorderRenderer.outputSize(
                    for: layers, inputSize: CGSize(width: image.width, height: image.height), geometryScale: scale
                )
                let actual = try apply(layers, to: image, scale: scale)
                XCTAssertEqual(Int(predicted.width), actual.width, "\(name) @ \(scale): width")
                XCTAssertEqual(Int(predicted.height), actual.height, "\(name) @ \(scale): height")
            }
        }
    }

    /// A canvas preset previews at the export canvas size when that is within
    /// budget (not source-scale × canvas), and at the budget otherwise.
    func test_canvasPresetPreview_usesExportOutputSizeNotSourceSize() async throws {
        let sourceURL = tempDir.appendingPathComponent("canvas-src.png")
        try writePNG(solidImage(width: 3000, height: 2000), to: sourceURL)
        let config = ProcessingConfig(layers: [
            .border(BorderLayerParams(thickness: .pixels(4), color: .white)),
            .canvas(CanvasLayerParams(width: 1080, height: 1350, fill: .color(.white))),
        ])
        let processor = FrameProcessor()

        // Budget above the export size: full export resolution (pre-fix this was
        // 1080×1350 scaled by 2000/3000 and then upscaled on screen).
        let full = try await processor.previewCGImage(for: sourceURL, config: config, maxDimension: 2000)
        XCTAssertEqual(full.width, 1080)
        XCTAssertEqual(full.height, 1350)

        // Budget below: long side at the budget, aspect preserved.
        let thumb = try await processor.previewCGImage(for: sourceURL, config: config, maxDimension: 320)
        XCTAssertEqual(Double(max(thumb.width, thumb.height)), 320, accuracy: 2)
        XCTAssertEqual(Double(thumb.width) / Double(thumb.height), 1080.0 / 1350.0, accuracy: 0.02)
    }

    // MARK: - Preview scale plan (bounded intermediates)

    private func plan(_ layers: [CompositionLayer], input: CGSize, budget: Int) -> BorderRenderer.PreviewScalePlan {
        BorderRenderer.previewScalePlan(for: layers, inputSize: input, previewMax: budget)
    }

    /// The finding: choosing the scale from the export size alone made a resize
    /// preset (export ≈ 1000px) process the whole 100MP source for every 320px
    /// thumbnail. Layers before the resize must be bounded by the budget.
    func test_scalePlan_resize_boundsPreResetIntermediatesByBudget() {
        let hundredMP = CGSize(width: 11_000, height: 9_000)
        let layers: [CompositionLayer] = [
            .padding(PaddingLayerParams(thickness: 100, fill: .color(.white))),
            .resize(ResizeLayerParams(maxWidth: 1000, maxHeight: 1000)),
        ]
        for budget in [320, 1200, 3000] {
            let p = plan(layers, input: hundredMP, budget: budget)
            XCTAssertEqual(p.resetIndex, 1)
            XCTAssertEqual(p.preResetLongSide, 11_200)
            // Intermediates before the resize never exceed the budget.
            XCTAssertLessThanOrEqual(Double(p.preResetLongSide) * p.preScale, Double(budget) + 0.5, "budget \(budget)")
            // The export output (1000 long, 818 short) fits the budget or is scaled to it.
            XCTAssertEqual(p.exportLongSide, 1000)
            XCTAssertEqual(p.postScale, min(1, Double(budget) / 1000), accuracy: 1e-9, "budget \(budget)")
            // Source downscale never upsamples through the resize.
            XCTAssertLessThanOrEqual(p.postScale, 1)
        }
    }

    /// Canvas places native pixels, so it is NOT a reset: one scale throughout.
    func test_scalePlan_canvas_isNotAReset_singleScale() {
        let layers: [CompositionLayer] = [
            .border(BorderLayerParams(thickness: .pixels(4), color: .white)),
            .canvas(CanvasLayerParams(width: 1080, height: 1350, fill: .color(.white))),
        ]
        let p = plan(layers, input: CGSize(width: 11_000, height: 9_000), budget: 320)
        XCTAssertNil(p.resetIndex)
        XCTAssertEqual(p.preScale, p.postScale)
        XCTAssertEqual(p.postScale, 320.0 / 1350.0, accuracy: 1e-9)
    }

    func test_scalePlan_noReset_singleScaleFromExportSize() {
        let layers: [CompositionLayer] = [.padding(PaddingLayerParams(thickness: 160, fill: .color(.white)))]
        let p = plan(layers, input: CGSize(width: 6000, height: 4000), budget: 320)
        XCTAssertNil(p.resetIndex)
        XCTAssertEqual(p.preScale, p.postScale)
        XCTAssertEqual(p.postScale, 320.0 / 6320.0, accuracy: 1e-9)

        // Budget above export size: nothing is downscaled.
        let big = plan(layers, input: CGSize(width: 1000, height: 800), budget: 3000)
        XCTAssertEqual(big.preScale, 1)
        XCTAssertEqual(big.postScale, 1)
    }

    func test_scalePlan_disabledOrDegenerateResize_isNotAReset() {
        var disabled = ResizeLayerParams(maxWidth: 500, maxHeight: 500)
        disabled.enabled = false
        let off = plan([.resize(disabled)], input: CGSize(width: 6000, height: 4000), budget: 320)
        XCTAssertNil(off.resetIndex)

        let zero = plan([.resize(ResizeLayerParams(maxWidth: 0, maxHeight: 500))],
                        input: CGSize(width: 6000, height: 4000), budget: 320)
        XCTAssertNil(zero.resetIndex)
    }

    func test_scalePlan_layerScaleSwitchesAtReset() {
        let layers: [CompositionLayer] = [
            .padding(PaddingLayerParams(thickness: 100, fill: .color(.white))),
            .resize(ResizeLayerParams(maxWidth: 1000, maxHeight: 1000)),
            .padding(PaddingLayerParams(thickness: 20, fill: .color(.white))),
        ]
        let p = plan(layers, input: CGSize(width: 6000, height: 4000), budget: 320)
        XCTAssertEqual(p.scale(forLayerAt: 0), p.preScale)
        XCTAssertEqual(p.scale(forLayerAt: 1), p.postScale)
        XCTAssertEqual(p.scale(forLayerAt: 2), p.postScale)
        XCTAssertNotEqual(p.preScale, p.postScale)
    }

    /// End to end: a resize-reset stack still previews as export × s_post —
    /// output long side ≈ min(budget, export long side), proportions identical.
    func test_resizeResetPreview_matchesExportProportions() async throws {
        let sourceURL = tempDir.appendingPathComponent("reset-src.png")
        try writePNG(solidImage(width: 6000, height: 4000), to: sourceURL)
        var config = ProcessingConfig(layers: [
            .padding(PaddingLayerParams(thickness: 120, fill: .color(.white))),
            .resize(ResizeLayerParams(maxWidth: 1500, maxHeight: 1500)),
            .padding(PaddingLayerParams(thickness: 30, fill: .color(.white))),
        ])
        config.outputFormat = .png
        let processor = FrameProcessor()

        let exportURL = tempDir.appendingPathComponent("reset-export.png")
        try await processor.process(input: sourceURL, output: exportURL, config: config)
        let export = try pixelSize(of: exportURL)
        let exportLong = max(export.width, export.height)

        for budget in [320, 3000] {
            let preview = try await processor.previewCGImage(for: sourceURL, config: config, maxDimension: budget)
            let expectedLong = min(Double(budget), exportLong)
            XCTAssertEqual(Double(max(preview.width, preview.height)), expectedLong, accuracy: 2, "budget \(budget)")
            let scale = expectedLong / exportLong
            XCTAssertEqual(Double(preview.width), export.width * scale, accuracy: 4, "budget \(budget): width")
            XCTAssertEqual(Double(preview.height), export.height * scale, accuracy: 4, "budget \(budget): height")
        }
    }

    /// Canvas shows the photo's central window at native pixels, so previews
    /// must show the SAME window as the export. A 600×600 canvas over a photo
    /// whose central 600×600 is red is all red — scaling the photo by a
    /// different factor than the canvas would pull the blue surround in.
    func test_canvasPreview_showsSameWindowAsExport() async throws {
        let w = 3000, h = 2000
        let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: (w - 600) / 2, y: (h - 600) / 2, width: 600, height: 600))
        let sourceURL = tempDir.appendingPathComponent("window-src.png")
        try writePNG(ctx.makeImage()!, to: sourceURL)

        let config = ProcessingConfig(layers: [
            .canvas(CanvasLayerParams(width: 600, height: 600, fill: .color(.white))),
        ])
        let processor = FrameProcessor()
        for budget in [300, 2000] {
            let preview = try await processor.previewCGImage(for: sourceURL, config: config, maxDimension: budget)
            let px = bytes(preview)
            let inset = 6
            for (x, y) in [(inset, inset), (preview.width - 1 - inset, inset),
                           (inset, preview.height - 1 - inset), (preview.width / 2, preview.height / 2)] {
                let i = (y * preview.width + x) * 4
                XCTAssertGreaterThan(px[i], 200, "budget \(budget): red channel at (\(x),\(y))")
                XCTAssertLessThan(px[i + 2], 60, "budget \(budget): blue channel at (\(x),\(y))")
            }
        }
    }

    /// A resize-layer preset previews at the export (resized) dimensions.
    func test_resizePresetPreview_usesExportOutputSizeNotSourceSize() async throws {
        let sourceURL = tempDir.appendingPathComponent("resize-src.png")
        try writePNG(solidImage(width: 3000, height: 2000), to: sourceURL)
        let config = ProcessingConfig(layers: [
            .resize(ResizeLayerParams(maxWidth: 900, maxHeight: 900)),
            .padding(PaddingLayerParams(thickness: 50, fill: .color(.white))),
        ])
        let processor = FrameProcessor()
        let preview = try await processor.previewCGImage(for: sourceURL, config: config, maxDimension: 2000)
        XCTAssertEqual(Double(preview.width), 900 + 100, accuracy: 2)
        XCTAssertEqual(Double(preview.height), 600 + 100, accuracy: 2)
    }

    func test_scaledPixels_roundingAndFloor() {
        XCTAssertEqual(BorderRenderer.scaledPixels(100, by: 1), 100)
        XCTAssertEqual(BorderRenderer.scaledPixels(100, by: 0.5), 50)
        XCTAssertEqual(BorderRenderer.scaledPixels(101, by: 0.5), 51)   // rounds half away from zero
        XCTAssertEqual(BorderRenderer.scaledPixels(3, by: 0.05), 1)      // positive sizes never vanish
        XCTAssertEqual(BorderRenderer.scaledPixels(0, by: 0.5), 0)
        XCTAssertEqual(BorderRenderer.scaledPixels(-4, by: 0.5), -4)     // non-positive passes through
    }

    func test_scaledGeometry_padding_pixelBorder_coalesced() throws {
        let image = solidImage(width: 200, height: 100)
        // border + padding coalesce into one context.
        let out = try apply([
            .border(BorderLayerParams(thickness: .pixels(10), color: .black)),
            .padding(PaddingLayerParams(thickness: 40, fill: .color(.white))),
        ], to: image, scale: 0.5)
        XCTAssertEqual(out.width, 200 + 2 * 5 + 2 * 20)
        XCTAssertEqual(out.height, 100 + 2 * 5 + 2 * 20)
    }

    func test_scaledGeometry_nonCoalescedPaddingAndGradientPadding() throws {
        let image = solidImage(width: 200, height: 100)
        let solid = try apply([.padding(PaddingLayerParams(thickness: 40, fill: .color(.white)))], to: image, scale: 0.25)
        XCTAssertEqual(solid.width, 200 + 2 * 10)

        let gradient = try apply([.padding(PaddingLayerParams(thickness: 40, fill: .gradientRadial()))], to: image, scale: 0.25)
        XCTAssertEqual(gradient.width, 200 + 2 * 10)
        XCTAssertEqual(gradient.height, 100 + 2 * 10)
    }

    func test_scaledGeometry_percentBorderIsAlreadyProportional() throws {
        let image = solidImage(width: 200, height: 100)
        // 10% of the shorter side; the working image is already downscaled, so
        // the percentage must NOT be scaled a second time.
        let out = try apply([.border(BorderLayerParams(thickness: .percent(10), color: .black))], to: image, scale: 0.5)
        XCTAssertEqual(out.width, 200 + 2 * 10)
        XCTAssertEqual(out.height, 100 + 2 * 10)
    }

    func test_scaledGeometry_canvasAndResize() throws {
        let image = solidImage(width: 200, height: 100)
        let canvas = try apply([.canvas(CanvasLayerParams(width: 1000, height: 800, fill: .color(.white)))], to: image, scale: 0.2)
        XCTAssertEqual(canvas.width, 200)
        XCTAssertEqual(canvas.height, 160)

        // Export-space resize to fit 400x400 is 200x200 here at scale 0.5.
        let resized = try apply([.resize(ResizeLayerParams(maxWidth: 400, maxHeight: 400))], to: image, scale: 0.5)
        XCTAssertEqual(resized.width, 200)   // already within bounds -> unchanged
        let shrunk = try apply([.resize(ResizeLayerParams(maxWidth: 100, maxHeight: 100))], to: image, scale: 0.5)
        XCTAssertEqual(shrunk.width, 50)
        XCTAssertEqual(shrunk.height, 25)
    }

    func test_caption_fixedFontSizeAndOffsetsScaleWithGeometry() throws {
        let canvas = solidImage(width: 400, height: 200, gray: 240)
        func caption(size: Int, offsetX: Int, offsetY: Int) -> CaptionLayerParams {
            CaptionLayerParams(
                mode: .custom("Framer"),
                fontName: "Courier New",
                fontSize: .fixed(size),
                fontColor: .black,
                alignment: .left,
                position: .bottom,
                offsetX: offsetX,
                offsetY: offsetY
            )
        }
        // 40pt @ offset (20, 10) at scale 0.5 must equal 20pt @ (10, 5) at scale 1.
        let scaled = try CaptionRenderer.renderCaption(
            on: canvas, params: caption(size: 40, offsetX: 20, offsetY: 10), exif: ExifData(), geometryScale: 0.5
        )
        let direct = try CaptionRenderer.renderCaption(
            on: canvas, params: caption(size: 20, offsetX: 10, offsetY: 5), exif: ExifData()
        )
        XCTAssertTrue(bytes(scaled) == bytes(direct), "scaled caption must equal the half-size caption")

        // And it is not a no-op: unscaled 40pt differs.
        let unscaled = try CaptionRenderer.renderCaption(
            on: canvas, params: caption(size: 40, offsetX: 20, offsetY: 10), exif: ExifData()
        )
        XCTAssertFalse(bytes(scaled) == bytes(unscaled))
    }
}
