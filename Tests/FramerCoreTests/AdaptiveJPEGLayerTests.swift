import XCTest
@testable import FramerCore

final class AdaptiveJPEGLayerTests: XCTestCase {

    // MARK: - Model

    func test_defaults_areBalancedAnd1000KB() {
        let p = AdaptiveJPEGLayerParams()
        XCTAssertTrue(p.enabled)
        XCTAssertEqual(p.mode, .balanced)
        XCTAssertEqual(p.targetKB, 1000)
    }

    func test_targetKB_clampsToRange() {
        XCTAssertEqual(AdaptiveJPEGLayerParams(targetKB: 0).targetKB, 1)
        XCTAssertEqual(AdaptiveJPEGLayerParams(targetKB: -50).targetKB, 1)
        XCTAssertEqual(AdaptiveJPEGLayerParams(targetKB: 1).targetKB, 1)
        XCTAssertEqual(AdaptiveJPEGLayerParams(targetKB: 1_000_000).targetKB, 1_000_000)
        XCTAssertEqual(AdaptiveJPEGLayerParams(targetKB: 5_000_000).targetKB, 1_000_000)
    }

    func test_targetKB_clampsOnMutation_includingIntExtremes() {
        var p = AdaptiveJPEGLayerParams()
        p.targetKB = Int.max
        XCTAssertEqual(p.targetKB, 1_000_000)
        p.targetKB = Int.min
        XCTAssertEqual(p.targetKB, 1)
        p.targetKB = 0
        XCTAssertEqual(p.targetKB, 1)
        p.targetKB = 2_500
        XCTAssertEqual(p.targetKB, 2_500)
        // Int.max at init/decode must also be safe for KB -> bytes.
        XCTAssertEqual(AdaptiveJPEGLayerParams(targetKB: Int.max).targetKB, 1_000_000)
        XCTAssertEqual(AdaptiveJPEGLayerParams(targetKB: Int.min).targetKB, 1)
        let (bytes, overflow) = AdaptiveJPEGLayerParams(targetKB: Int.max).targetKB.multipliedReportingOverflow(by: 1000)
        XCTAssertFalse(overflow)
        XCTAssertEqual(bytes, 1_000_000_000)
    }

    func test_targetKB_clampsOnMutationThroughLayerEnum() {
        var layer = CompositionLayer.adaptiveJPEG(AdaptiveJPEGLayerParams())
        guard case .adaptiveJPEG(var p) = layer else { return XCTFail("case") }
        p.targetKB = Int.max
        layer = .adaptiveJPEG(p)
        guard case .adaptiveJPEG(let after) = layer else { return XCTFail("case") }
        XCTAssertEqual(after.targetKB, 1_000_000)
    }

    func test_mode_rawValuesLabelsAndCaseOrder() {
        XCTAssertEqual(AdaptiveJPEGMode.allCases, [.preserve, .balanced, .compact, .targetSize])
        XCTAssertEqual(AdaptiveJPEGMode.allCases.map(\.rawValue),
                       ["preserve", "balanced", "compact", "targetSize"])
        XCTAssertEqual(AdaptiveJPEGMode.allCases.map(\.label),
                       ["Preserve", "Balanced", "Compact", "Target Size"])
    }

