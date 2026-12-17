import XCTest
@testable import FramerCore

final class PresetBuiltInTests: XCTestCase {
    var tempDir: URL!

    override func setUp() {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("framer_builtin_test_\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func test_curatedFramingPresetsExistAmongTheDefaults() {
        XCTAssertEqual(
            PresetStore.framingPresetNames,
            ["minimal", "film", "print 10x15", "instagram", "dark gradient"]
        )
        for name in PresetStore.framingPresetNames {
            XCTAssertTrue(PresetStore.builtInPresetNames.contains(name), "\(name) is not a default preset")
        }
        XCTAssertEqual(PresetStore.framingPresetIDs.count, 5)
        XCTAssertTrue(Set(PresetStore.framingPresetIDs).isSubset(of: PresetStore.builtInPresetIDs))
    }

    func test_builtInIDsMatchTheIdentitiesOfTheDefaultsActuallyWritten() throws {
        let store = PresetStore(directory: tempDir)
        XCTAssertTrue(store.initializeDefaults())

        let listed = try store.list()
        XCTAssertEqual(Set(listed.map(\.id)), PresetStore.builtInPresetIDs)
        XCTAssertEqual(Set(listed.map(\.name)), Set(PresetStore.builtInPresetNames))
        XCTAssertEqual(PresetStore.builtInPresetNames.count, 19)
        XCTAssertEqual(PresetStore.framingPresetNames.count + PresetStore.effectPresetNames.count, 19)
        XCTAssertTrue(Set(PresetStore.effectPresetNames).isDisjoint(with: PresetStore.framingPresetNames))
    }

    func test_framingPresetsAreTheCuratedFiveAndEffectsAreTheRest() throws {
        let store = PresetStore(directory: tempDir)
        store.initializeDefaults()
        let listed = try store.list()

        XCTAssertEqual(listed.filter(PresetStore.isFramingBuiltIn).count, 5)
        XCTAssertEqual(listed.filter { PresetStore.isBuiltIn($0) && !PresetStore.isFramingBuiltIn($0) }.count, 14)
        XCTAssertTrue(PresetStore.effectPresetNames.allSatisfy { $0.hasPrefix("Shader ") || $0.hasPrefix("GPU ") })
    }

    func test_builtInIdentitySurvivesRenameAndUserPresetsAreNotBuiltIn() throws {
        let store = PresetStore(directory: tempDir)
        store.initializeDefaults()
        let film = try XCTUnwrap(store.list().first { $0.name == "film" })
        let renamed = Preset(id: film.id, name: "My Film", config: film.config)
        try store.save(renamed)

        XCTAssertTrue(PresetStore.isBuiltIn(renamed))
        XCTAssertTrue(PresetStore.isFramingBuiltIn(renamed))
        XCTAssertFalse(PresetStore.isBuiltIn(Preset(name: "film", config: .default)))
    }
}
