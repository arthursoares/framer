import XCTest
@testable import FramerCore

/// Adaptive JPEG ("Optimize JPEG") is an Output setting on `ProcessingConfig`.
/// v3.1.0 stored it as a layer; those layers must keep decoding and migrate
/// into the setting (house rule: legacy decoding never breaks).
final class AdaptiveJPEGSettingTests: XCTestCase {

    // MARK: - Params model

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

    func test_mode_rawValuesLabelsAndCaseOrder() {
        XCTAssertEqual(AdaptiveJPEGMode.allCases, [.preserve, .balanced, .compact, .targetSize])
        XCTAssertEqual(AdaptiveJPEGMode.allCases.map(\.rawValue),
                       ["preserve", "balanced", "compact", "targetSize"])
        XCTAssertEqual(AdaptiveJPEGMode.allCases.map(\.label),
                       ["Preserve", "Balanced", "Compact", "Target Size"])
    }

    func test_choices_offPlusEveryMode_withCopyLabels() {
        XCTAssertEqual(JPEGCompressionChoice.allCases, [.off, .preserve, .balanced, .compact, .targetSize])
        XCTAssertEqual(JPEGCompressionChoice.allCases.map(\.label),
                       ["Off", "Preserve", "Balanced", "Compact", "Target Size"])
        XCTAssertNil(JPEGCompressionChoice.off.mode)
        for mode in AdaptiveJPEGMode.allCases {
            XCTAssertEqual(JPEGCompressionChoice(mode: mode).mode, mode)
        }
    }

    func test_summaries_useFinalCopy() {
        XCTAssertEqual(AdaptiveJPEGLayerParams(mode: .balanced).summary, "Optimized (Balanced)")
        XCTAssertEqual(AdaptiveJPEGLayerParams(mode: .preserve).summary, "Optimized (Preserve)")
        XCTAssertEqual(AdaptiveJPEGLayerParams(mode: .targetSize, targetKB: 800).summary, "Target ~800 KB")
        XCTAssertEqual(AdaptiveJPEGCopy.exportSummary(quality: 92, policy: "Optimized (Balanced)"),
                       "JPEG 92% · Optimized (Balanced)")
    }

    func test_footnotes_targetSizeHasItsOwn() {
        XCTAssertEqual(AdaptiveJPEGCopy.footnote(for: .balanced),
                       "Applies on export only, not in preview. JPEG Quality sets the upper limit.")
        XCTAssertEqual(AdaptiveJPEGCopy.footnote(for: .targetSize),
                       "Best-effort target (1 KB = 1000 bytes, including metadata). Exports may exceed it.")
        XCTAssertEqual(AdaptiveJPEGCopy.footnote(for: .compact), AdaptiveJPEGCopy.footnote(for: .preserve))
    }

    // MARK: - Setting on ProcessingConfig

    func test_defaultConfig_isOff() {
        let config = ProcessingConfig.default
        XCTAssertNil(config.jpegOptimization)
        XCTAssertNil(config.adaptiveJPEG)
        XCTAssertEqual(config.jpegCompressionChoice, .off)
    }

    func test_effectivePolicy_followsFormatAndEnabled() {
        var config = ProcessingConfig(outputFormat: .jpeg(quality: 90))
        config.jpegOptimization = AdaptiveJPEGLayerParams(mode: .compact)
        XCTAssertEqual(config.adaptiveJPEG?.mode, .compact)

        config.outputFormat = .png
        XCTAssertNil(config.adaptiveJPEG, "PNG export is never optimized")
        XCTAssertEqual(config.jpegOptimization?.mode, .compact, "the choice is remembered across a format switch")

        config.outputFormat = .jpeg(quality: 90)
        config.jpegOptimization = AdaptiveJPEGLayerParams(enabled: false, mode: .compact)
        XCTAssertNil(config.adaptiveJPEG)
        XCTAssertEqual(config.jpegCompressionChoice, .off)
    }

