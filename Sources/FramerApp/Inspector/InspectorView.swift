import SwiftUI
import FramerCore

enum InspectorOutputControlState {
    static func formatSelection(for outputFormat: OutputFormat) -> String {
        outputFormat == .png ? "png" : "jpeg"
    }

    /// `jpegQuality` is the quality used when switching to JPEG; the caller
    /// passes the Preferences default (which falls back to 100).
    static func applyFormatSelection(_ selection: String, to config: inout ProcessingConfig, jpegQuality: Int = 100) {
        config.outputFormat = selection == "png" ? .png : .jpeg(quality: jpegQuality)
    }

    static func jpegQuality(for outputFormat: OutputFormat) -> Double? {
        guard case .jpeg(let quality) = outputFormat else {
            return nil
        }

        return Double(quality)
    }

    static func setJPEGQuality(_ quality: Double, on config: inout ProcessingConfig) {
        config.outputFormat = .jpeg(quality: Int(quality))
    }

    /// With an active Adaptive JPEG layer the slider is a ceiling, not the
    /// quality every file gets — say so in the label.
    static func qualityLabel(for config: ProcessingConfig) -> String {
        config.adaptiveJPEG == nil ? "Quality" : "Max Quality"
    }

    /// Empty (no tooltip) unless an Adaptive JPEG layer is active.
    static func qualityHelp(for config: ProcessingConfig) -> String {
        config.adaptiveJPEG == nil ? "" : AdaptiveJPEGCopy.ceiling
    }
}

struct InspectorView: View {
    @Environment(AppState.self) var appState
    @AppStorage("sidebarPresetsSectionExpanded") private var presetsExpanded: Bool = true

    var body: some View {
        SidebarShell {
            VStack(alignment: .leading, spacing: 16) {
                // The filmstrip looks per-photo, but there is one editing
                // configuration for the whole session. Say so once there's
                // more than one photo for it to be confused about.
                if appState.library.count > 1 {
                    sharedSettingsNote
                }

                // Presets section (collapsible; collapsed state shows the
                // active preset banner inline if one is applied)
                presetsSection

                // Layers section
                layersSection

                // Output section
                outputSection
            }
        } footer: {
            ExportBar()
        }
        .onAppear { ensureLayersInitialized() }
        .onChange(of: appState.currentConfig.layers == nil) { _, layersAreNil in
            if layersAreNil { ensureLayersInitialized() }
        }
    }

    // MARK: - Active Preset Summary (shown when section is collapsed)

