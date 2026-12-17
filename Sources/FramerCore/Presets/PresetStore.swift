import Foundation
import CryptoKit

public final class PresetStore {
    private let directory: URL

    /// Default initializer — uses ~/Library/Application Support/Framer/presets/
    public convenience init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Framer/presets", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.init(directory: dir)
    }

    /// Testable initializer with custom directory
    public init(directory: URL) {
        self.directory = directory
    }

    public func save(_ preset: Preset) throws {
        let url = directory.appendingPathComponent("\(preset.id.uuidString).json")
        let data = try JSONEncoder().encode(preset)
        try data.write(to: url, options: .atomic)

        // Retire the legacy file only after its replacement is safe. Match the
        // stored identity, since display names may change or contain path separators.
        // JSON already overrides YAML by ID, so cleanup failure is non-destructive.
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for yamlURL in files where yamlURL.pathExtension == "yaml" {
            let name = yamlURL.deletingPathExtension().lastPathComponent
            if Self.deterministicUUID(from: name) == preset.id {
                try FileManager.default.removeItem(at: yamlURL)
            }
        }
    }

    public func load(id: UUID) throws -> Preset {
        let url = directory.appendingPathComponent("\(id.uuidString).json")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(Preset.self, from: data)
    }

    public func list() throws -> [Preset] {
        let files = try FileManager.default.contentsOfDirectory(at: directory,
                                                                includingPropertiesForKeys: nil)
        var presetsById: [UUID: Preset] = [:]

        // Load YAML presets first (lower priority)
        for url in files where url.pathExtension == "yaml" {
            guard let yaml = try? String(contentsOf: url, encoding: .utf8),
                  let config = try? YAMLConfig.decode(yaml) else { continue }
            let name = url.deletingPathExtension().lastPathComponent
            let id = Self.deterministicUUID(from: name)
            presetsById[id] = Preset(id: id, name: name, config: config)
        }

        // Load JSON presets second (override YAML if same ID).
        // Corrupted files are skipped (not re-thrown) so one bad file
        // doesn't wipe the entire preset list.
        for url in files where url.pathExtension == "json" {
            do {
                let data = try Data(contentsOf: url)
                let preset = try JSONDecoder().decode(Preset.self, from: data)
                presetsById[preset.id] = preset
            } catch {
                // Preserve unreadable or newer-format files for recovery.
                // Listing presets must never delete their original data.
                continue
            }
        }

        return presetsById.values.sorted { $0.name < $1.name }
    }

    public func delete(id: UUID) throws {
        let jsonURL = directory.appendingPathComponent("\(id.uuidString).json")
        var deleted = false
        if FileManager.default.fileExists(atPath: jsonURL.path) {
            try FileManager.default.removeItem(at: jsonURL)
            deleted = true
        }
        // Also check for YAML files with matching deterministic UUID
        if let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for url in files where url.pathExtension == "yaml" {
                let name = url.deletingPathExtension().lastPathComponent
                if Self.deterministicUUID(from: name) == id {
                    try FileManager.default.removeItem(at: url)
                    deleted = true
                }
            }
        }
        if !deleted {
            throw CocoaError(.fileNoSuchFile)
        }
    }

    // MARK: - Import / Export

    /// The directory where presets are stored.
    public var storageDirectory: URL { directory }

    /// Exports a preset as JSON data.
    public func exportData(for preset: Preset) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(preset)
    }

    /// Exports multiple presets as a JSON array.
    public func exportAllData() throws -> Data {
        let presets = try list()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(presets)
    }

    /// Imports presets from JSON data (single preset or array).
    /// Returns the number of presets imported.
    ///
    /// Never overwrites: a preset that collides with an existing one (same ID or
    /// same name) is saved as a copy with a fresh ID and unique name. An exact
    /// duplicate of an existing preset is skipped and not counted.
    @discardableResult
    public func importData(_ data: Data) throws -> Int {
        let presets = try decodeImportData(data)
        var known = try list()
        var imported = 0
        for preset in presets {
            guard let saved = try importPreset(preset, resolution: .keepBoth, among: known) else { continue }
            known.removeAll { $0.id == saved.id }
            known.append(saved)
            imported += 1
        }
        return imported
    }

    // MARK: - Import conflicts

    /// Detects whether saving `incoming` would collide with a preset the user
    /// already has. `existing` is the current `list()` (callers importing a
    /// batch should keep it up to date between saves).
    ///
    /// A collision is the same ID (saving would overwrite that preset), the same
    /// name (case-insensitive, which `presetNameProblem` forbids in the UI), or
    /// an unreadable preset file (JSON or legacy YAML) stored under the ID —
    /// `list()` hides those files but `save()` would overwrite or retire them,
    /// so they are protected too. That check reads the directory itself and is
    /// independent of `existing`: a readable legacy YAML preset can sit next to
    /// an unreadable `<id>.json`, and an unreadable YAML can share the ID.
    public func importConflict(for incoming: Preset, among existing: [Preset]) -> PresetImportConflict? {
        let idMatch = existing.first { $0.id == incoming.id }
        let nameMatch = existing.first { $0.id != incoming.id && Self.namesMatch($0.name, incoming.name) }
        let target = idMatch ?? nameMatch
        let unreadableAtID = hasUnreadableStorage(for: incoming.id)
        // Replace writes under the target's ID, which may differ from the incoming one.
        let unreadableAtTarget = target.map { $0.id != incoming.id && hasUnreadableStorage(for: $0.id) } ?? false
        guard idMatch != nil || nameMatch != nil || unreadableAtID else { return nil }
        let nameConflict = nameMatch != nil || idMatch.map { Self.namesMatch($0.name, incoming.name) } == true
        return PresetImportConflict(
            incoming: incoming,
            existing: target,
            idConflict: idMatch != nil || unreadableAtID,
            nameConflict: nameConflict,
            unreadableStorage: unreadableAtID || unreadableAtTarget
        )
    }

    /// True when a file stored under `id` exists but can't be decoded: an
    /// unreadable `<id>.json`, or a `.yaml` whose deterministic ID is `id`.
    /// These are kept for recovery and must never be overwritten or retired.
    private func hasUnreadableStorage(for id: UUID) -> Bool {
        let fileManager = FileManager.default
        let jsonURL = directory.appendingPathComponent("\(id.uuidString).json")
        var isDirectory: ObjCBool = false
        if fileManager.fileExists(atPath: jsonURL.path, isDirectory: &isDirectory), !isDirectory.boolValue {
            let readable = (try? Data(contentsOf: jsonURL))
                .flatMap { try? JSONDecoder().decode(Preset.self, from: $0) } != nil
            if !readable { return true }
        }
        let files = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == "yaml" {
            guard Self.deterministicUUID(from: url.deletingPathExtension().lastPathComponent) == id else { continue }
            let readable = (try? String(contentsOf: url, encoding: .utf8))
                .flatMap { try? YAMLConfig.decode($0) } != nil
            if !readable { return true }
        }
        return false
    }

    /// Imports one preset, resolving any collision as asked. Returns the preset
    /// that was written, or nil when nothing was (skipped, or an exact duplicate).
    ///
    /// `.replace` only ever overwrites a readable preset the user can see; when
    /// an unreadable file is stored under the ID being written it degrades to
    /// `.keepBoth` (a fresh-ID copy), so recovery data is never altered.
    @discardableResult
    public func importPreset(
        _ incoming: Preset,
        resolution: PresetImportResolution,
        among existing: [Preset]
    ) throws -> Preset? {
        guard let conflict = importConflict(for: incoming, among: existing) else {
            try save(incoming)
            return incoming
        }
        if conflict.isIdentical { return nil }
        switch resolution {
        case .skip:
            return nil
        case .replace where conflict.canReplace:
            let target = conflict.existing!
            let others = existing.filter { $0.id != target.id }
            let replaced = Preset(
                id: target.id,
                name: Self.uniqueName(incoming.name, avoiding: others),
                config: incoming.config
            )
            try save(replaced)
            return replaced
        case .keepBoth, .replace:
            let copy = Self.importedCopy(of: incoming, avoiding: existing)
            try save(copy)
            return copy
        }
    }

    /// A copy of `preset` that cannot collide with `existing`: a fresh ID and a
    /// name made unique ("Name 2", "Name 3", …).
    public static func importedCopy(of preset: Preset, avoiding existing: [Preset]) -> Preset {
        Preset(id: UUID(), name: uniqueName(preset.name, avoiding: existing), config: preset.config)
    }

    /// `name` unchanged if free, otherwise "name 2", "name 3", … (case-insensitive).
    public static func uniqueName(_ name: String, avoiding existing: [Preset]) -> String {
        let base = name.trimmingCharacters(in: .whitespacesAndNewlines)
        func taken(_ candidate: String) -> Bool {
            existing.contains { namesMatch($0.name, candidate) }
        }
        guard taken(base) else { return name }
        var counter = 2
        while taken("\(base) \(counter)") { counter += 1 }
        return "\(base) \(counter)"
    }

    private static func namesMatch(_ lhs: String, _ rhs: String) -> Bool {
        lhs.trimmingCharacters(in: .whitespacesAndNewlines)
            .localizedCaseInsensitiveCompare(rhs.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
    }

    /// Decodes the single-preset and preset-array formats accepted by `importData`.
    /// Callers that need partial-success reporting can save the returned presets individually.
    public func decodeImportData(_ data: Data) throws -> [Preset] {
        let payload = try JSONDecoder().decode(PresetImportPayload.self, from: data)
        return payload.presets
    }

    private enum PresetImportPayload: Decodable {
        case single(Preset)
        case multiple([Preset])

        init(from decoder: Decoder) throws {
            if var container = try? decoder.unkeyedContainer() {
                var presets: [Preset] = []
                while !container.isAtEnd {
                    presets.append(try container.decode(Preset.self))
                }
                self = .multiple(presets)
            } else {
                self = .single(try Preset(from: decoder))
            }
        }

        var presets: [Preset] {
            switch self {
            case .single(let preset): [preset]
            case .multiple(let presets): presets
            }
        }
    }

    /// Creates a deterministic UUID from a name string (for stable YAML preset identity).
    private static func deterministicUUID(from name: String) -> UUID {
        let hash = Insecure.MD5.hash(data: Data(name.utf8))
        let bytes = Array(hash)
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3],
                           bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11],
                           bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    /// Writes default preset YAML files if the presets directory contains no .yaml files.
    @discardableResult
    public func initializeDefaults() -> Bool {
        guard let contents = try? FileManager.default.contentsOfDirectory(at: directory,
                                                                          includingPropertiesForKeys: nil) else {
            return false
        }
        let hasYAML = contents.contains { $0.pathExtension == "yaml" }
        if hasYAML { return false }

        do {
            for (name, config) in Self.defaultDefinitions {
                let yaml = try YAMLConfig.encode(config)
                let fileURL = directory.appendingPathComponent("\(name).yaml")
                try yaml.write(to: fileURL, atomically: true, encoding: .utf8)
            }
        } catch {
            return false
        }
        return true
    }

    // MARK: - Built-in presets

    /// The curated "framing" built-ins (border, padding, caption — no shader or
    /// GPU look), in the order a newcomer should meet them, simplest first.
    /// Every other built-in is an effect preset. Both are derived from
    /// `defaultDefinitions`, so adding a default never needs a second list.
    public static let framingPresetNames = ["minimal", "film", "print 10x15", "instagram", "dark gradient"]

    /// Names of every default preset `initializeDefaults()` writes.
    public static var builtInPresetNames: [String] { defaultDefinitions.map(\.0) }

    /// Names of the built-in effect presets (every default that isn't framing).
    public static var effectPresetNames: [String] {
        builtInPresetNames.filter { !framingPresetNames.contains($0) }
    }

    /// Identities of the framing built-ins, in `framingPresetNames` order.
    public static let framingPresetIDs: [UUID] = framingPresetNames.map(deterministicUUID(from:))

    /// Identities of all built-in presets. A built-in keeps its identity when
    /// renamed or updated, so use this rather than names to recognise them.
    public static let builtInPresetIDs: Set<UUID> = Set(defaultDefinitions.map { deterministicUUID(from: $0.0) })

    public static func isBuiltIn(_ preset: Preset) -> Bool { builtInPresetIDs.contains(preset.id) }

    public static func isFramingBuiltIn(_ preset: Preset) -> Bool { framingPresetIDs.contains(preset.id) }

    private static let defaultDefinitions: [(String, ProcessingConfig)] = [
            // Clean white border with EXIF caption
            ("film", ProcessingConfig(
                outputFormat: .jpeg(quality: 95),
                layers: [
                    .border(BorderLayerParams(thickness: .pixels(8), color: .white)),
                    .padding(PaddingLayerParams(thickness: 160, fill: .color(.white))),
                    .caption(CaptionLayerParams(
                        mode: .template("{{camera}}  {{focal}}  {{aperture}}  {{shutter}}  {{iso}}"),
                        fontName: "Courier New",
                        fontSize: .auto,
                        fontColor: CodableColor(unchecked: "#444444"),
                        alignment: .center,
                        position: .bottom
                    ))
                ]
            )),
            // 4:5 canvas with dominant color fill, gear caption
            ("instagram", ProcessingConfig(
                outputFormat: .jpeg(quality: 95),
                layers: [
                    .border(BorderLayerParams(thickness: .pixels(4), color: .white)),
                    .canvas(CanvasLayerParams(width: 1080, height: 1350, fill: .dominantColor())),
                    .caption(CaptionLayerParams(
                        mode: .template("{{camera}} | {{lens}}"),
                        fontName: "Courier New",
                        fontSize: .auto,
                        fontColor: .white,
                        alignment: .center,
                        position: .bottom
                    ))
                ]
            )),
            // Thin border, no caption
            ("minimal", ProcessingConfig(
                layers: [
                    .border(BorderLayerParams(thickness: .pixels(12), color: .white)),
                ]
            )),
            // Print-ready 10x15cm at 300dpi with date caption
            ("print 10x15", ProcessingConfig(
                outputFormat: .jpeg(quality: 100),
                layers: [
                    .border(BorderLayerParams(thickness: .pixels(20), color: .white)),
                    .canvas(CanvasLayerParams(width: 1772, height: 1181, fill: .color(.white))),
                    .caption(CaptionLayerParams(
                        mode: .template(" - {{mon}} '{{year2}} -"),
                        fontName: "Courier New",
                        fontSize: .auto,
                        fontStyle: .bold,
                        fontColor: CodableColor(unchecked: "#333333"),
                        alignment: .center,
                        position: .bottom
                    ))
                ]
            )),
            // Dark background with gradient fill
            ("dark gradient", ProcessingConfig(
                outputFormat: .jpeg(quality: 95),
                layers: [
                    .border(BorderLayerParams(thickness: .pixels(4), color: .black)),
                    .padding(PaddingLayerParams(thickness: 180, fill: .gradientRadial())),
                    .caption(CaptionLayerParams(
                        mode: .template("{{camera}}  {{focal}}"),
                        fontName: "Courier New",
                        fontSize: .auto,
                        fontColor: CodableColor(unchecked: "#CCCCCC"),
                        alignment: .center,
                        position: .bottom
                    ))
                ]
            )),
            ("Shader ASCII", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .shader(ShaderLayerParams(
                        style: .ascii,
                        intensity: 1.0,
                        params: .ascii(ASCIIShaderParams(
                            cellSize: 8,
                            edgeBias: 0.45,
                            colorMode: .dominantTwoTone(flipped: false, saturationShift: 8, lightnessShift: -6),
                            invert: false
                        ))
                    ))
                ]
            )),
            ("Shader Crimewave", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .shader(ShaderLayerParams(
                        style: .ascii,
                        intensity: 1.0,
                        params: .ascii(ASCIIShaderParams(
                            cellSize: 8,
                            edgeBias: 0.2,
                            colorMode: .manual(
                                foreground: (try? CodableColor(hex: "#FF9760")) ?? .white,
                                background: (try? CodableColor(hex: "#110302")) ?? .black
                            ),
                            invert: false,
                            exposure: 1.78,
                            attenuation: 2.712
                        ))
                    ))
                ]
            )),
            ("Shader Narc", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .shader(ShaderLayerParams(
                        style: .narc,
                        intensity: 1.0,
                        params: .narc(NarcShaderParams())
                    ))
                ]
            )),
            ("Shader Shiba", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .shader(ShaderLayerParams(
                        style: .shiba,
                        intensity: 1.0,
                        params: .shiba(ShibaShaderParams())
                    ))
                ]
            )),
            ("Shader Pixel Sort", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .shader(ShaderLayerParams(
                        style: .pixelSort,
                        intensity: 1.0,
                        params: .pixelSort(PixelSortShaderParams(threshold: 0.1, direction: .horizontal, span: 24, amount: 1.0))
                    ))
                ]
            )),
            ("Shader Ceiling", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .shader(ShaderLayerParams(
                        style: .pixelSort,
                        intensity: 1.0,
                        params: .pixelSort(PixelSortShaderParams(
                            threshold: 0.19,
                            direction: .horizontal,
                            span: 256,
                            amount: 1.0
                        ))
                    ))
                ]
            )),
            ("Shader Distant Past", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .shader(ShaderLayerParams(
                        style: .distantPast,
                        intensity: 1.0,
                        params: .distantPast(DistantPastShaderParams())
                    ))
                ]
            )),
            ("Shader CRT", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .shader(ShaderLayerParams(
                        style: .crt,
                        intensity: 1.0,
                        params: .crt(CRTShaderParams())
                    ))
                ]
            )),
            ("Shader Halftone", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .shader(ShaderLayerParams(
                        style: .halftone,
                        intensity: 1.0,
                        params: .halftone(HalftoneShaderParams())
                    ))
                ]
            )),
            ("Shader Kuwahara", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .shader(ShaderLayerParams(
                        style: .kuwahara,
                        intensity: 1.0,
                        params: .kuwahara(KuwaharaShaderParams())
                    ))
                ]
            )),
            ("GPU ASCII Matrix", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .gpuEffect(GPUEffectLayerParams(
                        kind: .matrixRain,
                        params: .textCell(
                            common: .init(brightness: 0.02, contrast: 1.1, saturation: 0.9, hueRotation: 0.0, gamma: 1.0),
                            geometry: .init(scale: 1.0, spacing: 2.0, outputWidth: 240),
                            color: .init(mode: .foregroundBackground, backgroundIntensity: 0.18),
                            textCell: .init(characterSet: .classicASCII, variant: .matrixRain)
                        )
                    ))
                ]
            )),
            ("GPU Halftone Print", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .gpuEffect(GPUEffectLayerParams(
                        kind: .halftone,
                        params: .printSampling(
                            common: .init(brightness: 0.0, contrast: 1.15, saturation: 1.0, hueRotation: 0.0, gamma: 1.0),
                            geometry: .init(scale: 0.9, spacing: 3.0, outputWidth: 240),
                            color: .init(mode: .source, backgroundIntensity: 0.0),
                            printSampling: .init(variant: .halftone, sampleDensity: 0.7, threshold: 0.4)
                        )
                    ))
                ]
            )),
            ("GPU Wave Field", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .gpuEffect(GPUEffectLayerParams(
                        kind: .waveLines,
                        params: .edgeField(
                            common: .init(brightness: 0.0, contrast: 1.0, saturation: 1.1, hueRotation: 0.06, gamma: 1.0),
                            geometry: .init(scale: 1.2, spacing: 4.0, outputWidth: 240),
                            color: .init(mode: .palette, backgroundIntensity: 0.2),
                            edgeField: .init(variant: .waveLines, lineStrength: 0.5, fieldIntensity: 0.9)
                        )
                    ))
                ]
            )),
            ("GPU VHS Static", ProcessingConfig(
                outputFormat: .png,
                layers: [
                    .gpuEffect(GPUEffectLayerParams(
                        kind: .vhs,
                        params: .glitch(
                            common: .init(brightness: 0.0, contrast: 1.2, saturation: 1.0, hueRotation: 0.0, gamma: 1.0),
                            geometry: .init(scale: 1.0, spacing: 2.0, outputWidth: 240),
                            color: .init(mode: .foregroundBackground, backgroundIntensity: 0.08),
                            glitch: .init(variant: .vhs, amount: 0.75, threshold: 0.5)
                        )
                    ))
                ]
            )),
    ]
}

