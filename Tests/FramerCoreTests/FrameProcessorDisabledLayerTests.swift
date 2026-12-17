import XCTest
import CoreGraphics
import ImageIO
@testable import FramerCore

/// Regression: a hidden (`enabled == false`) `.gpuEffect` layer used to be
/// dispatched anyway, because `FrameProcessor.applyConfiguredLayers` handled
/// `.gpuEffect` itself without the `isEnabled` check `BorderRenderer.applyLayers`
/// applies to every other layer. It also flipped the preview onto the
/// full-resolution GPU-effect path.
///
/// These assertions hold on any host: a hidden effect must never reach the
/// Metal dispatch, so no Metal device is required (on a Metal-less host the
/// pre-fix code threw `MetalEffectError` here; on a Metal host it rendered).
final class FrameProcessorDisabledLayerTests: XCTestCase {
    private var sampleURL: URL {
        Bundle.module.url(forResource: "sample", withExtension: "jpg", subdirectory: "Resources")!
    }

    private func hiddenEffect(_ kind: GPUEffectKind = .vhs) -> CompositionLayer {
        .gpuEffect(GPUEffectLayerParams(
            enabled: false,
            kind: kind,
            params: kind.defaultParameters()
        ))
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

    private func assertIdentical(_ a: CGImage, _ b: CGImage, _ message: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.width, b.width, "\(message): width", file: file, line: line)
        XCTAssertEqual(a.height, b.height, "\(message): height", file: file, line: line)
        guard a.width == b.width, a.height == b.height else { return }
        XCTAssertTrue(bytes(a) == bytes(b), "\(message): pixels differ", file: file, line: line)
    }

    func test_hiddenGPUEffect_previewEqualsStackWithoutEffect() async throws {
        let processor = FrameProcessor()
        let base: [CompositionLayer] = [
            .padding(PaddingLayerParams(thickness: 20, fill: .color(.white))),
        ]
        let withHidden = ProcessingConfig(layers: [hiddenEffect()] + base)
        let without = ProcessingConfig(layers: base)

        for maxDimension: Int? in [nil, 320] {
            let a = try await processor.previewCGImage(for: sampleURL, config: withHidden, maxDimension: maxDimension)
            let b = try await processor.previewCGImage(for: sampleURL, config: without, maxDimension: maxDimension)
            assertIdentical(a, b, "hidden effect first, maxDimension=\(String(describing: maxDimension))")
        }
    }

    func test_hiddenGPUEffect_betweenOtherLayers_isSkippedAndOrderPreserved() async throws {
        let processor = FrameProcessor()
        let border = CompositionLayer.border(BorderLayerParams(thickness: .pixels(6), color: .black))
        let padding = CompositionLayer.padding(PaddingLayerParams(thickness: 30, fill: .color(.white)))
        let withHidden = ProcessingConfig(layers: [border, hiddenEffect(.edgeDetection), padding])
        let without = ProcessingConfig(layers: [border, padding])

        let a = try await processor.previewCGImage(for: sampleURL, config: withHidden, maxDimension: 320)
        let b = try await processor.previewCGImage(for: sampleURL, config: without, maxDimension: 320)
        assertIdentical(a, b, "hidden effect between layers")
    }

    func test_hiddenGPUEffect_exportEqualsStackWithoutEffect() async throws {
        let processor = FrameProcessor()
        let base: [CompositionLayer] = [
            .padding(PaddingLayerParams(thickness: 12, fill: .color(.white))),
        ]
        func export(_ layers: [CompositionLayer]) async throws -> CGImage {
            var config = ProcessingConfig(layers: layers)
            config.outputFormat = .png
            let out = FileManager.default.temporaryDirectory
                .appendingPathComponent("framer_hidden_effect_\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: out) }
            try await processor.process(input: sampleURL, output: out, config: config)
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil))
            return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        }
        let a = try await export([hiddenEffect()] + base)
        let b = try await export(base)
        assertIdentical(a, b, "export with hidden effect")
    }
}
