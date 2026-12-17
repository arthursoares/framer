import XCTest
import CoreGraphics
@testable import FramerCore

final class LayerAssetCheckTests: XCTestCase {
    /// Sandbox standing in for the user LUT directory so the developer's real
    /// library is never read or written (same approach as LUTProviderTests).
    private var sandboxURL: URL!
    private var userLUTDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        sandboxURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("framer-layerassetcheck-\(UUID().uuidString)", isDirectory: true)
        userLUTDir = sandboxURL.appendingPathComponent("luts", isDirectory: true)
        try FileManager.default.createDirectory(at: userLUTDir, withIntermediateDirectories: true)
        LUTProvider.userDirectoryOverride = userLUTDir
        LUTProvider.invalidateCache()
    }

    override func tearDown() {
        LUTProvider.userDirectoryOverride = nil
        LUTProvider.invalidateCache()
        if let sandboxURL { try? FileManager.default.removeItem(at: sandboxURL) }
        super.tearDown()
    }

    // MARK: - Helpers

    private func importIdentityLUT(named name: String) throws -> LUTInfo {
        var lines = ["LUT_3D_SIZE 2"]
        for b in 0..<2 { for g in 0..<2 { for r in 0..<2 { lines.append("\(r) \(g) \(b)") } } }
        let source = sandboxURL.appendingPathComponent("\(name).cube")
        try lines.joined(separator: "\n").write(to: source, atomically: true, encoding: .utf8)
        return try LUTProvider.importLUT(from: source)
    }

    private func solidImage(width: Int, height: Int) -> CGImage {
        let ctx = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(srgbRed: 0.8, green: 0.4, blue: 0.2, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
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

    // MARK: - LUT

    func test_missingLUT_isReportedWithLayerIdentityAndNames() {
        let params = LUTLayerParams(lutName: "Teal Dream", lutFileName: "does-not-exist-\(UUID().uuidString)")
        let layers: [CompositionLayer] = [
            .border(BorderLayerParams()),
            .lut(params),
        ]

        let missing = LayerAssetCheck.missingAssets(in: layers)

        XCTAssertEqual(missing, [
            MissingLayerAsset(
                layerID: params.id, layerIndex: 1, kind: .lut,
                reference: params.lutFileName, displayName: "Teal Dream"
            )
        ])
        XCTAssertEqual(missing.first?.id, params.id)
    }

    func test_missingLUT_withoutDisplayName_fallsBackToFileName() {
        let params = LUTLayerParams(lutName: "", lutFileName: "ghost-\(UUID().uuidString)")
        let missing = LayerAssetCheck.missingAssets(in: [.lut(params)])
        XCTAssertEqual(missing.first?.displayName, params.lutFileName)
    }

    func test_resolvableLUT_isNotReported() throws {
        let info = try importIdentityLUT(named: "present-\(UUID().uuidString)")
        let layers: [CompositionLayer] = [.lut(LUTLayerParams(lutName: info.displayName, lutFileName: info.id))]
        XCTAssertTrue(LayerAssetCheck.missingAssets(in: layers).isEmpty)
    }

    func test_unparseableLUTFile_countsAsMissing() throws {
        // The renderer skips a layer whose .cube fails to parse; the check agrees.
        let name = "broken-\(UUID().uuidString)"
        try "not a cube file".write(
            to: userLUTDir.appendingPathComponent("\(name).cube"), atomically: true, encoding: .utf8
        )
        LUTProvider.invalidateCache()
        let missing = LayerAssetCheck.missingAssets(in: [.lut(LUTLayerParams(lutFileName: name))])
        XCTAssertEqual(missing.map(\.kind), [.lut])
        XCTAssertEqual(missing.first?.reference, name)
    }

    // MARK: - Overlay

    func test_missingOverlay_isReported() {
        let params = OverlayLayerParams(overlayName: "frame__nope-\(UUID().uuidString)", kind: .frame)
        let missing = LayerAssetCheck.missingAssets(in: [.overlay(params)])
        XCTAssertEqual(missing, [
            MissingLayerAsset(
                layerID: params.id, layerIndex: 0, kind: .overlay,
                reference: params.overlayName, displayName: params.overlayName
            )
        ])
    }

    func test_resolvableOverlay_isNotReported() throws {
        // Needs a real, decodable overlay (the textures live in Git LFS).
        guard let overlay = TextureFrameProvider.availableOverlays()
            .first(where: { TextureFrameProvider.loadFullImage(for: $0.url) != nil }) else {
            throw XCTSkip("No decodable overlay textures available (git lfs pull?).")
        }
        let params = OverlayLayerParams(overlayName: overlay.id, kind: overlay.kind)
        XCTAssertTrue(LayerAssetCheck.missingAssets(in: [.overlay(params)]).isEmpty)
    }

    // MARK: - Rules shared with the renderer

    func test_disabledLayers_areNotReported() {
        var lut = LUTLayerParams(lutFileName: "ghost-\(UUID().uuidString)")
        lut.enabled = false
        var overlay = OverlayLayerParams(overlayName: "ghost-\(UUID().uuidString)")
        overlay.enabled = false
        XCTAssertTrue(LayerAssetCheck.missingAssets(in: [.lut(lut), .overlay(overlay)]).isEmpty)
    }

    func test_unchosenAsset_emptyName_isNotReported() {
        let layers: [CompositionLayer] = [
            .lut(LUTLayerParams(lutName: "", lutFileName: "")),
            .overlay(OverlayLayerParams(overlayName: "")),
        ]
        XCTAssertTrue(LayerAssetCheck.missingAssets(in: layers).isEmpty)
    }

    func test_nonAssetLayersAndEmptyStack_reportNothing() {
        XCTAssertTrue(LayerAssetCheck.missingAssets(in: []).isEmpty)
        XCTAssertTrue(LayerAssetCheck.missingAssets(in: CompositionLayer.defaultLayers()).isEmpty)
    }

    func test_multipleMissing_keepLayerOrderAndIndices() {
        let a = LUTLayerParams(lutFileName: "ghost-a-\(UUID().uuidString)")
        let b = OverlayLayerParams(overlayName: "ghost-b-\(UUID().uuidString)")
        let c = LUTLayerParams(lutFileName: "ghost-c-\(UUID().uuidString)")
        let layers: [CompositionLayer] = [.lut(a), .border(BorderLayerParams()), .overlay(b), .lut(c)]

        let missing = LayerAssetCheck.missingAssets(in: layers)

        XCTAssertEqual(missing.map(\.layerIndex), [0, 2, 3])
        XCTAssertEqual(missing.map(\.kind), [.lut, .overlay, .lut])
        XCTAssertEqual(missing.map(\.layerID), [a.id, b.id, c.id])
    }

    /// The check must not change rendering: a layer reported missing is still
    /// silently skipped by the renderer (output == input).
    func test_renderingStillSkipsMissingAssets() throws {
        let image = solidImage(width: 32, height: 24)
        let layers: [CompositionLayer] = [
            .lut(LUTLayerParams(lutFileName: "ghost-\(UUID().uuidString)")),
            .overlay(OverlayLayerParams(overlayName: "ghost-\(UUID().uuidString)")),
        ]
        XCTAssertEqual(LayerAssetCheck.missingAssets(in: layers).count, 2)

        let out = try BorderRenderer.applyLayers(
            layers, to: image, sourceImage: image, exif: ExifData()
        ).image
        XCTAssertEqual(out.width, image.width)
        XCTAssertEqual(out.height, image.height)
        XCTAssertTrue(bytes(out) == bytes(image))
    }
}