    func test_layerAccessors() {
        var layer = CompositionLayer.adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .targetSize, targetKB: 250))
        XCTAssertEqual(layer.label, "Adaptive JPEG")
        XCTAssertEqual(layer.iconName, "photo.badge.arrow.down")
        XCTAssertEqual(layer.layerSummary, "Target Size · 250 KB")
        XCTAssertTrue(layer.isEnabled)
        layer.isEnabled = false
        XCTAssertFalse(layer.isEnabled)
        guard case .adaptiveJPEG(let p) = layer else { return XCTFail("case changed") }
        XCTAssertFalse(p.enabled)
        XCTAssertEqual(p.targetKB, 250, "toggling enabled must not touch other params")
        XCTAssertEqual(CompositionLayer.adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .compact)).layerSummary, "Compact")
    }

    // MARK: - JSON

    func test_json_roundtripsEveryMode() throws {
        for mode in AdaptiveJPEGMode.allCases {
            let layer = CompositionLayer.adaptiveJPEG(AdaptiveJPEGLayerParams(
                enabled: false, mode: mode, targetKB: 321
            ))
            let data = try JSONEncoder().encode(layer)
            XCTAssertEqual(try JSONDecoder().decode(CompositionLayer.self, from: data), layer, "\(mode)")
        }
    }

    func test_json_usesAdaptiveJPEGTypeKey() throws {
        let data = try JSONEncoder().encode(CompositionLayer.adaptiveJPEG(AdaptiveJPEGLayerParams()))
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(json.contains("\"adaptiveJPEG\""), json)
    }

    func test_json_missingOptionalFields_useDefaults() throws {
        let id = UUID()
        let json = #"{"type":"adaptiveJPEG","params":{"id":"\#(id.uuidString)"}}"#
        let layer = try JSONDecoder().decode(CompositionLayer.self, from: Data(json.utf8))
        XCTAssertEqual(layer, .adaptiveJPEG(AdaptiveJPEGLayerParams(id: id)))
    }

    func test_json_unknownFutureMode_fallsBackInsteadOfThrowing() throws {
        let id = UUID()
        let json = #"{"type":"adaptiveJPEG","params":{"id":"\#(id.uuidString)","mode":"hyperSqueeze","targetKB":42}}"#
        let layer = try JSONDecoder().decode(CompositionLayer.self, from: Data(json.utf8))
        guard case .adaptiveJPEG(let p) = layer else { return XCTFail("Expected adaptive-JPEG layer") }
        XCTAssertEqual(p.mode, .balanced)
        XCTAssertEqual(p.targetKB, 42)
    }

    func test_json_intMaxTargetKB_isClampedOnDecode() throws {
        let id = UUID()
        let json = #"{"type":"adaptiveJPEG","params":{"id":"\#(id.uuidString)","mode":"targetSize","targetKB":\#(Int.max)}}"#
        guard case .adaptiveJPEG(let p) = try JSONDecoder().decode(CompositionLayer.self, from: Data(json.utf8)) else {
            return XCTFail("Expected adaptive-JPEG layer")
        }
        XCTAssertEqual(p.targetKB, 1_000_000)
    }

    func test_json_outOfRangeTargetKB_isClampedOnDecode() throws {
        let id = UUID()
        let json = #"{"type":"adaptiveJPEG","params":{"id":"\#(id.uuidString)","mode":"targetSize","targetKB":-3}}"#
        let layer = try JSONDecoder().decode(CompositionLayer.self, from: Data(json.utf8))
        guard case .adaptiveJPEG(let p) = layer else { return XCTFail("Expected adaptive-JPEG layer") }
        XCTAssertEqual(p.mode, .targetSize)
        XCTAssertEqual(p.targetKB, 1)
    }

    // MARK: - YAML

    func test_yaml_roundtripsEveryMode_andSpellsTargetSizeInSnakeCase() throws {
        for mode in AdaptiveJPEGMode.allCases {
            let config = ProcessingConfig(layers: [
                .adaptiveJPEG(AdaptiveJPEGLayerParams(mode: mode, targetKB: 750))
            ])
            let yaml = try YAMLConfig.encode(config)
            XCTAssertTrue(yaml.contains("adaptive_jpeg"), yaml)
            XCTAssertTrue(yaml.contains("target_kb: 750"), yaml)
            XCTAssertTrue(yaml.contains(mode == .targetSize ? "mode: target_size" : "mode: \(mode.rawValue)"), yaml)
            guard case .adaptiveJPEG(let p)? = try YAMLConfig.decode(yaml).layers?.first else {
                return XCTFail("Expected adaptive-JPEG layer for \(mode)")
            }
            XCTAssertEqual(p.mode, mode)
            XCTAssertEqual(p.targetKB, 750)
            XCTAssertTrue(p.enabled)
        }
    }

    func test_yaml_preservesDisabledState() throws {
        let config = ProcessingConfig(layers: [
            .adaptiveJPEG(AdaptiveJPEGLayerParams(enabled: false, mode: .compact))
        ])
        let decoded = try YAMLConfig.decode(try YAMLConfig.encode(config))
        XCTAssertEqual(decoded.layers?.first?.isEnabled, false)
    }

    func test_yaml_missingFields_useDefaults() throws {
        let decoded = try YAMLConfig.decode("layers:\n  - type: adaptive_jpeg\n")
        guard case .adaptiveJPEG(let p)? = decoded.layers?.first else {
            return XCTFail("Expected adaptive-JPEG layer")
        }
        XCTAssertEqual(p.mode, .balanced)
        XCTAssertEqual(p.targetKB, 1000)
    }

    func test_yaml_unknownMode_fallsBackAndOutOfRangeTargetIsClamped() throws {
        let yaml = "layers:\n  - type: adaptive_jpeg\n    mode: hyper_squeeze\n    target_kb: 99999999\n"
        guard case .adaptiveJPEG(let p)? = try YAMLConfig.decode(yaml).layers?.first else {
            return XCTFail("Expected adaptive-JPEG layer")
        }
        XCTAssertEqual(p.mode, .balanced)
        XCTAssertEqual(p.targetKB, 1_000_000)
    }

    func test_yaml_acceptsSwiftRawValueSpellingForTargetSize() throws {
        let yaml = "layers:\n  - type: adaptive_jpeg\n    mode: targetSize\n    target_kb: 300\n"
        guard case .adaptiveJPEG(let p)? = try YAMLConfig.decode(yaml).layers?.first else {
            return XCTFail("Expected adaptive-JPEG layer")
        }
        XCTAssertEqual(p.mode, .targetSize)
        XCTAssertEqual(p.targetKB, 300)
    }

    func test_yaml_doesNotDisturbNeighbouringLayers() throws {
        let config = ProcessingConfig(layers: [
            .border(BorderLayerParams(thickness: .pixels(12), color: .white)),
            .adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .targetSize, targetKB: 500)),
            .resize(ResizeLayerParams(maxWidth: 800, maxHeight: 600))
        ])
        let decoded = try YAMLConfig.decode(try YAMLConfig.encode(config))
        XCTAssertEqual(decoded.layers?.count, 3)
        guard case .border? = decoded.layers?[0],
              case .adaptiveJPEG(let p)? = decoded.layers?[1],
              case .resize(let r)? = decoded.layers?[2] else {
            return XCTFail("Layer order or kinds changed: \(String(describing: decoded.layers))")
        }
        XCTAssertEqual(p.targetKB, 500)
        XCTAssertEqual(r.maxWidth, 800)
    }
}
