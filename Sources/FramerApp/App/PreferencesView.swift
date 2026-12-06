import SwiftUI
import FramerCore

/// Reads the Preferences window's export settings. Single source of truth for
/// the `@AppStorage` keys and their fallbacks, so the Preferences UI and the
/// code that honours them cannot drift apart.
///
/// Semantics: the default format/quality seed a *new session's* output config
/// (`AppState.init`) and the quality chosen when the user flips the Output
/// format back to JPEG. They never rewrite a preset's or the user's explicit
/// current choice. `openFinderAfterExport` is read when a job finishes.
enum ExportPreferences {
    static let formatKey = "defaultOutputFormat"
    static let qualityKey = "defaultJPEGQuality"
    static let openFinderKey = "openFinderAfterExport"

    /// Fallbacks match `ProcessingConfig.default` (JPEG 100) so an untouched
    /// Preferences window changes nothing.
    static let fallbackFormat = "jpeg"
    static let fallbackQuality = 100
    static let qualityRange = 60...100
    static let fallbackOpenFinder = true

    static func jpegQuality(defaults: UserDefaults = .standard) -> Int {
        guard let stored = defaults.object(forKey: qualityKey) as? Int else { return fallbackQuality }
        return min(max(stored, qualityRange.lowerBound), qualityRange.upperBound)
    }

    static func outputFormat(defaults: UserDefaults = .standard) -> OutputFormat {
        let stored = defaults.string(forKey: formatKey) ?? fallbackFormat
        return stored == "png" ? .png : .jpeg(quality: jpegQuality(defaults: defaults))
    }

    static func opensFinderAfterExport(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: openFinderKey) as? Bool ?? fallbackOpenFinder
    }
}

struct PreferencesView: View {
    @AppStorage(ExportPreferences.formatKey) private var defaultFormat = ExportPreferences.fallbackFormat
    @AppStorage(ExportPreferences.qualityKey) private var defaultQuality = ExportPreferences.fallbackQuality
    @AppStorage(ExportPreferences.openFinderKey) private var openFinder = ExportPreferences.fallbackOpenFinder

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("General", systemImage: "gear")
                }

            outputTab
                .tabItem {
                    Label("Output", systemImage: "photo")
                }
        }
        .frame(width: 420, height: 280)
    }

    private var generalTab: some View {
        Form {
            Toggle("Show output folder in Finder after export", isOn: $openFinder)

            LabeledContent("Presets folder") {
                HStack {
                    Text(presetsPath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Reveal") {
                        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: presetsPath)
                    }
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var outputTab: some View {
        Form {
            Picker("Default format", selection: $defaultFormat) {
                Text("JPEG").tag("jpeg")
                Text("PNG").tag("png")
            }

            Text("Applies to new sessions. Presets and your current Output settings are never changed by these defaults.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if defaultFormat == "jpeg" {
                LabeledContent("Default quality") {
                    HStack {
                        Slider(
                            value: Binding(
                                get: { Double(defaultQuality) },
                                set: { defaultQuality = Int($0) }
                            ),
                            in: Double(ExportPreferences.qualityRange.lowerBound)...Double(ExportPreferences.qualityRange.upperBound),
                            step: 5
                        )
                        Text("\(defaultQuality)%")
                            .monospacedDigit()
                            .frame(width: 40)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var presetsPath: String {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first!
        return appSupport.appendingPathComponent("Framer/presets").path
    }
}
