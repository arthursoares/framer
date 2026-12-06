import Foundation

/// Pure filename rules for photos that enter and leave the iOS editor.
///
/// Imports keep the original name (`IMG_1234.HEIC`) so the editor can show it
/// and shared output files read as `IMG_1234_framed.jpg` instead of a UUID.
/// Uniqueness on disk is the caller's job: place each file in its own
/// UUID-named directory so two photos with the same name never collide.
public enum ShareFileNaming {
    public static let defaultExportSuffix = "framed"
    static let maxStemLength = 100

    /// A safe on-disk name for an imported photo.
    ///
    /// - Parameters:
    ///   - suggested: the name the picker/asset reported, if any. Directory
    ///     components and characters that are unsafe in file names are dropped.
    ///   - fallbackExtension: extension to use when `suggested` has none
    ///     (typically the picker item's preferred content-type extension).
    ///   - fallbackIndex: 1-based position used for the "Photo N" placeholder
    ///     when no usable name is available.
    public static func importedFileName(
        suggested: String?,
        fallbackExtension: String?,
        fallbackIndex: Int
    ) -> String {
        var base = suggested.map { ($0 as NSString).lastPathComponent } ?? ""
        // ".jpg" is an extension with no name, not a hidden file called "jpg".
        let trimmedBase = base.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBase.hasPrefix("."), !trimmedBase.dropFirst().contains(".") { base = "" }
        let cleaned = sanitize(base)
        let nsCleaned = cleaned as NSString
        var stem = nsCleaned.deletingPathExtension
        var ext = nsCleaned.pathExtension

        if stem.isEmpty {
            // A name made only of an extension (".jpg") or nothing at all.
            stem = "Photo \(max(1, fallbackIndex))"
        }
        if stem.count > maxStemLength {
            stem = String(stem.prefix(maxStemLength))
        }
        if ext.isEmpty {
            ext = sanitize(fallbackExtension ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "."))
        }
        if ext.isEmpty { ext = "jpg" }
        return "\(stem).\(ext)"
    }

    /// Name for a processed file: `<original stem>_<suffix>.<jpg|png>`,
    /// matching the macOS export convention.
    public static func exportFileName(
        sourceName: String,
        format: OutputFormat,
        suffix: String = defaultExportSuffix
    ) -> String {
        let stem = ((sourceName as NSString).lastPathComponent as NSString).deletingPathExtension
        let safeStem = stem.isEmpty ? "Photo" : stem
        let ext = format == .png ? "png" : "jpg"
        return "\(safeStem)_\(suffix).\(ext)"
    }

    private static func sanitize(_ name: String) -> String {
        let unsafe = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let scalars = name.unicodeScalars.map { unsafe.contains($0) ? "_" : Character($0) }
        var result = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        while result.hasPrefix(".") { result.removeFirst() }
        return result
    }
}

/// Output-section semantics shared by the iOS Output controls. Mirrors the
/// macOS inspector: switching to JPEG resets quality to 100, quality is only
/// meaningful for JPEG, and "strip metadata" maps to `noMetadata`.
public enum OutputOptions {
    public static let qualityRange: ClosedRange<Double> = 60...100
    public static let qualityStep: Double = 5

    public static func formatSelection(for format: OutputFormat) -> String {
        format == .png ? "png" : "jpeg"
    }

    public static func applyFormatSelection(_ selection: String, to config: inout ProcessingConfig) {
        let wanted: OutputFormat = selection == "png" ? .png : .jpeg(quality: 100)
        // Re-selecting the active format must not reset a chosen JPEG quality.
        if formatSelection(for: config.outputFormat) == formatSelection(for: wanted) { return }
        config.outputFormat = wanted
    }

    public static func jpegQuality(for format: OutputFormat) -> Double? {
        guard case .jpeg(let quality) = format else { return nil }
        return Double(quality)
    }

    public static func setJPEGQuality(_ quality: Double, on config: inout ProcessingConfig) {
        let clamped = min(max(quality, qualityRange.lowerBound), qualityRange.upperBound)
        config.outputFormat = .jpeg(quality: Int(clamped.rounded()))
    }
}
