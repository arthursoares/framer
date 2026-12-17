import Foundation

// MARK: - Effective policy

extension ProcessingConfig {
    /// The Adaptive JPEG policy the export will actually use: the Output
    /// setting (`jpegOptimization`) while the output format is JPEG, else nil.
    /// Encoder call sites read this, never `jpegOptimization` directly, so a
    /// PNG export can never be affected by a remembered JPEG choice.
    public var adaptiveJPEG: AdaptiveJPEGLayerParams? {
        guard case .jpeg = outputFormat else { return nil }
        if let setting = jpegOptimization { return setting.enabled ? setting : nil }
        // A config built in memory can still carry a v3.1.0 legacy layer
        // (decoding strips them); keep its export behavior unchanged.
        for case .adaptiveJPEG(let legacy) in (layers ?? []).reversed() where legacy.enabled {
            return legacy
        }
        return nil
    }

    /// Moves legacy `.adaptiveJPEG` layers (v3.1.0 stored the policy as a
    /// layer) into `jpegOptimization` and removes them from `layers`.
    ///
    /// - An existing `jpegOptimization` wins over any layer, and so does an
    ///   explicit Off (`adoptingLegacyPolicy: false`, e.g. a JSON key that is
    ///   present but null).
    /// - Otherwise the last *enabled* legacy layer becomes the setting; if
    ///   every legacy layer was disabled the setting stays Off.
    /// - Every `.adaptiveJPEG` layer is stripped either way. The enum case
    ///   itself is kept so old JSON presets keep decoding (house rule 3).
    public func migratingLegacyAdaptiveJPEGLayers(adoptingLegacyPolicy: Bool = true) -> ProcessingConfig {
        guard let layers else { return self }
        var legacy: [AdaptiveJPEGLayerParams] = []
        var kept: [CompositionLayer] = []
        for layer in layers {
            if case .adaptiveJPEG(let params) = layer {
                legacy.append(params)
            } else {
                kept.append(layer)
            }
        }
        guard !legacy.isEmpty else { return self }
        var result = self
        if adoptingLegacyPolicy, result.jpegOptimization == nil {
            result.jpegOptimization = legacy.last(where: \.enabled)
        }
        result.layers = kept
        return result
    }
}

extension AdaptiveJPEGLayerParams {
    public var summary: String {
        mode == .targetSize
            ? AdaptiveJPEGCopy.targetSummary(kb: targetKB)
            : AdaptiveJPEGCopy.optimizedSummary(modeLabel: mode.label)
    }
}

// MARK: - Output control model

/// The choices of the Output → JPEG Compression control: Off plus every
/// `AdaptiveJPEGMode`. Shared by the macOS inspector and the iOS Output tab.
public enum JPEGCompressionChoice: Hashable, CaseIterable, Sendable {
    case off, preserve, balanced, compact, targetSize

    public init(mode: AdaptiveJPEGMode?) {
        switch mode {
        case nil: self = .off
        case .preserve?: self = .preserve
        case .balanced?: self = .balanced
        case .compact?: self = .compact
        case .targetSize?: self = .targetSize
        }
    }

    public var mode: AdaptiveJPEGMode? {
        switch self {
        case .off: return nil
        case .preserve: return .preserve
        case .balanced: return .balanced
        case .compact: return .compact
        case .targetSize: return .targetSize
        }
    }

    public var label: String {
        mode?.label ?? AdaptiveJPEGCopy.optionOff
    }
}

extension ProcessingConfig {
    /// What the control shows. Reflects the stored setting even while the
    /// format is PNG (the control is hidden then, but the choice is kept).
    public var jpegCompressionChoice: JPEGCompressionChoice {
        guard let setting = jpegOptimization, setting.enabled else { return .off }
        return JPEGCompressionChoice(mode: setting.mode)
    }

    /// Applies a control selection. Switching between modes keeps the size
    /// budget the user typed; Off clears the setting.
    public mutating func setJPEGCompression(_ choice: JPEGCompressionChoice) {
        guard let mode = choice.mode else {
            jpegOptimization = nil
            return
        }
        var setting = jpegOptimization ?? AdaptiveJPEGLayerParams()
        setting.enabled = true
        setting.mode = mode
        jpegOptimization = setting
    }

    /// The Target Size budget in decimal KB (the default when unset).
    public var jpegTargetKB: Int {
        jpegOptimization?.targetKB ?? AdaptiveJPEGLayerParams.defaultTargetKB
    }

    /// Sets the Target Size budget, clamped to `AdaptiveJPEGLayerParams.targetKBRange`.
    /// No-op while the setting is Off.
    public mutating func setJPEGTargetKB(_ kb: Int) {
        guard var setting = jpegOptimization else { return }
        setting.targetKB = kb // the model clamps on assignment
        jpegOptimization = setting
    }
}

// MARK: - Copy

/// Every user-visible string for the Optimize JPEG (Adaptive JPEG) setting.
/// Keep strings here so copy changes in one place on both platforms.
public enum AdaptiveJPEGCopy {
    // Control
    public static let controlLabel = "Optimize JPEG"
    public static let optionOff = "Off"
    public static let optionPreserve = "Preserve"
    public static let optionBalanced = "Balanced"
    public static let optionCompact = "Compact"
    public static let optionTargetSize = "Target Size"
    public static let controlAccessibilityHint =
        "Chooses a mode or target size to reduce exported JPEG file size within the quality limit."

    // Target Size field
    public static let targetSizeLabel = "Target Size"
    public static let targetSizeUnit = "KB"
    public static let targetSizeAccessibilityLabel = "Target size in kilobytes"

    // The quality slider becomes an upper limit while a mode is on
    public static let qualityLabel = "Quality"
    public static let maxQualityLabel = "Max Quality"
    public static let ceiling = "Sets the upper quality limit."

    // Footnotes: Target Size has its own; every other mode shares one.
    public static let exportOnlyFootnote =
        "Applies on export only, not in preview. JPEG Quality sets the upper limit."
    public static let targetSizeFootnote =
        "Best-effort target (1 KB = 1000 bytes, including metadata). Exports may exceed it."

    public static func footnote(for mode: AdaptiveJPEGMode) -> String {
        mode == .targetSize ? targetSizeFootnote : exportOnlyFootnote
    }

    // Summaries (export bar, multi-preset sheet, preset-apply note)

    /// "Optimized (Balanced)"
    public static func optimizedSummary(modeLabel: String) -> String { "Optimized (\(modeLabel))" }

    /// "Target ~800 KB"
    public static func targetSummary(kb: Int) -> String { "Target ~\(kb) KB" }

    /// "JPEG 92% · Optimized (Balanced)" / "JPEG 92% · Target ~800 KB"
    public static func exportSummary(quality: Int, policy: String) -> String {
        "JPEG \(quality)% · \(policy)"
    }
}
