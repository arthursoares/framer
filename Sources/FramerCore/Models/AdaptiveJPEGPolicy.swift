import Foundation

extension ProcessingConfig {
    /// Only the last enabled policy applies, once, to the finished composition.
    public var adaptiveJPEG: AdaptiveJPEGLayerParams? {
        guard case .jpeg = outputFormat, let layers else { return nil }
        for case .adaptiveJPEG(let settings) in layers.reversed() where settings.enabled {
            return settings
        }
        return nil
    }
}

extension AdaptiveJPEGLayerParams {
    public var summary: String {
        mode == .targetSize ? "~\(targetKB) KB" : mode.label
    }
}

public enum AdaptiveJPEGLayerStatus: Equatable, Sendable {
    case active, hidden, unusedForPNG, overridden

    public static func resolve(layerID: UUID, isEnabled: Bool, config: ProcessingConfig) -> Self {
        guard isEnabled else { return .hidden }
        guard case .jpeg = config.outputFormat else { return .unusedForPNG }
        return config.adaptiveJPEG?.id == layerID ? .active : .overridden
    }

    public var isUnused: Bool { self == .unusedForPNG || self == .overridden }

    public var note: String? {
        switch self {
        case .active, .hidden: return nil
        case .unusedForPNG: return AdaptiveJPEGCopy.unusedForPNG
        case .overridden: return AdaptiveJPEGCopy.lastEnabledWins
        }
    }
}

public enum AdaptiveJPEGCopy {
    public static let exportOnly = "Applies to JPEG exports only. The preview stays unchanged."
    public static let targetDetail = "Decimal KB. The exported file may exceed the target."
    public static let ceiling = "Sets the quality ceiling."
    public static let lastEnabledWins = "Only the last enabled Adaptive JPEG layer applies."
    public static let unusedForPNG = "Unused while Output is PNG."
}