    func test_controlMutations_keepTargetBudgetAcrossModes_andOffClears() {
        var config = ProcessingConfig.default
        config.setJPEGTargetKB(300) // no-op while Off
        XCTAssertNil(config.jpegOptimization)
        XCTAssertEqual(config.jpegTargetKB, 1000)

        config.setJPEGCompression(.targetSize)
        config.setJPEGTargetKB(300)
        XCTAssertEqual(config.jpegCompressionChoice, .targetSize)
        XCTAssertEqual(config.jpegTargetKB, 300)

        config.setJPEGCompression(.compact)
        XCTAssertEqual(config.jpegCompressionChoice, .compact)
        XCTAssertEqual(config.jpegTargetKB, 300, "switching modes keeps the typed budget")

        config.setJPEGTargetKB(Int.max)
        XCTAssertEqual(config.jpegTargetKB, AdaptiveJPEGLayerParams.targetKBRange.upperBound)

        config.setJPEGCompression(.off)
        XCTAssertNil(config.jpegOptimization)
    }

    // MARK: - JSON (ProcessingConfig / Preset)

    private func jsonRoundTrip(_ config: ProcessingConfig) throws -> ProcessingConfig {
        try JSONDecoder().decode(ProcessingConfig.self, from: JSONEncoder().encode(config))
    }

    func test_json_newKeyRoundTripsEveryMode() throws {
        for mode in AdaptiveJPEGMode.allCases {
            var config = ProcessingConfig(layers: [.border(BorderLayerParams())])
            config.jpegOptimization = AdaptiveJPEGLayerParams(mode: mode, targetKB: 321)
            let decoded = try jsonRoundTrip(config)
            XCTAssertEqual(decoded, config, "\(mode)")
            XCTAssertEqual(decoded.jpegOptimization?.mode, mode)
            XCTAssertEqual(decoded.jpegOptimization?.targetKB, 321)
        }
    }

    func test_json_offWritesNoKey_andNoAdaptiveLayerIsAdded() throws {
        let data = try JSONEncoder().encode(ProcessingConfig.default)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(json.contains("jpegOptimization"), json)
        XCTAssertFalse(json.contains("adaptiveJPEG"), json)
        XCTAssertNil(try jsonRoundTrip(.default).jpegOptimization)
    }

    /// The v3.1.0 on-disk shape: a layer, and no `jpegOptimization` key.
    private func legacyJSON(layers: [CompositionLayer]) throws -> Data {
        try JSONEncoder().encode(ProcessingConfig(layers: layers))
    }

