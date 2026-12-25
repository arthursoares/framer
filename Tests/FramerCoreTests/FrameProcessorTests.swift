import XCTest
import ImageIO
@testable import FramerCore

final class FrameProcessorTests: XCTestCase {
    var sampleURL: URL {
        Bundle.module.url(forResource: "sample", withExtension: "jpg", subdirectory: "Resources")!
    }

    func test_previewCGImage_returnsCGImage() async throws {
        let processor = FrameProcessor()
        let result = try await processor.previewCGImage(for: sampleURL, config: .default)
        XCTAssertGreaterThan(result.width, 0)
        XCTAssertGreaterThan(result.height, 0)
    }

    func test_previewCGImage_maxDimension_reasonable() async throws {
        let processor = FrameProcessor()
        let result = try await processor.previewCGImage(for: sampleURL, config: .default)
        let maxDim = max(result.width, result.height)
        // previewMaxDimension() simulates the full layer stack (border + padding additions)
        // to compute the downscale target, so the final preview can be up to 3500px.
        XCTAssertLessThanOrEqual(maxDim, 4000)
        // But also should be larger than a tiny thumbnail
        XCTAssertGreaterThan(maxDim, 500)
    }

    func test_previewSourceCacheRendersTheSamePixelsAndNoticesAReplacedFile() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("preview-cache-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        try FileManager.default.copyItem(at: sampleURL, to: url)
        let config = ProcessingConfig(layers: [.padding(PaddingLayerParams(thickness: 40))])
        let cached = FrameProcessor(cachesPreviewSource: true)
        let plain = FrameProcessor()

        for rotation in [0, 0, 90, 0] {
            let actual = try await cached.previewCGImage(for: url, config: config, rotation: rotation)
            let expected = try await plain.previewCGImage(for: url, config: config, rotation: rotation)
            XCTAssertEqual(actual.width, expected.width)
            XCTAssertEqual(actual.height, expected.height)
            XCTAssertEqual(actual.dataProvider?.data as Data?, expected.dataProvider?.data as Data?)
        }

        // Another app saves a different picture over the same path.
        let smaller = try await plain.previewCGImage(for: sampleURL, config: ProcessingConfig(layers: []), maxDimension: 64)
        try FileManager.default.removeItem(at: url)
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, smaller, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: url.path
        )

