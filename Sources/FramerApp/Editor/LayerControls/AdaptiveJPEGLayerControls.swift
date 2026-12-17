import SwiftUI
import FramerCore

struct AdaptiveJPEGLayerControls: View {
    var params: AdaptiveJPEGLayerParams
    var onChange: (AdaptiveJPEGLayerParams) -> Void

    /// Optional so the editor still renders in isolation (previews, snapshot
    /// hosts) without the app's state; context rows are simply omitted.
    @Environment(AppState.self) private var appState: AppState?

    private var status: AdaptiveJPEGLayerStatus? {
        guard let config = appState?.currentConfig else { return nil }
        return .resolve(layerID: params.id, isEnabled: params.enabled, config: config)
    }

    /// The Output section's JPEG quality, which caps every mode.
    private var qualityCeiling: Int? {
        guard case .jpeg(let quality)? = appState?.currentConfig.outputFormat else { return nil }
        return quality
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Picker("Mode", selection: modeBinding) {
                ForEach(AdaptiveJPEGMode.allCases, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .denseControlRow("Mode")

            if params.mode == .targetSize {
                SimpleLayerEditorDivider()

                SidebarCompoundControlBlock {
                    SidebarControlRow("Target Size") {
                        EmptyView()
                    } trailingValue: {
                        SidebarTrailingUnitCluster(unit: "KB") {
                            TextField("", value: targetKBBinding, format: .number.grouping(.never))
                                .simpleLayerEditorInputStyle(accessibilityLabel: "Target size in kilobytes")
                                .monospacedDigit()
                        }
                    }
                } secondary: {
                    supportingText(AdaptiveJPEGCopy.targetDetail)
                        .denseSupportingRow("Details")
                }
            }

            if let qualityCeiling {
                SimpleLayerEditorDivider()

                SidebarCompoundControlBlock {
                    SidebarControlRow("Max Quality") {
                        EmptyView()
                    } trailingValue: {
                        SidebarTrailingReadoutCluster(unit: "%") {
                            Text("\(qualityCeiling)")
                                .font(AppFont.numericInput)
                                .foregroundStyle(Color.text1)
                                .monospacedDigit()
                        }
                    }
                } secondary: {
                    supportingText("\(AdaptiveJPEGCopy.ceiling) Change it in Output.")
                        .denseSupportingRow("Details")
                }
            }

            SimpleLayerEditorDivider()

            supportingText(AdaptiveJPEGCopy.exportOnly)
                .denseSupportingRow("Export Only")

            if let note = status?.note {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                    Image(systemName: "exclamationmark.circle")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.accent)
                        .accessibilityHidden(true)
                    supportingText(note, color: .text1)
                }
                .denseSupportingRow("Status")
            }
        }
    }

    private func supportingText(_ text: String, color: Color = .text2) -> some View {
        Text(text)
            .font(AppFont.body(10))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var modeBinding: Binding<AdaptiveJPEGMode> {
        Binding(
            get: { params.mode },
            set: {
                var p = params
                p.mode = $0
                onChange(p)
            }
        )
    }

    /// The model clamps `targetKB` on assignment, so out-of-range entries
    /// snap back into range on commit.
    private var targetKBBinding: Binding<Int> {
        Binding(
            get: { params.targetKB },
            set: {
                var p = params
                p.targetKB = $0
                onChange(p)
            }
        )
    }
}
