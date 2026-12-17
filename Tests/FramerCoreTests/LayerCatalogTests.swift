import XCTest
@testable import FramerCore

final class LayerCatalogTests: XCTestCase {
    private var ids: [String] { LayerCatalog.entries.map(\.id) }

    func test_entryIDsAreUnique() {
        XCTAssertEqual(ids.count, Set(ids).count, "Duplicate catalogue entry ids: \(ids)")
    }

    func test_titlesAreUnique_soMenuHasNoDuplicateNames() {
        let titles = LayerCatalog.entries.map(\.title)
        XCTAssertEqual(titles.count, Set(titles).count, "Duplicate menu titles: \(titles.sorted())")
    }

    func test_everyShaderStyleAppearsExactlyOnce() {
        for style in ShaderStyle.allCases {
            XCTAssertEqual(ids.filter { $0 == "shader.\(style.rawValue)" }.count, 1, "\(style)")
        }
    }

    func test_everyOverlayKindAppearsExactlyOnce() {
        for kind in OverlayKind.allCases {
            XCTAssertEqual(ids.filter { $0 == "overlay.\(kind.rawValue)" }.count, 1, "\(kind)")
        }
    }

    func test_everyUserFacingGPUEffectAppearsExactlyOnce_exceptDeliberatelyHidden() {
        let expected = GPUEffectKind.userFacingCases.filter { !LayerCatalog.hiddenGPUEffectKinds.contains($0) }
        for kind in expected {
            XCTAssertEqual(ids.filter { $0 == "gpu.\(kind.rawValue)" }.count, 1, "\(kind)")
        }
        let gpuIDs = ids.filter { $0.hasPrefix("gpu.") }
        XCTAssertEqual(gpuIDs.count, expected.count, "No GPU entries beyond the user-facing set")
    }

    func test_hiddenGPUKindsAreAbsent_andPixelSortIsOfferedOnlyAsShader() {
        for kind in LayerCatalog.hiddenGPUEffectKinds {
            XCTAssertFalse(ids.contains("gpu.\(kind.rawValue)"))
        }
        XCTAssertTrue(LayerCatalog.hiddenGPUEffectKinds.contains(.pixelSort))
        XCTAssertEqual(LayerCatalog.entries.filter { $0.title == "Pixel Sort" }.count, 1)
        XCTAssertTrue(ids.contains("shader.pixelSort"))
        // Enum case is preserved (back-compat for presets / YAML).
        XCTAssertTrue(GPUEffectKind.allCases.contains(.pixelSort))
    }

    func test_everyCoreLayerTypeIsOffered() {
        for id in ["aspectRatio", "border", "padding", "canvas", "resize", "orientation", "caption", "dither", "lut", "adaptiveJPEG"] {
            XCTAssertEqual(ids.filter { $0 == id }.count, 1, id)
        }
    }

    func test_adaptiveJPEGIsOfferedInTheExportGroup() throws {
        let entry = try XCTUnwrap(LayerCatalog.entries.first { $0.id == "adaptiveJPEG" })
        XCTAssertEqual(entry.title, "Adaptive JPEG")
        XCTAssertEqual(entry.group, .export)
        XCTAssertEqual(LayerCatalogGroup.export.title, "Export")
        XCTAssertEqual(LayerCatalog.entries(in: .export).map(\.id), ["adaptiveJPEG"])
        XCTAssertEqual(LayerCatalogGroup.allCases.last, .export, "Export is the last submenu")
        guard case .adaptiveJPEG(let params) = entry.makeLayer() else {
            return XCTFail("Expected an adaptive-JPEG layer")
        }
        XCTAssertEqual(params.mode, .balanced)
        XCTAssertEqual(params.targetKB, 1000)
    }

    func test_totalCount() {
        // 10 core + 4 overlay + 12 shader + 11 GPU (12 user-facing minus hidden Pixel Sort).
        XCTAssertEqual(LayerCatalog.entries.count, 10 + 4 + ShaderStyle.allCases.count + 11)
    }