    @ViewBuilder
    private func activePresetSummary(_ name: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 10))
                .foregroundStyle(Color.accent)
            Text(name)
                .font(AppFont.body(11, weight: .semibold))
                .foregroundStyle(Color.accent)
            if appState.isPresetModified {
                Text("Modified")
                    .font(AppFont.body(9, weight: .medium))
                    .foregroundStyle(Color.text2)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.surface3, in: Capsule())
            }
            Spacer()
            Button {
                appState.activePresetName = nil
                appState.appliedPresetConfig = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.text2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear active preset")
            .help("Clear active preset")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.accentGlow, in: RoundedRectangle(cornerRadius: CornerRadius.md))
        .overlay(
            RoundedRectangle(cornerRadius: CornerRadius.md)
                .stroke(Color.accent.opacity(0.12), lineWidth: 1)
        )
    }

    // MARK: - Shared Settings Note

    private var sharedSettingsNote: some View {
        Text("These settings apply to every photo you export.")
            .font(AppFont.controlLabel)
            .foregroundStyle(Color.text3)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Presets Section

    /// Room left for `CollapsibleSidebarSection`'s disclosure chevron (9pt
    /// glyph + header spacing) so the header Save button sits just before it.
    private static let presetsHeaderChevronClearance: CGFloat = 18

    private var presetsSection: some View {
        CollapsibleSidebarSection(
            "PRESETS",
            isExpanded: $presetsExpanded
        ) {
            PresetPreviewGrid()
        } collapsedContent: {
            if let presetName = appState.activePresetName {
                activePresetSummary(presetName)
            }
        }
        // "Save Preset" lives in the header so it's reachable whether the
        // section is open, folded, or showing every preset. Overlaid rather
        // than built into the header because the header is one toggle button.
        .overlay(alignment: .topTrailing) {
            PresetHeaderSaveButton()
                .padding(.trailing, Self.presetsHeaderChevronClearance)
        }
    }

    // MARK: - Layers Section

    private var layersSection: some View {
        // Header-less section — `LayerListSection` owns its "LAYERS (n)"
        // eyebrow internally rather than surfacing it through
        // `SidebarSection`'s Header slot. `expandedBodyInset: 0` tightens
        // the section's internal spacing so the layer row rhythm isn't
        // double-padded.
        SidebarSection(metrics: SidebarMetrics(expandedBodyInset: 0)) {
            LayerListSection(layers: layersBinding)
        }
    }

    private var layersBinding: Binding<[CompositionLayer]> {
        Binding(
            get: { appState.currentConfig.layers ?? CompositionLayer.defaultLayers() },
            set: { appState.currentConfig.layers = $0 }
        )
    }

    private func ensureLayersInitialized() {
        if appState.currentConfig.layers == nil {
            appState.currentConfig.layers = CompositionLayer.defaultLayers()
        }
    }

    // MARK: - Output Section

    private var outputSection: some View {
        SidebarSection("OUTPUT") {
            SidebarCompoundControlBlock {
                SidebarControlRow("Format") {
                    FormatPicker(selection: outputFormatBinding)
                }
            } secondary: {
                if jpegQuality != nil {
                    SidebarControlRow(LocalizedStringKey(qualityLabel)) {
                        Slider(value: jpegQualityBinding, in: 60...100, step: 5)
                            .tint(Color.accentDim)
                            .accessibilityLabel(Text(qualityLabel))
                    } trailingValue: {
                        SidebarTrailingUnitCluster(unit: "%") {
                            TextField("", value: jpegQualityBinding, format: .number)
                                .textFieldStyle(.plain)
                                .font(AppFont.numericInput)
                                .foregroundStyle(Color.text1)
                                .multilineTextAlignment(.trailing)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.surface3, in: RoundedRectangle(cornerRadius: CornerRadius.sm))
                                .overlay(
                                    RoundedRectangle(cornerRadius: CornerRadius.sm)
                                        .stroke(Color.borderDefault, lineWidth: 1)
                                )
                                .monospacedDigit()
                                .accessibilityLabel(Text(qualityLabel))
                        }
                    }
                    .help(InspectorOutputControlState.qualityHelp(for: appState.currentConfig))
                }
            }

            SidebarControlRow("Strip EXIF metadata") {
                EmptyView()
            } trailingValue: {
                StyledToggle(isOn: noMetadataBinding)
                    .padding(.trailing, 1)
            }
        }
    }

    private var jpegQuality: Double? {
        InspectorOutputControlState.jpegQuality(for: appState.currentConfig.outputFormat)
    }

    private var qualityLabel: String {
        InspectorOutputControlState.qualityLabel(for: appState.currentConfig)
    }

    private var jpegQualityBinding: Binding<Double> {
        Binding(
            get: { jpegQuality ?? 100 },
            set: { InspectorOutputControlState.setJPEGQuality($0, on: &appState.currentConfig) }
        )
    }

    private var noMetadataBinding: Binding<Bool> {
        Binding(
            get: { appState.currentConfig.noMetadata },
            set: { appState.currentConfig.noMetadata = $0 }
        )
    }

    private var outputFormatBinding: Binding<String> {
        Binding(
            get: { InspectorOutputControlState.formatSelection(for: appState.currentConfig.outputFormat) },
            set: {
                InspectorOutputControlState.applyFormatSelection(
                    $0, to: &appState.currentConfig, jpegQuality: ExportPreferences.jpegQuality()
                )
            }
        )
    }
}
