import Foundation

/// How an incoming file is treated by photo import.
public enum PhotoImportKind: Equatable, Sendable {
    /// A format the pipeline can decode (JPEG, PNG, TIFF, HEIC).
    case supported
    /// A camera RAW format. Recognised only so it can be reported clearly;
    /// there is no RAW decoding.
    case raw
    /// Any other recognised image format (WebP, GIF, …) that isn't supported.
    case unsupportedImage
    /// Not an image at all (or an unknown extension).
    case other
}

/// Counts of what happened to the files in one import, plus a short
/// human-readable message for the UI.
public struct PhotoImportSummary: Equatable, Sendable {
    public var added = 0
    public var duplicates = 0
    public var rawSkipped = 0
    public var unsupportedSkipped = 0
    public var unreadable = 0

    public init(
        added: Int = 0,
        duplicates: Int = 0,
        rawSkipped: Int = 0,
        unsupportedSkipped: Int = 0,
        unreadable: Int = 0
    ) {
        self.added = added
        self.duplicates = duplicates
        self.rawSkipped = rawSkipped
        self.unsupportedSkipped = unsupportedSkipped
        self.unreadable = unreadable
    }

    /// Files that were seen but not added.
    public var skippedCount: Int { duplicates + rawSkipped + unsupportedSkipped + unreadable }

    /// True when some files were skipped for a reason the user may want to act on.
    public var hasIssues: Bool { skippedCount > 0 }

    /// True when the import neither added nor skipped anything.
    public var foundNothing: Bool { added == 0 && skippedCount == 0 }

    /// e.g. "Added 12 · 3 RAW files skipped (unsupported)".
    public var message: String {
        if foundNothing { return "No supported photos found" }
        var parts: [String] = []
        parts.append(added > 0 ? "Added \(added) \(added == 1 ? "photo" : "photos")" : "No photos added")
        if rawSkipped > 0 {
            parts.append("\(rawSkipped) RAW \(rawSkipped == 1 ? "file" : "files") skipped (unsupported)")
        }
        if unsupportedSkipped > 0 {
            parts.append("\(unsupportedSkipped) unsupported \(unsupportedSkipped == 1 ? "file" : "files") skipped")
        }
        if duplicates > 0 {
            parts.append("\(duplicates) already in library")
        }
        if unreadable > 0 {
            parts.append("\(unreadable) unreadable")
        }
        return parts.joined(separator: " · ")
    }
}

/// Result of expanding dropped/opened URLs into importable files.
public struct PhotoImportPlan: Equatable, Sendable {
    /// New files to add, in a stable order, with duplicates removed.
    public var files: [URL]
    public var summary: PhotoImportSummary
}

/// Pure(ish) planning for photo import: classifies files by extension, walks
/// folders (bounded, skipping hidden files and packages) and removes duplicates.
public enum PhotoImport {
    public static let supportedExtensions: Set<String> = ["jpg", "jpeg", "png", "tiff", "tif", "heic"]

    public static let rawExtensions: Set<String> = [
        "dng", "cr2", "cr3", "crw", "arw", "sr2", "srf", "nef", "nrw", "orf", "raf",
        "rw2", "rwl", "pef", "srw", "3fr", "erf", "kdc", "dcr", "mrw", "x3f", "iiq", "raw",
    ]

    /// Image formats we recognise but can't import.
    public static let otherImageExtensions: Set<String> = [
        "webp", "gif", "bmp", "avif", "jp2", "jxl", "psd", "heif", "ico", "svg",
    ]

    /// Default recursion limit: files directly in a dropped folder are depth 1.
    public static let defaultMaxDepth = 4

    public static func kind(forPathExtension pathExtension: String) -> PhotoImportKind {
        let ext = pathExtension.lowercased()
        if supportedExtensions.contains(ext) { return .supported }
        if rawExtensions.contains(ext) { return .raw }
        if otherImageExtensions.contains(ext) { return .unsupportedImage }
        return .other
    }

    /// Expands `urls` (files and folders) into the new files to add.
    ///
    /// - Explicitly provided files are always classified; an explicit file with
    ///   an unknown extension counts as unsupported.
    /// - Files found *inside* folders only count as skipped when they look like
    ///   images (RAW or other image formats). Unrelated files (`.txt`, …) are
    ///   ignored silently, as are hidden files and package contents.
    /// - `existing` is the library's current URLs; matches count as duplicates,
    ///   as do repeats within the same import.
    public static func plan(
        urls: [URL],
        existing: Set<URL> = [],
        maxDepth: Int = defaultMaxDepth,
        fileManager: FileManager = .default
    ) -> PhotoImportPlan {
        var summary = PhotoImportSummary()
        var candidates: [URL] = []

        func classify(_ url: URL, explicit: Bool) {
            switch kind(forPathExtension: url.pathExtension) {
            case .supported: candidates.append(url)
            case .raw: summary.rawSkipped += 1
            case .unsupportedImage: summary.unsupportedSkipped += 1
            case .other: if explicit { summary.unsupportedSkipped += 1 }
            }
        }

        for url in urls {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir) else {
                summary.unreadable += 1
                continue
            }
            if isDir.boolValue {
                guard fileManager.isReadableFile(atPath: url.path) else {
                    summary.unreadable += 1
                    continue
                }
                for file in files(in: url, maxDepth: maxDepth, fileManager: fileManager) {
                    classify(file, explicit: false)
                }
            } else if !fileManager.isReadableFile(atPath: url.path) {
                summary.unreadable += 1
            } else {
                classify(url, explicit: true)
            }
        }

        var seen = Set(existing.map(key))
        var files: [URL] = []
        for candidate in candidates {
            if seen.insert(key(candidate)).inserted {
                files.append(candidate)
            } else {
                summary.duplicates += 1
            }
        }
        summary.added = files.count
        return PhotoImportPlan(files: files, summary: summary)
    }

    private static func key(_ url: URL) -> String {
        url.standardizedFileURL.path
    }

    /// Regular files under `folder` up to `maxDepth` levels deep (files directly
    /// in `folder` are depth 1), sorted by path. Hidden files and package
    /// contents are skipped.
    private static func files(in folder: URL, maxDepth: Int, fileManager: FileManager) -> [URL] {
        guard maxDepth > 0,
              let enumerator = fileManager.enumerator(
                at: folder,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
              ) else { return [] }
        var found: [URL] = []
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
            if values?.isDirectory == true {
                // `level` is 1 for direct children, so descend only while the
                // children of this directory (level + 1) stay within the limit.
                if enumerator.level >= maxDepth { enumerator.skipDescendants() }
            } else if values?.isRegularFile == true {
                found.append(url)
            }
        }
        return found.sorted {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
    }
}