    func test_factoriesProduceTheMatchingLayerCase() {
        for entry in LayerCatalog.entries {
            let layer = entry.makeLayer()
            XCTAssertEqual(LayerCatalog.entryID(for: layer), entry.id, "factory for \(entry.id) built \(layer.label)")
            switch (entry.id, layer) {
            case ("aspectRatio", .aspectRatio), ("border", .border), ("padding", .padding),
                 ("canvas", .canvas), ("resize", .resize), ("orientation", .orientation),
                 ("caption", .caption), ("dither", .dither), ("lut", .lut),
                 ("adaptiveJPEG", .adaptiveJPEG):
                break
            case (let id, .overlay(let p)) where id.hasPrefix("overlay."):
                XCTAssertEqual(id, "overlay.\(p.kind.rawValue)")
            case (let id, .shader(let p)) where id.hasPrefix("shader."):
                XCTAssertEqual(id, "shader.\(p.style.rawValue)")
                XCTAssertEqual(entry.title, p.style.label)
            case (let id, .gpuEffect(let p)) where id.hasPrefix("gpu."):
                XCTAssertEqual(id, "gpu.\(p.kind.rawValue)")
                XCTAssertEqual(entry.title, p.kind.label)
                XCTAssertEqual(p.params, p.kind.defaultParameters())
            default:
                XCTFail("Entry \(entry.id) built an unexpected layer: \(layer.label)")
            }
        }
    }

    func test_factoriesMintFreshIDsEachCall() {
        for entry in LayerCatalog.entries {
            XCTAssertNotEqual(entry.makeLayer().id, entry.makeLayer().id, entry.id)
        }
    }

    func test_iconsAreUniqueAcrossMenu() {
        var seen: [String: String] = [:]
        for entry in LayerCatalog.entries {
            if let other = seen[entry.systemImage] {
                XCTFail("\(entry.id) and \(other) share the icon \(entry.systemImage)")
            }
            seen[entry.systemImage] = entry.id
        }
    }

    func test_iconsMatchTheLayerRow() {
        for entry in LayerCatalog.entries {
            XCTAssertEqual(entry.systemImage, entry.makeLayer().iconName, entry.id)
        }
    }

    func test_lightLeakDoesNotUseAWarningStyleSymbol() {
        XCTAssertFalse(OverlayKind.lightLeak.menuIcon.contains("exclamation"))
        XCTAssertNotEqual(OverlayKind.frame.menuIcon, CompositionLayer.lut(LUTLayerParams()).iconName)
    }

    func test_everyEntryHasANonEmptyOneLineSummary() {
        for entry in LayerCatalog.entries {
            XCTAssertFalse(entry.summary.isEmpty, entry.id)
            XCTAssertFalse(entry.summary.contains("\n"), entry.id)
            XCTAssertLessThanOrEqual(entry.summary.count, 80, "\(entry.id) summary is too long for a tooltip")
        }
    }

    func test_groupsAreOrderedAndEveryGroupIsPopulated() {
        XCTAssertEqual(LayerCatalog.groupedEntries.map(\.group), LayerCatalogGroup.allCases)
        for group in LayerCatalogGroup.allCases {
            XCTAssertFalse(LayerCatalog.entries(in: group).isEmpty, group.title)
        }
        // `entries` is already in group order.
        let flattened = LayerCatalog.groupedEntries.flatMap(\.entries).map(\.id)
        XCTAssertEqual(flattened, ids)
    }

    func test_entryLookupForExistingLayers() {
        XCTAssertEqual(LayerCatalog.entry(for: .border(BorderLayerParams()))?.title, "Border")
        XCTAssertEqual(LayerCatalog.entry(for: ShaderStyle.crt.makeDefaultLayer())?.title, "CRT")
        // A legacy bucket pixel sort still renders but is not an Add-menu entry.
        XCTAssertNil(LayerCatalog.entry(for: GPUEffectKind.pixelSort.makeDefaultLayer()))
    }
}
