import SwiftUI
import FramerCore

/// Output tab of the bottom panel: format, JPEG quality and metadata for what
/// Share Current / Share All produce. Same semantics as the macOS inspector's
/// OUTPUT section (see `OutputOptions`).
struct OutputControls: View {
    @Environment(AppState.self) var appState

    private var jpegQuality: Double? {
        OutputOptions.jpegQuality(for: appState.currentConfig.outputFormat)
    }

    private var formatBinding: Binding<String> {
        Binding(
            get: { OutputOptions.formatSelection(for: appState.currentConfig.outputFormat) },
            set: { OutputOptions.applyFormatSelection($0, to: &appState.currentConfig) }
        )
    }

    private var qualityBinding: Binding<Double> {
        Binding(
            get: { jpegQuality ?? OutputOptions.qualityRange.upperBound },
            set: { OutputOptions.setJPEGQuality($0, on: &appState.currentConfig) }
        )
    }

    private var stripMetadataBinding: Binding<Bool> {
        Binding(
            get: { appState.currentConfig.noMetadata },
            set: { appState.currentConfig.noMetadata = $0 }
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                ControlRow(label: "Format") {
                    Picker("Format", selection: formatBinding) {
                        Text("JPEG").tag("jpeg")
                        Text("PNG").tag("png")
                    }
                    .pickerStyle(.segmented)
                }

                if let quality = jpegQuality {
                    // An active Adaptive JPEG layer makes this a ceiling, not
                    // the quality every file gets.
                    let isCeiling = appState.currentConfig.adaptiveJPEG != nil
                    ControlRow(label: "\(isCeiling ? "Max Quality" : "Quality") (\(Int(quality))%)") {
                        VStack(alignment: .leading, spacing: 6) {
                            Slider(
                                value: qualityBinding,
                                in: OutputOptions.qualityRange,
                                step: OutputOptions.qualityStep
                            )
                            .tint(Color.accentDim)
                            .accessibilityLabel(isCeiling ? "Maximum JPEG quality" : "JPEG quality")
                            .accessibilityValue("\(Int(quality)) percent")
                            .accessibilityHint(isCeiling ? AdaptiveJPEGCopy.ceiling : "")

                            if isCeiling {
                                Text(AdaptiveJPEGCopy.ceiling)
                                    .font(AppFont.body(12))
                                    .foregroundStyle(Color.text2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                HStack {
                    Text("Strip EXIF metadata")
                        .font(AppFont.controlLabel)
                        .foregroundStyle(Color.text2)
                    Spacer()
                    Toggle("Strip EXIF metadata", isOn: stripMetadataBinding)
                        .labelsHidden()
                        .tint(Color.accentDim)
                }
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.surface2, in: RoundedRectangle(cornerRadius: CornerRadius.lg))
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, 16)
        }
        .frame(maxHeight: 220)
    }
}
