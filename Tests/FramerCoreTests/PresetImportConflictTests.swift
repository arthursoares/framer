import XCTest
@testable import FramerCore

final class PresetImportConflictTests: XCTestCase {
    var tempDir: URL!

    override func setUp() {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("framer_import_conflict_\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func config(padding: Int) -> ProcessingConfig {
        var config = ProcessingConfig.default
        config.padding = padding
        return config
    }

    // MARK: - Conflict detection

    func test_noConflictForNewIDAndName() throws {
        let store = PresetStore(directory: tempDir)
        let existing = Preset(name: "Film", config: .default)
        try store.save(existing)

        XCTAssertNil(store.importConflict(for: Preset(name: "Other", config: .default), among: [existing]))
    }

    func test_idConflictIsDetectedAndReportsLocalPreset() throws {
        let store = PresetStore(directory: tempDir)
        let local = Preset(name: "Film", config: config(padding: 10))
        try store.save(local)
        let older = Preset(id: local.id, name: "Film", config: config(padding: 99))

        let conflict = try XCTUnwrap(store.importConflict(for: older, among: [local]))
        XCTAssertEqual(conflict.existing, local)
        XCTAssertTrue(conflict.idConflict)
        XCTAssertTrue(conflict.nameConflict)
        XCTAssertFalse(conflict.isIdentical)
        XCTAssertTrue(conflict.canReplace)
    }

    func test_sameNameWithDifferentIDIsAConflict() throws {
        let store = PresetStore(directory: tempDir)
        let local = Preset(name: "Soft Glow", config: .default)
        try store.save(local)

        let conflict = try XCTUnwrap(store.importConflict(
            for: Preset(name: "  soft glow ", config: config(padding: 5)),
            among: [local]
        ))
        XCTAssertEqual(conflict.existing, local)
        XCTAssertFalse(conflict.idConflict)
        XCTAssertTrue(conflict.nameConflict)
    }

    func test_identicalPresetIsFlaggedAsIdentical() throws {
        let store = PresetStore(directory: tempDir)
        let local = Preset(name: "Film", config: .default)
        try store.save(local)

        XCTAssertEqual(store.importConflict(for: local, among: [local])?.isIdentical, true)
        XCTAssertNil(try store.importPreset(local, resolution: .keepBoth, among: [local]))
        XCTAssertEqual(try store.list(), [local])
    }

    func test_unreadableFileAtIncomingIDIsAConflictWithNothingToReplace() throws {
        let store = PresetStore(directory: tempDir)
        let id = UUID()
        let url = tempDir.appendingPathComponent("\(id.uuidString).json")
        let original = Data("{ newer schema".utf8)
        try original.write(to: url)

        let incoming = Preset(id: id, name: "Recovered", config: .default)
        let conflict = try XCTUnwrap(store.importConflict(for: incoming, among: try store.list()))
        XCTAssertNil(conflict.existing)
        XCTAssertTrue(conflict.idConflict)
        XCTAssertFalse(conflict.canReplace)

        // Even an explicit Replace must not touch the unreadable file.
        let saved = try XCTUnwrap(store.importPreset(incoming, resolution: .replace, among: try store.list()))
        XCTAssertNotEqual(saved.id, id)
        XCTAssertEqual(try Data(contentsOf: url), original)
        XCTAssertEqual(try store.list(), [saved])
    }

    // MARK: - Unreadable storage is never overwritten or retired

    /// "film" is a built-in name, so its legacy-YAML identity is public via `framingPresetIDs`.
    private var filmID: UUID { PresetStore.framingPresetIDs[1] }

    private func writeReadableFilmYAML() throws -> URL {
        let url = tempDir.appendingPathComponent("film.yaml")
        try YAMLConfig.encode(.default).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func test_readableYAMLWithUnreadableJSONAtSameID_replaceKeepsBothAndLeavesBothFiles() throws {
        let store = PresetStore(directory: tempDir)
        let yamlURL = try writeReadableFilmYAML()
        let yamlBytes = try Data(contentsOf: yamlURL)
        let jsonURL = tempDir.appendingPathComponent("\(filmID.uuidString).json")
        let jsonBytes = Data("{ newer schema".utf8)
        try jsonBytes.write(to: jsonURL)
        let listed = try store.list()
        XCTAssertEqual(listed.map(\.id), [filmID], "precondition: only the YAML preset is visible")

        let incoming = Preset(id: filmID, name: "film", config: config(padding: 99))
        let conflict = try XCTUnwrap(store.importConflict(for: incoming, among: listed))
        XCTAssertTrue(conflict.unreadableStorage)
        XCTAssertFalse(conflict.canReplace)

        let saved = try XCTUnwrap(store.importPreset(incoming, resolution: .replace, among: listed))

        XCTAssertNotEqual(saved.id, filmID)
        XCTAssertEqual(saved.name, "film 2")
        XCTAssertEqual(try Data(contentsOf: jsonURL), jsonBytes)
        XCTAssertEqual(try Data(contentsOf: yamlURL), yamlBytes)
        XCTAssertEqual(Set(try store.list().map(\.id)), [filmID, saved.id])
    }

    func test_unreadableYAMLWithSameDeterministicID_isNotRetiredByImport() throws {
        let store = PresetStore(directory: tempDir)
        let yamlURL = tempDir.appendingPathComponent("film.yaml")
        let yamlBytes = Data("padding: [unterminated".utf8)
        try yamlBytes.write(to: yamlURL)
        XCTAssertTrue(try store.list().isEmpty, "precondition: unreadable YAML is hidden from list()")

        let incoming = Preset(id: filmID, name: "Imported", config: config(padding: 5))
        let conflict = try XCTUnwrap(store.importConflict(for: incoming, among: []))
        XCTAssertNil(conflict.existing)
        XCTAssertTrue(conflict.unreadableStorage)

        for resolution in [PresetImportResolution.keepBoth, .replace] {
            let saved = try XCTUnwrap(store.importPreset(incoming, resolution: resolution, among: try store.list()))
            XCTAssertNotEqual(saved.id, filmID)
            XCTAssertEqual(try Data(contentsOf: yamlURL), yamlBytes)
        }
        XCTAssertEqual(try store.list().count, 2)
    }

    func test_importData_neverRetiresUnreadableYAML() throws {
        let store = PresetStore(directory: tempDir)
        let yamlURL = tempDir.appendingPathComponent("film.yaml")
        let yamlBytes = Data("padding: [unterminated".utf8)
        try yamlBytes.write(to: yamlURL)

        let incoming = Preset(id: filmID, name: "Imported", config: .default)
        XCTAssertEqual(try store.importData(JSONEncoder().encode(incoming)), 1)

        XCTAssertEqual(try Data(contentsOf: yamlURL), yamlBytes)
        XCTAssertNotEqual(try store.list().first?.id, filmID)
    }

    func test_replaceByNameWhoseTargetHasUnreadableJSONDegradesToKeepBoth() throws {
        let store = PresetStore(directory: tempDir)
        let yamlURL = try writeReadableFilmYAML()
        let jsonURL = tempDir.appendingPathComponent("\(filmID.uuidString).json")
        let jsonBytes = Data("{ newer schema".utf8)
        try jsonBytes.write(to: jsonURL)
        let listed = try store.list()

        // Different ID, same name as the visible YAML preset: Replace would write under its ID.
        let incoming = Preset(name: "Film", config: config(padding: 8))
        let conflict = try XCTUnwrap(store.importConflict(for: incoming, among: listed))
        XCTAssertFalse(conflict.idConflict)
        XCTAssertFalse(conflict.canReplace)

        let saved = try XCTUnwrap(store.importPreset(incoming, resolution: .replace, among: listed))

        XCTAssertNotEqual(saved.id, filmID)
        XCTAssertEqual(try Data(contentsOf: jsonURL), jsonBytes)
        XCTAssertTrue(FileManager.default.fileExists(atPath: yamlURL.path))
    }

    func test_readableYAMLOnly_replaceStillWorksAndRetiresTheYAML() throws {
        let store = PresetStore(directory: tempDir)
        let yamlURL = try writeReadableFilmYAML()
        let listed = try store.list()
        let incoming = Preset(id: filmID, name: "film", config: config(padding: 77))

        let saved = try XCTUnwrap(store.importPreset(incoming, resolution: .replace, among: listed))

        XCTAssertEqual(saved.id, filmID)
        XCTAssertEqual(try store.load(id: filmID).config.padding, 77)
        XCTAssertFalse(FileManager.default.fileExists(atPath: yamlURL.path))
    }

    // MARK: - Resolutions

    func test_keepBothImportsACopyAndLeavesLocalPresetUntouched() throws {
        let store = PresetStore(directory: tempDir)
        let local = Preset(name: "Film", config: config(padding: 10))
        try store.save(local)
        let incoming = Preset(id: local.id, name: "Film", config: config(padding: 99))

        let saved = try XCTUnwrap(store.importPreset(incoming, resolution: .keepBoth, among: [local]))

        XCTAssertNotEqual(saved.id, local.id)
        XCTAssertEqual(saved.name, "Film 2")
        XCTAssertEqual(saved.config.padding, 99)
        XCTAssertEqual(try store.load(id: local.id), local)
        XCTAssertEqual(try store.list().count, 2)
    }

    func test_replaceOverwritesTheLocalPresetKeepingItsID() throws {
        let store = PresetStore(directory: tempDir)
        let local = Preset(name: "Film", config: config(padding: 10))
        try store.save(local)
        let incoming = Preset(name: "film", config: config(padding: 99))

        let saved = try XCTUnwrap(store.importPreset(incoming, resolution: .replace, among: [local]))

        XCTAssertEqual(saved.id, local.id)
        XCTAssertEqual(try store.load(id: local.id).config.padding, 99)
        XCTAssertEqual(try store.list().count, 1)
    }

    func test_replaceByIDDoesNotCreateDuplicateNameWithAnotherPreset() throws {
        let store = PresetStore(directory: tempDir)
        let a = Preset(name: "A", config: .default)
        let b = Preset(name: "B", config: .default)
        try store.save(a)
        try store.save(b)
        // Same ID as A, but named like B.
        let incoming = Preset(id: a.id, name: "B", config: config(padding: 7))

        let saved = try XCTUnwrap(store.importPreset(incoming, resolution: .replace, among: [a, b]))

        XCTAssertEqual(saved.id, a.id)
        XCTAssertEqual(saved.name, "B 2")
        XCTAssertEqual(try store.load(id: b.id), b)
    }

    func test_skipWritesNothing() throws {
        let store = PresetStore(directory: tempDir)
        let local = Preset(name: "Film", config: config(padding: 10))
        try store.save(local)
        let incoming = Preset(id: local.id, name: "Film", config: config(padding: 99))

        XCTAssertNil(try store.importPreset(incoming, resolution: .skip, among: [local]))
        XCTAssertEqual(try store.list(), [local])
    }

    func test_nonConflictingPresetIsSavedUnchanged() throws {
        let store = PresetStore(directory: tempDir)
        let incoming = Preset(name: "Fresh", config: .default)

        XCTAssertEqual(try store.importPreset(incoming, resolution: .skip, among: []), incoming)
        XCTAssertEqual(try store.list(), [incoming])
    }

    // MARK: - Copies and names

    func test_importedCopyGetsFreshIDAndNextFreeName() {
        let a = Preset(name: "Film", config: .default)
        let b = Preset(name: "Film 2", config: .default)
        let copy = PresetStore.importedCopy(of: a, avoiding: [a, b])

        XCTAssertNotEqual(copy.id, a.id)
        XCTAssertEqual(copy.name, "Film 3")
        XCTAssertEqual(copy.config, a.config)
    }

    func test_uniqueNameIsCaseInsensitiveAndKeepsFreeNames() {
        let existing = [Preset(name: "Film", config: .default)]
        XCTAssertEqual(PresetStore.uniqueName("FILM", avoiding: existing), "FILM 2")
        XCTAssertEqual(PresetStore.uniqueName("Grain", avoiding: existing), "Grain")
    }

    // MARK: - importData never overwrites

    func test_importDataReimportingOlderCopyKeepsLocalEdits() throws {
        let store = PresetStore(directory: tempDir)
        let original = Preset(name: "Film", config: config(padding: 10))
        let exported = try JSONEncoder().encode(original)
        try store.save(original)
        let edited = Preset(id: original.id, name: "Film", config: config(padding: 55))
        try store.save(edited)

        XCTAssertEqual(try store.importData(exported), 1)

        XCTAssertEqual(try store.load(id: original.id), edited)
        let all = try store.list()
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(Set(all.map(\.name)), ["Film", "Film 2"])
    }

    func test_importDataBatchWithDuplicateNamesStaysUnique() throws {
        let store = PresetStore(directory: tempDir)
        let batch = [Preset(name: "Same", config: .default), Preset(name: "Same", config: config(padding: 3))]

        XCTAssertEqual(try store.importData(JSONEncoder().encode(batch)), 2)

        XCTAssertEqual(Set(try store.list().map(\.name)), ["Same", "Same 2"])
    }

    // MARK: - Sticky metadata stripping

    func test_applyingPresetKeepsStrippingOn() {
        var current = ProcessingConfig.default
        current.noMetadata = true
        var preset = config(padding: 40)
        preset.noMetadata = false

        let result = PresetApplication.config(applying: preset, over: current)

        XCTAssertTrue(result.noMetadata)
        XCTAssertEqual(result.padding, 40)
    }

    func test_applyingPresetMayTurnStrippingOn() {
        var preset = ProcessingConfig.default
        preset.noMetadata = true

        XCTAssertTrue(PresetApplication.config(applying: preset, over: .default).noMetadata)
    }

    func test_applyingPresetWhenNotStrippingKeepsPresetValueOtherwiseUnchanged() {
        let preset = config(padding: 12)
        XCTAssertEqual(PresetApplication.config(applying: preset, over: .default), preset)
    }

    func test_keepsMetadataReflectsConfig() {
        var config = ProcessingConfig.default
        XCTAssertTrue(PresetApplication.keepsMetadata(config))
        config.noMetadata = true
        XCTAssertFalse(PresetApplication.keepsMetadata(config))
    }
}
