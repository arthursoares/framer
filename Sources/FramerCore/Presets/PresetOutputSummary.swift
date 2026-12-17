import Foundation

/// Describes the *output* settings (format, JPEG quality, EXIF stripping) a
/// preset would change when applied.
///
/// Presets store a whole `ProcessingConfig`, so applying one also replaces the
/// output settings, not just the look. That storage model is deliberate and
/// unchanged (it is part of the on-disk preset format); this type only makes
/// the side effect visible so picking a look can't silently flip PNG → JPEG
/// or toggle EXIF stripping.
public enum PresetOutputSummary {
    /// The phrases for each output setting where `preset` differs from `current`.
    /// Empty when applying the preset leaves the output settings untouched.
    public static func changes(applying preset: ProcessingConfig, over current: ProcessingConfig) -> [String] {
        var phrases: [String] = []
        let next = preset.adaptiveJPEG
        let previous = current.adaptiveJPEG
        // Compare effective output, not the UUID or an inactive size budget.
        let changesPolicy = next?.mode != previous?.mode ||
            (next?.mode == .targetSize && next?.targetKB != previous?.targetKB)
        if preset.outputFormat != current.outputFormat || changesPolicy {
            switch preset.outputFormat {
            case .png:
                phrases.append("PNG")
            case .jpeg(let quality):
                if let next {
                    let mode = CompositionLayer.adaptiveJPEG(next).layerSummary
                    phrases.append("Adaptive JPEG · \(mode) (max \(quality)%)")
                } else {
                    phrases.append("JPEG \(quality)%")
                }
            }
        }
        if preset.noMetadata != current.noMetadata {
            phrases.append(preset.noMetadata ? "strips EXIF" : "keeps EXIF")
        }
        return phrases
    }

    /// A one-line description such as "Sets output: PNG, strips EXIF", or nil
    /// when the preset's output settings already match `current`.
    public static func description(applying preset: ProcessingConfig, over current: ProcessingConfig) -> String? {
        let phrases = changes(applying: preset, over: current)
        guard !phrases.isEmpty else { return nil }
        return "Sets output: " + phrases.joined(separator: ", ")
    }
}