// MARK: - Import conflict types

/// How to resolve an import that collides with an existing preset.
public enum PresetImportResolution: Equatable, Sendable {
    /// Save the incoming preset as a copy (fresh ID, unique name). Nothing is overwritten.
    case keepBoth
    /// Overwrite the existing preset with the incoming settings.
    case replace
    /// Do not import the incoming preset.
    case skip
}

/// A collision between an incoming preset and the user's library.
public struct PresetImportConflict: Equatable, Sendable {
    public let incoming: Preset
    /// The readable preset that would be overwritten or duplicated. Nil when the
    /// only thing at `incoming.id` is an unreadable file kept for recovery.
    public let existing: Preset?
    /// Saving `incoming` as-is would write over a file at its ID.
    public let idConflict: Bool
    /// A preset with the same (case-insensitive) name already exists.
    public let nameConflict: Bool
    /// An unreadable file (kept for recovery) is stored under the incoming ID or
    /// the ID a replace would write to. Writing there would overwrite or retire it.
    public let unreadableStorage: Bool

    public init(
        incoming: Preset,
        existing: Preset?,
        idConflict: Bool,
        nameConflict: Bool,
        unreadableStorage: Bool = false
    ) {
        self.incoming = incoming
        self.existing = existing
        self.idConflict = idConflict
        self.nameConflict = nameConflict
        self.unreadableStorage = unreadableStorage
    }

    /// The incoming preset is byte-for-byte what the user already has.
    public var isIdentical: Bool { existing == incoming }

    /// Replace is only offered when there is a visible preset to replace and
    /// replacing it would not touch an unreadable file.
    public var canReplace: Bool { existing != nil && !unreadableStorage }
}

// MARK: - Applying presets

/// Rules for what applying a preset does to the current settings.
///
/// Presets store a whole `ProcessingConfig`, so a naive apply would also replace
/// the user's output choices. "Strip metadata" is a privacy setting: a preset may
/// turn it on, but must never silently turn it off.
public enum PresetApplication {
    /// The config in force after applying `preset` while `current` is active.
    public static func config(applying preset: ProcessingConfig, over current: ProcessingConfig) -> ProcessingConfig {
        var result = preset
        if current.noMetadata { result.noMetadata = true }
        return result
    }

    /// Whether the exported file will carry EXIF metadata.
    public static func keepsMetadata(_ config: ProcessingConfig) -> Bool { !config.noMetadata }
}
