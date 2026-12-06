import XCTest
@testable import FramerCore

final class LayerListEditingTests: XCTestCase {
    /// Equality ignoring identity: re-mint the copy's id to the original's by
    /// comparing encoded payloads with `id` stripped.
    private func payloadWithoutID(_ layer: CompositionLayer) throws -> NSDictionary {
        let data = try JSONEncoder().encode(layer)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var params = try XCTUnwrap(object["params"] as? [String: Any])
        params.removeValue(forKey: "id")
        object["params"] = params
        return object as NSDictionary
    }

    func test_duplicated_everyCatalogueLayer_hasNewIDAndIdenticalParameters() throws {
        for entry in LayerCatalog.entries {
            let original = entry.makeLayer()
            let copy = try XCTUnwrap(original.duplicated(), entry.id)
            XCTAssertNotEqual(copy.id, original.id, entry.id)
            XCTAssertEqual(LayerCatalog.entryID(for: copy), entry.id)
            XCTAssertEqual(try payloadWithoutID(copy), try payloadWithoutID(original), entry.id)
        }
    }

    func test_duplicated_preservesEditedValuesAndDisabledState() throws {
        var params = BorderLayerParams()
        params.enabled = false
        params.thickness = .percent(7)
        let copy = try XCTUnwrap(CompositionLayer.border(params).duplicated())
        guard case .border(let copied) = copy else { return XCTFail("wrong case") }
        XCTAssertFalse(copied.enabled)
        XCTAssertEqual(copied.thickness, .percent(7))

        var effect = GPUEffectKind.vhs.makeDefaultLayer()
        effect.isEnabled = false
        let effectCopy = try XCTUnwrap(effect.duplicated())
        XCTAssertFalse(effectCopy.isEnabled)
        XCTAssertEqual(effectCopy.label, "VHS")
    }

    func test_compositeSummary_isEmptyAtDefaultsAndForNonEffectLayers() {
        XCTAssertEqual(ShaderStyle.bwFilm.makeDefaultLayer().compositeSummary, "")
        XCTAssertEqual(GPUEffectKind.vhs.makeDefaultLayer().compositeSummary, "")
        XCTAssertEqual(CompositionLayer.border(BorderLayerParams()).compositeSummary, "")
    }

    func test_compositeSummary_showsNonDefaultOpacityAndBlend() {
        var shader = ShaderLayerParams(style: .bwFilm)
        shader.opacity = 0.6
        XCTAssertEqual(CompositionLayer.shader(shader).compositeSummary, "60%")
        shader.blendMode = .multiply
        XCTAssertEqual(CompositionLayer.shader(shader).compositeSummary, "\(LayerBlendMode.multiply.label) 60%")
        shader.opacity = 1.0
        XCTAssertEqual(CompositionLayer.shader(shader).compositeSummary, LayerBlendMode.multiply.label)

        guard case .gpuEffect(var gpu) = GPUEffectKind.dots.makeDefaultLayer() else { return XCTFail() }
        gpu.opacity = 0.25
        XCTAssertEqual(CompositionLayer.gpuEffect(gpu).compositeSummary, "25%")
    }

    func test_duplicateLayer_insertsCopyDirectlyBelowOriginal() {
        let a = CompositionLayer.border(BorderLayerParams())
        let b = CompositionLayer.padding(PaddingLayerParams())
        let c = CompositionLayer.canvas(CanvasLayerParams())
        var layers = [a, b, c]

        let newID = layers.duplicateLayer(id: b.id)

        XCTAssertEqual(layers.count, 4)
        XCTAssertEqual(layers[0].id, a.id)
        XCTAssertEqual(layers[1].id, b.id)
        XCTAssertEqual(layers[2].id, newID)
        XCTAssertEqual(layers[3].id, c.id)
        XCTAssertEqual(layers[2].label, "Padding")
    }

    func test_duplicateLayer_lastLayerAppends_unknownIDIsNoOp() {
        let a = CompositionLayer.border(BorderLayerParams())
        var layers = [a]
        XCTAssertNotNil(layers.duplicateLayer(id: a.id))
        XCTAssertEqual(layers.count, 2)
        XCTAssertNil(layers.duplicateLayer(id: UUID()))
        XCTAssertEqual(layers.count, 2)
    }
}
