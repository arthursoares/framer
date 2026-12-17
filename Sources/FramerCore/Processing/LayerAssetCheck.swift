// Sources/FramerCore/Processing/LayerAssetCheck.swift
import Foundation
import CoreGraphics

// MARK: - Shared resolution

/// The single place that decides whether a layer's external asset (LUT file,
/// overlay texture) can be resolved. `BorderRenderer.applyLayers` renders
/// through these helpers and `LayerAssetCheck` reports through them, so the
/// "will this layer actually render?" answer cannot drift between the two.
enum LayerAssetResolver {
    /// Overlay texture for `name`, or nil when the name is empty, unknown, or
    /// its file cannot be decoded (e.g. an un-pulled Git LFS pointer file).
    /// Decoding goes through `TextureFrameProvider`'s cache, so a render that
    /// follows a check does not pay for the decode twice.
    static func overlayImage(named name: String) -> CGImage? {
        guard !name.isEmpty,
              let url = TextureFrameProvider.overlayURL(forName: name) else { return nil }
        return TextureFrameProvider.loadFullImage(for: url)
    }

    /// Parsed LUT for a `.cube` file name, or nil when the name is empty,
    /// unknown, or the file fails to parse. Cached by `LUTProvider`.
    static func lut(fileName: String) -> LUT3D? {
        guard !fileName.isEmpty else { return nil }
        return LUTProvider.loadLUT(named: fileName)
    }
}

// MARK: - Missing asset report

/// What kind of external asset a layer depends on.
public enum LayerAssetKind: String, Equatable, Sendable {
    case lut
    case overlay
}

/// An enabled layer that references an asset which cannot be resolved. The
/// renderer silently skips such layers; this lets a UI tell the user why the
/// layer appears to do nothing.
public struct MissingLayerAsset: Identifiable, Equatable, Sendable {
    /// Id of the layer's params (`CompositionLayer.id`).
    public let layerID: UUID
    /// Index of the layer in the array that was checked.
    public let layerIndex: Int
    public let kind: LayerAssetKind
    /// The unresolved identifier exactly as stored in the layer: the `.cube`
    /// file name for LUTs, the overlay name for overlays.
    public let reference: String
    /// Human-readable label: the LUT's display name when it has one, else `reference`.
    public let displayName: String

    public var id: UUID { layerID }

    public init(layerID: UUID, layerIndex: Int, kind: LayerAssetKind, reference: String, displayName: String) {
        self.layerID = layerID
        self.layerIndex = layerIndex
        self.kind = kind
        self.reference = reference
        self.displayName = displayName
    }
}

public enum LayerAssetCheck {
    /// Enabled LUT / overlay layers whose asset the renderer cannot resolve,
    /// in layer order.
    ///
    /// Mirrors the renderer's rules exactly (same `LayerAssetResolver`):
    /// - Disabled layers are never reported — they render nothing either way.
    /// - A layer with an empty LUT file name / overlay name is "not chosen
    ///   yet", not "missing", and is not reported.
    ///
    /// Synchronous and may decode an overlay image or parse a `.cube` file on
    /// first use (both are cached and shared with rendering), so call it off
    /// the main thread for large stacks.
    public static func missingAssets(in layers: [CompositionLayer]) -> [MissingLayerAsset] {
        var missing: [MissingLayerAsset] = []
        for (index, layer) in layers.enumerated() {
            guard layer.isEnabled else { continue }
            switch layer {
            case .lut(let params):
                guard !params.lutFileName.isEmpty,
                      LayerAssetResolver.lut(fileName: params.lutFileName) == nil else { continue }
                missing.append(MissingLayerAsset(
                    layerID: params.id,
                    layerIndex: index,
                    kind: .lut,
                    reference: params.lutFileName,
                    displayName: params.lutName.isEmpty ? params.lutFileName : params.lutName
                ))
            case .overlay(let params):
                guard !params.overlayName.isEmpty,
                      LayerAssetResolver.overlayImage(named: params.overlayName) == nil else { continue }
                missing.append(MissingLayerAsset(
                    layerID: params.id,
                    layerIndex: index,
                    kind: .overlay,
                    reference: params.overlayName,
                    displayName: params.overlayName
                ))
            default:
                continue
            }
        }
        return missing
    }
}
