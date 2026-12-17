import SwiftUI
import FramerCore

/// Output tab of the bottom panel: format, JPEG quality, JPEG optimization and metadata for what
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

    private var compressionBinding: Binding<JPEGCompressionChoice> {
        Binding(
            get: { appState.currentConfig.jpegCompressionChoice },
            set: { appState.currentConfig.setJPEGCompression($0) }
        )
    }

    /// The model clamps the budget on assignment, so out-of-range entries
    /// snap back into `AdaptiveJPEGLayerParams.targetKBRange` on commit.
    private var targetKBBinding: Binding<Int> {
        Binding(
            get: { appState.currentConfig.jpegTargetKB },
            set: { appState.currentConfig.setJPEGTargetKB($0) }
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
                    // Optimize JPEG makes this a ceiling, not the quality every
                    // file gets.
                    let isCeiling = appState.currentConfig.adaptiveJPEG != nil
                    let qualityTitle = isCeiling ? AdaptiveJPEGCopy.maxQualityLabel : AdaptiveJPEGCopy.qualityLabel
                    ControlRow(label: "\(qualityTitle) (\(Int(quality))%)") {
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

                    ControlRow(label: AdaptiveJPEGCopy.controlLabel) {
                        Picker(AdaptiveJPEGCopy.controlLabel, selection: compressionBinding) {
                            ForEach(JPEGCompressionChoice.allCases, id: \.self) { choice in
                                Text(choice.label).tag(choice)
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityLabel(AdaptiveJPEGCopy.controlLabel)
                        .accessibilityHint(AdaptiveJPEGCopy.controlAccessibilityHint)
                    }

                    if appState.currentConfig.jpegCompressionChoice == .targetSize {
                        ControlRow(label: AdaptiveJPEGCopy.targetSizeLabel) {
                            HStack(spacing: 8) {
                                TextField("", value: targetKBBinding, format: .number.grouping(.never))
                                    .keyboardType(.numberPad)
                                    .textFieldStyle(.roundedBorder)
                                    .monospacedDigit()
                                    .accessibilityLabel(AdaptiveJPEGCopy.targetSizeAccessibilityLabel)
                                Text(AdaptiveJPEGCopy.targetSizeUnit)
                                    .font(AppFont.mono(12))
                                    .foregroundStyle(Color.text2)
                                    .accessibilityHidden(true)
                            }
                        }
                    }

                    if let mode = appState.currentConfig.jpegCompressionChoice.mode {
                        Text(AdaptiveJPEGCopy.footnote(for: mode))
                            .font(AppFont.body(12))
                            .foregroundStyle(Color.text2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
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
