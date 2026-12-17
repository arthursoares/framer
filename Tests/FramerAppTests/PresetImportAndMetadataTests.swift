import XCTest
import FramerCore
@testable import Framer

@MainActor
final class PresetImportAndMetadataTests: XCTestCase {
    // MARK: - Sticky "Strip metadata"

    func test_applyPresetKeepsStrippingOnWhenPresetKeepsMetadata() {
        let state = AppState(presetStore: scratchStore(), initializeDefaults: false)
        state.currentConfig.noMetadata = true
        var presetConfig = ProcessingConfig.default
        presetConfig.padding = 321
        presetConfig.noMetadata = false

        state.applyPreset(Preset(name: "Looks", config: presetConfig))

        XCTAssertEqual(state.currentConfig.padding, 321)
        XCTAssertTrue(state.currentConfig.noMetadata)
        XCTAssertEqual(state.appliedPresetConfig, state.currentConfig)
        XCTAssertFalse(state.isPresetModified)
    }

    func test_applyPresetCanTurnStrippingOn() {
        let state = AppState(presetStore: scratchStore(), initializeDefaults: false)
        state.currentConfig.noMetadata = false
        var presetConfig = ProcessingConfig.default
        presetConfig.noMetadata = true

        state.applyPreset(Preset(name: "Private", config: presetConfig))

        XCTAssertTrue(state.currentConfig.noMetadata)
    }

    func test_applyPresetLeavesMetadataKeptWhenUserHasNotStripped() {
        let state = AppState(presetStore: scratchStore(), initializeDefaults: false)
        state.currentConfig.noMetadata = false

        state.applyPreset(Preset(name: "Plain", config: .default))

        XCTAssertFalse(state.currentConfig.noMetadata)
    }

    func test_exportSheetCopyStatesWhetherMetadataIsKept() {
        var config = ProcessingConfig.default
        XCTAssertEqual(ExportSummary.metadataStatusText(config: config), "Metadata kept")
        config.noMetadata = true
        XCTAssertEqual(ExportSummary.metadataStatusText(config: config), "Metadata removed")
    }

    // MARK: - Import conflicts

    func test_reimportingOlderCopyWithKeepBothPreservesLocalEditsAndAddsCopy() throws {
        let (state, directory) = try stateWithStore()
        let local = Preset(name: "Film", config: config(padding: 55))
        try state.presetStore.save(local)
        _ = state.loadPresets()
        let older = Preset(id: local.id, name: "Film", config: config(padding: 10))
        let url = try write([older], named: "older.json", in: directory)
        var asked: [PresetImportConflict] = []
        state.resolveImportConflict = { conflict in
            asked.append(conflict)
            return .init(resolution: .keepBoth)
        }

        state.importPresets(from: [url])

        XCTAssertEqual(asked.count, 1)
        XCTAssertEqual(try state.presetStore.load(id: local.id), local)
        XCTAssertEqual(Set(state.presets.map(\.name)), ["Film", "Film 2"])
        XCTAssertEqual(state.presetOperationAlert?.message, "Imported 1 preset")
    }

    func test_replaceOverwritesAndSkipLeavesLocalPreset() throws {
        let (state, directory) = try stateWithStore()
        let local = Preset(name: "Film", config: config(padding: 55))
        try state.presetStore.save(local)
        _ = state.loadPresets()
        let incoming = Preset(id: local.id, name: "Film", config: config(padding: 10))
        let url = try write([incoming], named: "in.json", in: directory)

        state.resolveImportConflict = { _ in .init(resolution: .skip) }
        state.importPresets(from: [url])
        XCTAssertEqual(try state.presetStore.load(id: local.id), local)
        XCTAssertEqual(state.presetOperationAlert?.message, "Imported 0 presets · 1 skipped")

        state.resolveImportConflict = { _ in .init(resolution: .replace) }
        state.importPresets(from: [url])
        XCTAssertEqual(try state.presetStore.load(id: local.id).config.padding, 10)
        XCTAssertEqual(state.presets.count, 1)
    }

    func test_sameNameDifferentIDIsAskedAbout() throws {
        let (state, directory) = try stateWithStore()
        try state.presetStore.save(Preset(name: "Soft Glow", config: .default))
        _ = state.loadPresets()
        let url = try write([Preset(name: "soft glow", config: config(padding: 9))], named: "n.json", in: directory)
        var asked = 0
        state.resolveImportConflict = { conflict in
            asked += 1
            XCTAssertFalse(conflict.idConflict)
            XCTAssertTrue(conflict.nameConflict)
            return .init(resolution: .keepBoth)
        }

        state.importPresets(from: [url])

        XCTAssertEqual(asked, 1)
        XCTAssertEqual(state.presets.count, 2)
        XCTAssertEqual(Set(state.presets.map { $0.name.lowercased() }), ["soft glow", "soft glow 2"])
    }

    func test_applyToRemainingAsksOnlyOnce() throws {
        let (state, directory) = try stateWithStore()
        let a = Preset(name: "A", config: .default)
        let b = Preset(name: "B", config: .default)
        try state.presetStore.save(a)
        try state.presetStore.save(b)
        _ = state.loadPresets()
        let url = try write(
            [Preset(id: a.id, name: "A", config: config(padding: 1)), Preset(id: b.id, name: "B", config: config(padding: 2))],
            named: "batch.json", in: directory
        )
        var asked = 0
        state.resolveImportConflict = { _ in
            asked += 1
            return .init(resolution: .skip, applyToRemaining: true)
        }

        state.importPresets(from: [url])

        XCTAssertEqual(asked, 1)
        XCTAssertEqual(state.presetOperationAlert?.message, "Imported 0 presets · 2 skipped")
        XCTAssertEqual(try state.presetStore.list().count, 2)
    }

    func test_exactDuplicateIsSkippedWithoutAsking() throws {
        let (state, directory) = try stateWithStore()
        let local = Preset(name: "Film", config: .default)
        try state.presetStore.save(local)
        _ = state.loadPresets()
        let url = try write([local], named: "same.json", in: directory)
        state.resolveImportConflict = { _ in
            XCTFail("An identical preset must not prompt")
            return .init(resolution: .keepBoth)
        }

        state.importPresets(from: [url])

        XCTAssertEqual(state.presets, [local])
        XCTAssertEqual(state.presetOperationAlert?.message, "Imported 0 presets · 1 skipped")
    }

    func test_importSummaryText() {
        XCTAssertEqual(AppState.importSummary(imported: 3, skipped: 1), "Imported 3 presets · 1 skipped")
        XCTAssertEqual(AppState.importSummary(imported: 1, skipped: 0), "Imported 1 preset")
    }

    // MARK: - Helpers

    private func config(padding: Int) -> ProcessingConfig {
        var config = ProcessingConfig.default
        config.padding = padding
        return config
    }

    private func scratchStore() -> PresetStore {
        PresetStore(directory: tempDirectory())
    }

    private func stateWithStore() throws -> (AppState, URL) {
        let directory = tempDirectory()
        let state = AppState(presetStore: PresetStore(directory: directory), initializeDefaults: false)
        return (state, directory)
    }

    /// Writes an import file in a fresh folder, never inside the preset store.
    private func write(_ presets: [Preset], named name: String, in storeDirectory: URL) throws -> URL {
        let url = tempDirectory().appendingPathComponent(name)
        try JSONEncoder().encode(presets).write(to: url)
        return url
    }

    private func tempDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
}
