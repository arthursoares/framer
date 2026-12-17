import CoreGraphics
import Foundation
import ImageIO

enum AdaptiveJPEGEncoder {
    /// ImageIO controls quality for the whole image. Score local regions to
    /// prevent a large, flat background from masking damage to small details.
    static func encode(
        _ image: CGImage,
        ceiling: Int,
        settings: AdaptiveJPEGLayerParams,
        candidate: (Int) -> Data?
    ) throws -> Data? {
        try Task.checkCancellation()
        let ceiling = min(100, max(0, ceiling))
        guard var best = autoreleasepool(invoking: { candidate(ceiling) }) else { return nil }

        if settings.mode == .targetSize {
            let budget = settings.targetKB * 1000
            // Find the highest quality within budget. If even the lowest
            // quality is too large, keep the smallest actual encoding seen.
            guard best.count > budget else { return best }
            var low = 0
            var high = ceiling - 1
            while low <= high {
                try Task.checkCancellation()
                let quality = (low + high) / 2
                guard let data = autoreleasepool(invoking: { candidate(quality) }) else { break }
                if data.count <= budget {
                    best = data
                    low = quality + 1
                } else {
                    if data.count < best.count { best = data }
                    high = quality - 1
                }
            }
            return best
        }

        // A short, fixed ladder bounds encoding cost. ImageIO can map multiple
        // quality values to the same tables, and error isn't strictly monotone.
        let limits = Limits(mode: settings.mode)
        var reference: Sample?
        for quality in [95, 90, 80, 70, 60, 50] where quality < ceiling && quality >= limits.floor {
            try Task.checkCancellation()
            let accepted: Data? = autoreleasepool {
                guard let data = candidate(quality), data.count < best.count,
                      let sample = Sample(jpeg: data) else { return nil }
                // ImageIO rounds the short side differently for some aspect
                // ratios. Use its exact grid to avoid a second resampling pass.
                if reference == nil {
                    reference = Sample(image, width: sample.width, height: sample.height)
                }
                guard let reference, reference.accepts(sample, limits: limits) else { return nil }
                return data
            }
            if let accepted { best = accepted }
        }
        return best
    }

    // Conservative starting limits, in 8-bit RGB levels and dimensionless
    // contrast-normalized luma error. These are not ImageIO quality values.
    struct Limits {
        let floor: Int
        let meanRMSE: Double
        let tileRMSE: Double
        let tileContrastError: Double

        init(mode: AdaptiveJPEGMode) {
            switch mode {
            case .preserve:
                (floor, meanRMSE, tileRMSE, tileContrastError) = (80, 2, 6, 0.06)
            case .balanced:
                (floor, meanRMSE, tileRMSE, tileContrastError) = (60, 4, 10, 0.14)
            case .compact, .targetSize:
                (floor, meanRMSE, tileRMSE, tileContrastError) = (50, 7, 18, 0.30)
            }
        }
    }

    struct Sample {
        static let maxDimension = 1024
        let width: Int
        let height: Int
        private let rgba: [UInt8]

        /// Decode from the actual JPEG, never an embedded preview. Request a
        /// bounded decode rather than caching a second full-size photograph.
        init?(jpeg data: Data) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: Self.maxDimension,
                kCGImageSourceShouldCache: false
            ]
            guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary),
                  let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { return nil }
            self.init(decoded, width: decoded.width, height: decoded.height)
        }

        init?(_ image: CGImage, width w: Int, height h: Int) {
            guard (1...Self.maxDimension).contains(w), (1...Self.maxDimension).contains(h) else { return nil }
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            let rendered = bytes.withUnsafeMutableBytes { raw -> Bool in
                guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                      let ctx = CGContext(data: raw.baseAddress, width: w, height: h,
                                          bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
                // Filter across each pixel's footprint. Point sampling can miss
                // entire strokes of captions or line art between sample points.
                ctx.interpolationQuality = .high
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard rendered else { return nil }
            width = w
            height = h
            rgba = bytes
        }

        func accepts(_ other: Sample, limits: Limits) -> Bool {
            guard width == other.width, height == other.height else { return false }
            // Distribute the remainder across tiles instead of judging a
            // single-pixel strip at the right or bottom edge in isolation.
            let columns = max(1, width / 32)
            let rows = max(1, height / 32)
            var total = 0.0
            for row in 0..<rows {
                let ys = (row * height / rows)..<((row + 1) * height / rows)
                for column in 0..<columns {
                    let xs = (column * width / columns)..<((column + 1) * width / columns)
                    var sum = 0.0, sumSquared = 0.0, lumaError = 0.0, rgbError = 0.0
                    for y in ys {
                        for x in xs {
                            let i = (y * width + x) * 4
                            let r = Double(rgba[i]), g = Double(rgba[i + 1]), b = Double(rgba[i + 2])
                            let dr = r - Double(other.rgba[i])
                            let dg = g - Double(other.rgba[i + 1])
                            let db = b - Double(other.rgba[i + 2])
                            let luma = 0.299 * r + 0.587 * g + 0.114 * b
                            let delta = 0.299 * dr + 0.587 * dg + 0.114 * db
                            sum += luma
                            sumSquared += luma * luma
                            lumaError += delta * delta
                            rgbError += dr * dr + dg * dg + db * db
                        }
                    }
                    let n = Double(xs.count * ys.count)
                    let variance = max(0, (sumSquared - sum * sum / n) / n)
                    // Allow more noise in texture than in smooth gradients.
                    // The RGB cap also catches chroma damage at similar luma.
                    guard lumaError / n <= limits.tileContrastError * (variance + 64),
                          rgbError <= 3 * n * limits.tileRMSE * limits.tileRMSE else { return false }
                    total += rgbError
                }
            }
            return total <= Double(3 * width * height) * limits.meanRMSE * limits.meanRMSE
        }
    }
}