        let replaced = try await cached.previewCGImage(for: url, config: ProcessingConfig(layers: []))
        XCTAssertEqual(replaced.width, smaller.width)
    }

    func test_processToFile_createsOutputFile() async throws {
        let processor = FrameProcessor()
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("framer_test_\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: outputURL) }

        try await processor.process(input: sampleURL, output: outputURL, config: .default)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))
    }

    func test_processToFile_pngFormat() async throws {
        let processor = FrameProcessor()
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("framer_test_\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: outputURL) }

        var config = ProcessingConfig.default
        config.outputFormat = .png
        try await processor.process(input: sampleURL, output: outputURL, config: config)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))
    }

    func test_previewCGImage_customMaxDimensionProducesSmallerResult() async throws {
        let processor = FrameProcessor()
        let full = try await processor.previewCGImage(for: sampleURL, config: .default)
        let compact = try await processor.previewCGImage(for: sampleURL, config: .default, maxDimension: 320)

        XCTAssertLessThan(max(compact.width, compact.height), max(full.width, full.height))
    }

    func test_adaptiveJPEG_doesNotAffectPreviewOrPNGBeforeResize() async throws {
        let processor = FrameProcessor()
        var config = ProcessingConfig.default
        config.layers = [.resize(.init(maxWidth: 480, maxHeight: 480))]
        let reference = try await processor.previewCGImage(for: sampleURL, config: config)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).png")
        defer { try? FileManager.default.removeItem(at: output) }
        config.outputFormat = .png
        try await processor.process(input: sampleURL, output: output, config: config)
        let png = try loadCGImage(from: output)

        config.jpegOptimization = .init(mode: .targetSize, targetKB: 1)
        XCTAssertNil(config.adaptiveJPEG)
        try await processor.process(input: sampleURL, output: output, config: config)
        XCTAssertEqual(pixelData(for: try loadCGImage(from: output)), pixelData(for: png))
        config.outputFormat = .jpeg(quality: 100)
        let preview = try await processor.previewCGImage(for: sampleURL, config: config)
        XCTAssertEqual(pixelData(for: preview), pixelData(for: reference))
    }

    func test_adaptiveJPEG_usesFinalPixelsTheOutputSettingAndRealByteCount() async throws {
        let processor = FrameProcessor()
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).jpg")
        defer { try? FileManager.default.removeItem(at: output) }
        var config = ProcessingConfig.default
        let resize = CompositionLayer.resize(.init(maxWidth: 800, maxHeight: 800))
        config.layers = [resize]
        try await processor.process(input: sampleURL, output: output, config: config)
        let baseline = try Data(contentsOf: output)
        let baselinePixels = pixelData(for: try loadCGImage(from: output))

        // ImageIO can serialize the same IPTC fields in different orders.
        func iptc(in data: Data) throws -> NSDictionary {
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
            return try XCTUnwrap(props[kCGImagePropertyIPTCDictionary as String] as? NSDictionary)
        }

        config.jpegOptimization = .init(enabled: false, mode: .targetSize, targetKB: 1)
        XCTAssertNil(config.adaptiveJPEG)
        try await processor.process(input: sampleURL, output: output, config: config)
        XCTAssertEqual(pixelData(for: try loadCGImage(from: output)), baselinePixels)
        XCTAssertEqual(try iptc(in: Data(contentsOf: output)), try iptc(in: baseline))

        // Off (nil) exports what the same config did before the setting existed
        // (the CLI check compares raw bytes; ImageIO's IPTC order is not stable).
        config.jpegOptimization = nil
        try await processor.process(input: sampleURL, output: output, config: config)
        XCTAssertEqual(pixelData(for: try loadCGImage(from: output)), baselinePixels)
        XCTAssertEqual(try Data(contentsOf: output).count, baseline.count)

        let target = AdaptiveJPEGLayerParams(mode: .targetSize, targetKB: 80)
        config.jpegOptimization = target
        XCTAssertEqual(config.adaptiveJPEG?.id, target.id)
        try await processor.process(input: sampleURL, output: output, config: config)
        let encoded = try Data(contentsOf: output)
        XCTAssertLessThan(encoded.count, baseline.count)
        XCTAssertLessThanOrEqual(encoded.count, 80_000)
        let image = try loadCGImage(from: output)
        XCTAssertEqual(image.width, 800)
        XCTAssertEqual(image.height, 529)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(encoded as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
        let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any]
        XCTAssertNotNil(exif?[kCGImagePropertyExifDateTimeOriginal as String])
        XCTAssertEqual(exif?[kCGImagePropertyExifPixelXDimension as String] as? Int, 800)

        config.noMetadata = true
        config.layers = [resize]
        config.jpegOptimization = nil
        try await processor.process(input: sampleURL, output: output, config: config)
        let plainSize = try Data(contentsOf: output).count
        var previousSize = plainSize
        for mode in [AdaptiveJPEGMode.preserve, .balanced, .compact] {
            config.jpegOptimization = .init(mode: mode)
            try await processor.process(input: sampleURL, output: output, config: config)
            let data = try Data(contentsOf: output)
            XCTAssertLessThanOrEqual(data.count, previousSize)
            previousSize = data.count
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
            let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any]
            XCTAssertNil(exif?[kCGImagePropertyExifDateTimeOriginal as String])
        }
        XCTAssertLessThan(previousSize, plainSize)
    }

    func loadCGImage(from url: URL) throws -> CGImage {
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            XCTFail("Failed to load image at \(url.path)")
            throw FramerError.invalidImage(url)
        }
        return image
    }

    func pixelData(for image: CGImage) -> [UInt8] {
        let width = image.width
        let height = image.height
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let count = width * height * 4
        let data = ctx.data!.bindMemory(to: UInt8.self, capacity: count)
        return Array(UnsafeBufferPointer(start: data, count: count))
    }

    func imageDifference(_ lhs: CGImage, _ rhs: CGImage) -> Double {
        let left = pixelData(for: lhs)
        let right = pixelData(for: rhs)
        XCTAssertEqual(left.count, right.count)

        var total = 0.0
        for idx in 0..<left.count {
            total += abs(Double(left[idx]) - Double(right[idx])) / 255.0
        }
        return total / Double(left.count)
    }

    func pixelChecksum(_ image: CGImage) -> UInt64 {
        pixelData(for: image).reduce(1469598103934665603) { partial, byte in
            (partial ^ UInt64(byte)) &* 1099511628211
        }
    }

    func downscaleLikeFrameProcessor(_ image: CGImage, maxDimension: Int) -> CGImage {
        let width = image.width
        let height = image.height
        guard max(width, height) > maxDimension else { return image }

        let scale = Double(maxDimension) / Double(max(width, height))
        let newWidth = Int(Double(width) * scale)
        let newHeight = Int(Double(height) * scale)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let ctx = CGContext(
            data: nil,
            width: newWidth,
            height: newHeight,
            bitsPerComponent: 8,
            bytesPerRow: newWidth * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        )!
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: newWidth, height: newHeight))
        return ctx.makeImage()!
    }

    func test_previewCGImage_shaderLayer_matchesExportShape() async throws {
        let processor = FrameProcessor()
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("framer_shader_parity_\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: outputURL) }

        var config = ProcessingConfig.default
        config.outputFormat = .png
        config.layers = [
            .shader(
                ShaderLayerParams(
                    style: .ascii,
                    intensity: 1.0,
                    params: .ascii(
                        ASCIIShaderParams(
                            cellSize: 8,
                            edgeBias: 0.45,
                            foreground: .white,
                            background: .black,
                            invert: false
                        )
                    )
                )
            )
        ]

        let preview = try await processor.previewCGImage(for: sampleURL, config: config, maxDimension: 320)
        try await processor.process(input: sampleURL, output: outputURL, config: config)
        let exportedFull = try loadCGImage(from: outputURL)
        let exported = downscaleLikeFrameProcessor(exportedFull, maxDimension: 320)

        XCTAssertEqual(preview.width, exported.width)
        XCTAssertEqual(preview.height, exported.height)
        // Sobel edge detection is scale-sensitive so preview/export diverge more
        // than simpler shaders; 0.35 allows for edge-direction differences.
        XCTAssertLessThan(imageDifference(preview, exported), 0.35)
    }

    func test_previewCGImage_builtinShaderPresets_renderAtCompactSize() async throws {
        let presetDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("framer_shader_presets_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: presetDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: presetDirectory) }

        let store = PresetStore(directory: presetDirectory)
        XCTAssertTrue(store.initializeDefaults())

        let presets = try store.list().filter { $0.name.hasPrefix("Shader ") }
        XCTAssertEqual(presets.count, 10)

        let processor = FrameProcessor()
        for preset in presets {
            let preview = try await processor.previewCGImage(
                for: sampleURL,
                config: preset.config,
                maxDimension: 320
            )

            XCTAssertGreaterThan(preview.width, 0, "Expected rendered width for \(preset.name)")
            XCTAssertGreaterThan(preview.height, 0, "Expected rendered height for \(preset.name)")
            XCTAssertLessThanOrEqual(max(preview.width, preview.height), 320, "Expected compact preview size for \(preset.name)")
        }
    }

    func test_previewCGImage_shaderPreset_producesNonOriginalOutput() async throws {
        let processor = FrameProcessor()
        let config = ProcessingConfig(
            layers: [
                .shader(
                    ShaderLayerParams(
                        style: .ascii,
                        intensity: 1.0,
                        params: .ascii(ASCIIShaderParams())
                    )
                )
            ]
        )

        let output = try await processor.previewCGImage(for: sampleURL, config: config, maxDimension: 320)
        let baseline = try await processor.previewCGImage(for: sampleURL, config: .default, maxDimension: 320)

        XCTAssertNotEqual(pixelChecksum(output), pixelChecksum(baseline))
    }
}
