import XCTest
import FramerCore
@testable import Framer

@MainActor
final class ExportPreferencesTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suite = "framer-export-prefs-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }

    func test_untouchedPreferencesLeaveTheBuiltInDefaultsAlone() {
        let defaults = makeDefaults()
        XCTAssertEqual(ExportPreferences.outputFormat(defaults: defaults), ProcessingConfig.default.outputFormat)
        XCTAssertTrue(ExportPreferences.opensFinderAfterExport(defaults: defaults))
        XCTAssertEqual(AppState(initializeDefaults: false, defaults: defaults).currentConfig.outputFormat,
                       ProcessingConfig.default.outputFormat)
    }

    func test_newSessionStartsWithPreferredFormatAndQuality() {
        let defaults = makeDefaults()
        defaults.set("jpeg", forKey: ExportPreferences.formatKey)
        defaults.set(85, forKey: ExportPreferences.qualityKey)
        XCTAssertEqual(AppState(initializeDefaults: false, defaults: defaults).currentConfig.outputFormat,
                       .jpeg(quality: 85))

        defaults.set("png", forKey: ExportPreferences.formatKey)
        XCTAssertEqual(AppState(initializeDefaults: false, defaults: defaults).currentConfig.outputFormat, .png)
    }

    func test_storedQualityIsClampedToTheSliderRange() {
        let defaults = makeDefaults()
        defaults.set(5, forKey: ExportPreferences.qualityKey)
        XCTAssertEqual(ExportPreferences.jpegQuality(defaults: defaults), 60)
        defaults.set(900, forKey: ExportPreferences.qualityKey)
        XCTAssertEqual(ExportPreferences.jpegQuality(defaults: defaults), 100)
    }

    func test_changingPreferencesDoesNotOverrideAnExplicitCurrentChoice() {
        let defaults = makeDefaults()
        let state = AppState(initializeDefaults: false, defaults: defaults)
        state.currentConfig.outputFormat = .jpeg(quality: 70)

        defaults.set("png", forKey: ExportPreferences.formatKey)
        defaults.set(95, forKey: ExportPreferences.qualityKey)

        XCTAssertEqual(state.currentConfig.outputFormat, .jpeg(quality: 70))
    }

    func test_switchingBackToJPEGUsesThePreferredQuality() {
        var config = ProcessingConfig(outputFormat: .png)
        InspectorOutputControlState.applyFormatSelection("jpeg", to: &config, jpegQuality: 90)
        XCTAssertEqual(config.outputFormat, .jpeg(quality: 90))
    }
}
