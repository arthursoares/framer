import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import FramerCore

/// EXIF orientation handling: the loader must hand back upright pixels for all
/// eight orientations (including the mirrored 2/4/5/7 produced by front
/// cameras), and `FrameProcessor.process` must export them upright with the
/// orientation tag reset to 1.
final class OrientedImageLoaderTests: XCTestCase {

    // Stored (sensor) pixel grid, 4 columns x 2 rows, top-left origin:
    //   A B C D
    //   E F G H
    private typealias RGB = (r: UInt8, g: UInt8, b: UInt8)
    private static let cells: [[RGB]] = [
        [(230, 30, 30), (30, 200, 30), (30, 30, 230), (230, 230, 30)],
        [(30, 230, 230), (230, 30, 230), (255, 255, 255), (20, 20, 20)]
    ]
    private static let cellSize = 8   // 32x16 px image; big blocks keep JPEG tolerant

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("framer_orient_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    // Expected upright grids (row-major, top-left origin), derived by hand from the
    // EXIF spec — deliberately not computed with the loader's own transform table.
    private static func expectedGrid(for orientation: Int) -> [[String]] {
        switch orientation {
        case 1: return [["A", "B", "C", "D"], ["E", "F", "G", "H"]]
        case 2: return [["D", "C", "B", "A"], ["H", "G", "F", "E"]]             // mirror horizontal
        case 3: return [["H", "G", "F", "E"], ["D", "C", "B", "A"]]             // rotate 180
        case 4: return [["E", "F", "G", "H"], ["A", "B", "C", "D"]]             // mirror vertical
        case 5: return [["A", "E"], ["B", "F"], ["C", "G"], ["D", "H"]]         // transpose
        case 6: return [["E", "A"], ["F", "B"], ["G", "C"], ["H", "D"]]         // rotate 90 CW
        case 7: return [["H", "D"], ["G", "C"], ["F", "B"], ["E", "A"]]         // transverse
        case 8: return [["D", "H"], ["C", "G"], ["B", "F"], ["A", "E"]]         // rotate 90 CCW
        default: fatalError("bad orientation")
        }
    }

    private static let colorByName: [String: RGB] = {
        var map: [String: RGB] = [:]
        for (rowIndex, row) in cells.enumerated() {
            for (colIndex, color) in row.enumerated() {
                map[String(UnicodeScalar(UInt8(65 + rowIndex * 4 + colIndex)))] = color
            }
        }
        return map
    }()

    // MARK: - Fixtures

    private func makeStoredImage() throws -> CGImage {
        let size = Self.cellSize
        let w = 4 * size, h = 2 * size
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for (row, cols) in Self.cells.enumerated() {
            for (col, c) in cols.enumerated() {
                ctx.setFillColor(red: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255,
                                 blue: CGFloat(c.b) / 255, alpha: 1)
                // CG origin is bottom-left; row 0 is the top row.
                ctx.fill(CGRect(x: col * size, y: h - (row + 1) * size, width: size, height: size))
            }
        }
        return try XCTUnwrap(ctx.makeImage())
    }

    @discardableResult
    private func writeFixture(
        orientation: Int,
        type: UTType,
        name: String? = nil,
        extraProperties: [String: Any] = [:]
    ) throws -> URL {
        let url = tempDir.appendingPathComponent(
            name ?? "orient\(orientation)_\(UUID().uuidString).\(type.preferredFilenameExtension ?? "img")")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        var props: [String: Any] = [kCGImagePropertyOrientation as String: orientation]
        if type == .jpeg { props[kCGImageDestinationLossyCompressionQuality as String] = 1.0 }
        for (k, v) in extraProperties { props[k] = v }
        CGImageDestinationAddImage(dest, try makeStoredImage(), props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    // MARK: - Pixel helpers

    private func rgba(of image: CGImage) throws -> [UInt8] {
        let w = image.width, h = image.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        try data.withUnsafeMutableBytes { buf in
            let ctx = try XCTUnwrap(CGContext(
                data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return data
    }

    /// Asserts the image is the expected upright grid (cells of `cellSize` px). `tolerance` absorbs JPEG error.
    private func assertUpright(
        _ image: CGImage, orientation: Int, tolerance: Int,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let grid = Self.expectedGrid(for: orientation)
        let size = Self.cellSize
        XCTAssertEqual(image.width, grid[0].count * size, "width, orientation \(orientation)", file: file, line: line)
        XCTAssertEqual(image.height, grid.count * size, "height, orientation \(orientation)", file: file, line: line)
        guard image.width == grid[0].count * size, image.height == grid.count * size else { return }

        let pixels = try rgba(of: image)
        for (row, names) in grid.enumerated() {
            for (col, name) in names.enumerated() {
                let x = col * size + size / 2
                let y = row * size + size / 2
                let i = (y * image.width + x) * 4
                let expected = Self.colorByName[name]!
                let ok = abs(Int(pixels[i]) - Int(expected.r)) <= tolerance
                    && abs(Int(pixels[i + 1]) - Int(expected.g)) <= tolerance
                    && abs(Int(pixels[i + 2]) - Int(expected.b)) <= tolerance
                XCTAssertTrue(
                    ok,
                    "orientation \(orientation) cell (\(row),\(col)) expected \(name)=\(expected) got (\(pixels[i]),\(pixels[i + 1]),\(pixels[i + 2]))",
                    file: file, line: line)
            }
        }
    }

    // MARK: - Loader

    func test_loadUpright_allEightOrientations_png() throws {
        for orientation in 1...8 {
            let url = try writeFixture(orientation: orientation, type: .png)
            let image = try OrientedImageLoader.loadUpright(from: url)
            try assertUpright(image, orientation: orientation, tolerance: 2)
        }
    }

    func test_loadUpright_allEightOrientations_jpeg() throws {
        for orientation in 1...8 {
            let url = try writeFixture(orientation: orientation, type: .jpeg)
            XCTAssertEqual(OrientedImageLoader.orientation(of: url).rawValue, UInt32(orientation))
            let image = try OrientedImageLoader.loadUpright(from: url)
            try assertUpright(image, orientation: orientation, tolerance: 24)
        }
    }

    func test_loadUpright_missingOrientationTag_isUnchanged() throws {
        let url = tempDir.appendingPathComponent("plain.png")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try makeStoredImage(), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let image = try OrientedImageLoader.loadUpright(from: url)
        try assertUpright(image, orientation: 1, tolerance: 2)
    }

    func test_loadUpright_invalidFile_throwsInvalidImage() throws {
        let url = tempDir.appendingPathComponent("notanimage.jpg")
        try Data("nope".utf8).write(to: url)
        XCTAssertThrowsError(try OrientedImageLoader.loadUpright(from: url))
    }

    // MARK: - FrameProcessor end-to-end

    func test_process_bakesOrientation_andResetsTagToUp() async throws {
        let processor = FrameProcessor()
        for orientation in [1, 2, 3, 5, 6, 7, 8] {
            let input = try writeFixture(orientation: orientation, type: .png)
            let output = tempDir.appendingPathComponent("out\(orientation).png")
            var config = ProcessingConfig(layers: [])
            config.outputFormat = .png
            try await processor.process(input: input, output: output, config: config)

            XCTAssertEqual(OrientedImageLoader.orientation(of: output), .up, "output tag, orientation \(orientation)")
            // Loading the output (orientation .up) gives raw pixels — they must already be upright.
            let image = try OrientedImageLoader.loadUpright(from: output)
            try assertUpright(image, orientation: orientation, tolerance: 2)
        }
    }

    func test_previewCGImage_isUprightForOrientedSource() async throws {
        let processor = FrameProcessor()
        let input = try writeFixture(orientation: 6, type: .png)
        let image = try await processor.previewCGImage(for: input, config: ProcessingConfig(layers: []))
        try assertUpright(image, orientation: 6, tolerance: 2)
    }

    func test_process_userRotationComposesAfterExifOrientation() async throws {
        let processor = FrameProcessor()
        // Orientation 6 → upright 16x32 (portrait); +90° user rotation → back to 32x16.
        let input = try writeFixture(orientation: 6, type: .png)
        let output = tempDir.appendingPathComponent("rot.png")
        var config = ProcessingConfig(layers: [])
        config.outputFormat = .png
        try await processor.process(input: input, output: output, config: config, rotation: 90)

        let image = try OrientedImageLoader.loadUpright(from: output)
        XCTAssertEqual(image.width, 4 * Self.cellSize)
        XCTAssertEqual(image.height, 2 * Self.cellSize)
    }

    func test_process_jpegOutput_isUprightWithOrientationOne() async throws {
        let processor = FrameProcessor()
        let input = try writeFixture(orientation: 8, type: .jpeg)
        let output = tempDir.appendingPathComponent("out.jpg")
        var config = ProcessingConfig(layers: [])
        config.outputFormat = .jpeg(quality: 100)
        try await processor.process(input: input, output: output, config: config)

        XCTAssertEqual(OrientedImageLoader.orientation(of: output), .up)
        let image = try OrientedImageLoader.loadUpright(from: output)
        try assertUpright(image, orientation: 8, tolerance: 30)
    }

    func test_process_exportedPixelDimensionsDescribeOutputNotSource() async throws {
        let processor = FrameProcessor()
        // Source claims bogus EXIF dimensions; the output must not copy them.
        let input = try writeFixture(
            orientation: 6, type: .jpeg,
            extraProperties: [kCGImagePropertyExifDictionary as String: [
                kCGImagePropertyExifPixelXDimension as String: 4000,
                kCGImagePropertyExifPixelYDimension as String: 3000
            ]])
        let output = tempDir.appendingPathComponent("dims.jpg")
        var config = ProcessingConfig(layers: [])
        config.outputFormat = .jpeg(quality: 90)
        try await processor.process(input: input, output: output, config: config)

        let source = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
        let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any]
        XCTAssertEqual(exif?[kCGImagePropertyExifPixelXDimension as String] as? Int, 2 * Self.cellSize)
        XCTAssertEqual(exif?[kCGImagePropertyExifPixelYDimension as String] as? Int, 4 * Self.cellSize)
        XCTAssertEqual(props[kCGImagePropertyPixelWidth as String] as? Int, 2 * Self.cellSize)
        XCTAssertEqual(props[kCGImagePropertyPixelHeight as String] as? Int, 4 * Self.cellSize)
    }
}
