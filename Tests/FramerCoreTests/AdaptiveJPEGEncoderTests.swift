import CoreGraphics
import ImageIO
import XCTest
@testable import FramerCore

final class AdaptiveJPEGEncoderTests: XCTestCase {
    private func image(patch: CGFloat = 0) -> CGImage {
        let context = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
        context.setFillColor(red: patch, green: patch, blue: patch, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        return context.makeImage()!
    }

    func test_localDamageIsNotHiddenByTheGlobalAverage() throws {
        let reference = try XCTUnwrap(AdaptiveJPEGEncoder.Sample(image(), width: 256, height: 256))
        // A 4-level shift in just one tile has whole-image RMSE of 0.5.
        let shifted = try XCTUnwrap(AdaptiveJPEGEncoder.Sample(image(patch: 4 / 255), width: 256, height: 256))
        XCTAssertTrue(reference.accepts(reference, limits: .init(mode: .preserve)))
        XCTAssertFalse(reference.accepts(shifted, limits: .init(mode: .balanced)))
        XCTAssertTrue(reference.accepts(shifted, limits: .init(mode: .compact)))
    }

    func test_largeImageCannotLoseFineLinesBetweenSamplePoints() throws {
        let width = AdaptiveJPEGEncoder.Sample.maxDimension
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width * 4, height: 256, bitsPerComponent: 8,
                                         bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(gray: 0, alpha: 1)
        let bounds = CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height)
        ctx.fill(bounds)
        let blank = try XCTUnwrap(AdaptiveJPEGEncoder.Sample(try XCTUnwrap(ctx.makeImage()), width: width, height: 64))
        // At 4:1 reduction, a point sampler sees just one of these four phases.
        for phase in 0..<4 {
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(bounds)
            ctx.setFillColor(gray: 1, alpha: 1)
            for x in stride(from: 512 + phase, to: 640, by: 16) {
                ctx.fill(CGRect(x: x, y: 0, width: 1, height: 256))
            }
            let detail = try XCTUnwrap(AdaptiveJPEGEncoder.Sample(try XCTUnwrap(ctx.makeImage()), width: width, height: 64))
            XCTAssertFalse(detail.accepts(blank, limits: .init(mode: .balanced)), "phase \(phase)")
        }
    }

    func test_candidateUsesBoundedDecodeAndMatchingComparisonGrid() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "sample", withExtension: "jpg", subdirectory: "Resources"))
        let jpeg = try XCTUnwrap(AdaptiveJPEGEncoder.Sample(jpeg: Data(contentsOf: url)))
        XCTAssertEqual(jpeg.width, AdaptiveJPEGEncoder.Sample.maxDimension)
        XCTAssertEqual(Double(jpeg.height), Double(jpeg.width) * 1987 / 3000, accuracy: 1)
        let original = try OrientedImageLoader.loadUpright(from: url)
        let reference = try XCTUnwrap(AdaptiveJPEGEncoder.Sample(original, width: jpeg.width, height: jpeg.height))
        XCTAssertTrue(reference.accepts(jpeg, limits: .init(mode: .balanced)))
    }

    func test_targetSearchHonorsCeilingAndReturnsHighestFitOrSmallestFallback() throws {
        let input = image()
        var probes: [Int] = []
        func search(_ kb: Int) throws -> Int? {
            probes.removeAll()
            return try AdaptiveJPEGEncoder.encode(input, ceiling: 82, settings: .init(mode: .targetSize, targetKB: kb)) { q in
                probes.append(q)
                return Data(repeating: 0, count: 1500 + q * 100)
            }?.count
        }
        XCTAssertEqual(try search(10), 9700)
        XCTAssertEqual(probes, [82])
        XCTAssertEqual(try search(6), 6000)
        XCTAssertTrue(probes.allSatisfy { (0...82).contains($0) })
        XCTAssertLessThanOrEqual(probes.count, 8)
        XCTAssertEqual(try search(1), 1500)
    }

    func test_invalidOrLargerCandidatesKeepBaseline() throws {
        let baseline = Data(repeating: 1, count: 100)
        let result = try AdaptiveJPEGEncoder.encode(image(), ceiling: 93, settings: .init()) { quality in
            XCTAssertLessThanOrEqual(quality, 93)
            if quality == 93 { return baseline }
            if quality == 90 { return nil }
            return Data(repeating: 2, count: quality == 80 ? 120 : 50)
        }
        XCTAssertEqual(result, baseline)
    }
}