    func test_json_legacyEnabledLayerMigratesToSetting_andLayerIsRemoved() throws {
        let legacy = AdaptiveJPEGLayerParams(mode: .targetSize, targetKB: 640)
        let data = try legacyJSON(layers: [
            .border(BorderLayerParams()),
            .adaptiveJPEG(legacy),
            .padding(PaddingLayerParams())
        ])
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"adaptiveJPEG\""), "fixture must be legacy-shaped")

        let decoded = try JSONDecoder().decode(ProcessingConfig.self, from: data)
        XCTAssertEqual(decoded.jpegOptimization, legacy)
        XCTAssertEqual(decoded.adaptiveJPEG?.targetKB, 640)
        XCTAssertEqual(decoded.layers?.count, 2)
        XCTAssertFalse(decoded.layers?.contains { if case .adaptiveJPEG = $0 { true } else { false } } ?? true)
        guard case .border? = decoded.layers?.first, case .padding? = decoded.layers?.last else {
            return XCTFail("Neighbouring layers or their order changed: \(String(describing: decoded.layers))")
        }
    }

    func test_json_legacyDisabledOnlyLayerMeansOff_andIsRemoved() throws {
        let data = try legacyJSON(layers: [
            .border(BorderLayerParams()),
            .adaptiveJPEG(AdaptiveJPEGLayerParams(enabled: false, mode: .compact))
        ])
        let decoded = try JSONDecoder().decode(ProcessingConfig.self, from: data)
        XCTAssertNil(decoded.jpegOptimization)
        XCTAssertNil(decoded.adaptiveJPEG)
        XCTAssertEqual(decoded.layers?.count, 1)
    }

    func test_json_multipleLegacyLayers_lastEnabledWins() throws {
        let winner = AdaptiveJPEGLayerParams(mode: .compact)
        let data = try legacyJSON(layers: [
            .adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .preserve)),
            .adaptiveJPEG(winner),
            .adaptiveJPEG(AdaptiveJPEGLayerParams(enabled: false, mode: .balanced))
        ])
        let decoded = try JSONDecoder().decode(ProcessingConfig.self, from: data)
        XCTAssertEqual(decoded.jpegOptimization, winner)
        XCTAssertEqual(decoded.layers, [], "every legacy layer is stripped; an empty stack stays empty, not nil")
    }

    func test_json_keyPresentWinsOverLegacyLayer() throws {
        let setting = AdaptiveJPEGLayerParams(mode: .preserve)
        var config = ProcessingConfig(layers: [.adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .compact))])
        config.jpegOptimization = setting
        let decoded = try jsonRoundTrip(config)
        XCTAssertEqual(decoded.jpegOptimization, setting)
        XCTAssertEqual(decoded.layers, [])
    }

    func test_json_explicitNullKeyIsOff_evenWithALegacyLayer() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: legacyJSON(layers: [
            .border(BorderLayerParams()),
            .adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .compact))
        ])) as? [String: Any])
        object["jpegOptimization"] = NSNull()
        let decoded = try JSONDecoder().decode(ProcessingConfig.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(decoded.jpegOptimization)
        XCTAssertNil(decoded.adaptiveJPEG)
        XCTAssertEqual(decoded.layers?.count, 1, "the legacy layer is still stripped")
    }

    func test_inMemoryLegacyLayer_stillDrivesTheExportPolicy() {
        let legacy = AdaptiveJPEGLayerParams(mode: .compact)
        var config = ProcessingConfig(outputFormat: .jpeg(quality: 90), layers: [
            .adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .preserve)),
            .adaptiveJPEG(legacy),
            .adaptiveJPEG(AdaptiveJPEGLayerParams(enabled: false, mode: .balanced))
        ])
        XCTAssertEqual(config.adaptiveJPEG, legacy, "last enabled legacy layer, as in v3.1.0")

        config.jpegOptimization = AdaptiveJPEGLayerParams(mode: .preserve)
        XCTAssertEqual(config.adaptiveJPEG?.mode, .preserve, "the setting wins over legacy layers")

        config.jpegOptimization = AdaptiveJPEGLayerParams(enabled: false, mode: .preserve)
        XCTAssertNil(config.adaptiveJPEG, "an explicit disabled setting wins too")

        config.jpegOptimization = nil
        config.outputFormat = .png
        XCTAssertNil(config.adaptiveJPEG)
    }

    func test_json_malformedKeyReadsAsAbsent_insteadOfHidingThePreset() throws {
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(ProcessingConfig.default)) as? [String: Any]
        )
        object["jpegOptimization"] = ["mode": 7]
        let decoded = try JSONDecoder().decode(ProcessingConfig.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(decoded.jpegOptimization)
    }

    func test_json_legacyPresetFileMigratesThroughPreset() throws {
        let preset = Preset(name: "Legacy", config: ProcessingConfig(layers: [
            .adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .balanced))
        ]))
        let decoded = try JSONDecoder().decode(Preset.self, from: JSONEncoder().encode(preset))
        XCTAssertEqual(decoded.config.jpegOptimization?.mode, .balanced)
        XCTAssertEqual(decoded.config.layers, [])
    }

    func test_migrationHelper_isIdempotentAndLeavesNilLayersAlone() {
        XCTAssertEqual(ProcessingConfig.default.migratingLegacyAdaptiveJPEGLayers(), .default)
        let config = ProcessingConfig(layers: [.adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .compact))])
        let once = config.migratingLegacyAdaptiveJPEGLayers()
        XCTAssertEqual(once.migratingLegacyAdaptiveJPEGLayers(), once)
        XCTAssertNil(once.layers?.first)
    }

    // MARK: - Legacy layer type still decodes (Codable of the case itself)

    func test_layerAccessors() {
        var layer = CompositionLayer.adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .targetSize, targetKB: 250))
        XCTAssertEqual(layer.label, "Adaptive JPEG")
        XCTAssertEqual(layer.layerSummary, "Target Size · 250 KB")
        XCTAssertTrue(layer.isEnabled)
        layer.isEnabled = false
        XCTAssertFalse(layer.isEnabled)
    }

    func test_layerJSON_roundtripsEveryMode() throws {
        for mode in AdaptiveJPEGMode.allCases {
            let layer = CompositionLayer.adaptiveJPEG(AdaptiveJPEGLayerParams(
                enabled: false, mode: mode, targetKB: 321
            ))
            let data = try JSONEncoder().encode(layer)
            XCTAssertEqual(try JSONDecoder().decode(CompositionLayer.self, from: data), layer, "\(mode)")
        }
    }

    func test_layerJSON_missingOptionalFields_useDefaults() throws {
        let id = UUID()
        let json = #"{"type":"adaptiveJPEG","params":{"id":"\#(id.uuidString)"}}"#
        let layer = try JSONDecoder().decode(CompositionLayer.self, from: Data(json.utf8))
        XCTAssertEqual(layer, .adaptiveJPEG(AdaptiveJPEGLayerParams(id: id)))
    }

    func test_layerJSON_unknownFutureModeFallsBack_andTargetKBIsClamped() throws {
        let id = UUID()
        let unknown = #"{"type":"adaptiveJPEG","params":{"id":"\#(id.uuidString)","mode":"hyperSqueeze","targetKB":42}}"#
        guard case .adaptiveJPEG(let p) = try JSONDecoder().decode(CompositionLayer.self, from: Data(unknown.utf8)) else {
            return XCTFail("Expected adaptive-JPEG layer")
        }
        XCTAssertEqual(p.mode, .balanced)
        XCTAssertEqual(p.targetKB, 42)

        let huge = #"{"type":"adaptiveJPEG","params":{"id":"\#(id.uuidString)","mode":"targetSize","targetKB":\#(Int.max)}}"#
        guard case .adaptiveJPEG(let big) = try JSONDecoder().decode(CompositionLayer.self, from: Data(huge.utf8)) else {
            return XCTFail("Expected adaptive-JPEG layer")
        }
        XCTAssertEqual(big.targetKB, 1_000_000)
    }

    // MARK: - YAML

    func test_yaml_newKeyParses_andTargetSizeIsSpelledInSnakeCase() throws {
        let yaml = "adaptive_jpeg:\n  mode: target_size\n  target_kb: 800\n"
        let decoded = try YAMLConfig.decode(yaml)
        XCTAssertEqual(decoded.jpegOptimization?.mode, .targetSize)
        XCTAssertEqual(decoded.jpegOptimization?.targetKB, 800)
        XCTAssertNil(decoded.layers)
    }

    func test_yaml_exportEmitsTheNewKey_notALayer_andRoundTripsEveryMode() throws {
        for mode in AdaptiveJPEGMode.allCases {
            var config = ProcessingConfig(layers: [.border(BorderLayerParams())])
            config.jpegOptimization = AdaptiveJPEGLayerParams(mode: mode, targetKB: 750)
            let yaml = try YAMLConfig.encode(config)
            XCTAssertTrue(yaml.contains("adaptive_jpeg:"), yaml)
            XCTAssertFalse(yaml.contains("type: adaptive_jpeg"), yaml)
            XCTAssertTrue(yaml.contains("target_kb: 750"), yaml)
            XCTAssertTrue(yaml.contains(mode == .targetSize ? "mode: target_size" : "mode: \(mode.rawValue)"), yaml)
            let decoded = try YAMLConfig.decode(yaml)
            XCTAssertEqual(decoded.jpegOptimization?.mode, mode)
            XCTAssertEqual(decoded.jpegOptimization?.targetKB, 750)
            XCTAssertEqual(decoded.layers?.count, 1)
        }
    }

    func test_yaml_offEmitsNoKey() throws {
        XCTAssertFalse(try YAMLConfig.encode(.default).contains("adaptive_jpeg"))
    }

    func test_yaml_legacyLayerMapsIntoSetting_andIsRemovedFromLayers() throws {
        let yaml = """
        layers:
          - type: border
            thickness: "10"
          - type: adaptive_jpeg
            mode: target_size
            target_kb: 300
          - type: padding
            thickness: "20"
        """
        let decoded = try YAMLConfig.decode(yaml)
        XCTAssertEqual(decoded.jpegOptimization?.mode, .targetSize)
        XCTAssertEqual(decoded.jpegOptimization?.targetKB, 300)
        XCTAssertEqual(decoded.layers?.count, 2)
        guard case .border? = decoded.layers?.first, case .padding? = decoded.layers?.last else {
            return XCTFail("Layer order or kinds changed: \(String(describing: decoded.layers))")
        }
    }

    func test_yaml_legacyLayer_lastEnabledWins_disabledOnlyMeansOff_missingFieldsDefault() throws {
        let multiple = try YAMLConfig.decode("""
        layers:
          - type: adaptive_jpeg
            mode: preserve
          - type: adaptive_jpeg
            mode: compact
          - type: adaptive_jpeg
            enabled: false
            mode: balanced
        """)
        XCTAssertEqual(multiple.jpegOptimization?.mode, .compact)
        XCTAssertEqual(multiple.layers, [])

        let disabled = try YAMLConfig.decode("layers:\n  - type: adaptive_jpeg\n    enabled: false\n    mode: compact\n")
        XCTAssertNil(disabled.jpegOptimization)
        XCTAssertEqual(disabled.layers, [])

        let bare = try YAMLConfig.decode("layers:\n  - type: adaptive_jpeg\n")
        XCTAssertEqual(bare.jpegOptimization?.mode, .balanced)
        XCTAssertEqual(bare.jpegOptimization?.targetKB, 1000)
    }

    func test_yaml_explicitKeyWinsOverLegacyLayer() throws {
        let decoded = try YAMLConfig.decode("""
        adaptive_jpeg:
          mode: preserve
        layers:
          - type: adaptive_jpeg
            mode: compact
        """)
        XCTAssertEqual(decoded.jpegOptimization?.mode, .preserve)
        XCTAssertEqual(decoded.layers, [])
    }

    func test_yaml_unknownModeFallsBack_andOutOfRangeTargetIsClamped() throws {
        let decoded = try YAMLConfig.decode("adaptive_jpeg:\n  mode: hyper_squeeze\n  target_kb: 99999999\n")
        XCTAssertEqual(decoded.jpegOptimization?.mode, .balanced)
        XCTAssertEqual(decoded.jpegOptimization?.targetKB, 1_000_000)
        XCTAssertEqual(try YAMLConfig.decode("adaptive_jpeg:\n  mode: targetSize\n  target_kb: 300\n").jpegOptimization?.mode,
                       .targetSize, "the Swift raw spelling is accepted too")
    }

    func test_yaml_encodingAConfigThatStillCarriesALegacyLayerNeverWritesALayer() throws {
        let config = ProcessingConfig(layers: [
            .border(BorderLayerParams()),
            .adaptiveJPEG(AdaptiveJPEGLayerParams(mode: .compact))
        ])
        let yaml = try YAMLConfig.encode(config)
        XCTAssertFalse(yaml.contains("type: adaptive_jpeg"), yaml)
        XCTAssertEqual(try YAMLConfig.decode(yaml).jpegOptimization?.mode, .compact)
    }
}
