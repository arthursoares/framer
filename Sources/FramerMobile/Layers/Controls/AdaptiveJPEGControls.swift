import SwiftUI
import FramerCore

// MARK: - Adaptive JPEG Controls

struct AdaptiveJPEGControls: View {
    var params: AdaptiveJPEGLayerParams
    var onChange: (AdaptiveJPEGLayerParams) -> Void

    @Environment(AppState.self) private var appState: AppState?

    private var status: AdaptiveJPEGLayerStatus? {
        guard let config = appState?.currentConfig else { return nil }
        return .resolve(layerID: params.id, isEnabled: params.enabled, config: config)
    }

    /// The Output tab's JPEG quality, which caps every mode.
    private var qualityCeiling: Int? {
        guard case .jpeg(let quality)? = appState?.currentConfig.outputFormat else { return nil }
        return quality
    }

    var body: some View {
        VStack(spacing: 8) {
            if let note = status?.note {
                Label {
                    Text(note)
                        .font(AppFont.body(12))
                        .foregroundStyle(Color.text1)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.circle")
                        .foregroundStyle(Color.accent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.accentGlow, in: RoundedRectangle(cornerRadius: CornerRadius.lg))
                .overlay(
                    RoundedRectangle(cornerRadius: CornerRadius.lg)
                        .stroke(Color.accentSubtle, lineWidth: 1)
                )
                .accessibilityElement(children: .combine)
            }

            ControlRow(label: "Mode") {
                Picker("Mode", selection: Binding(
                    get: { params.mode },
                    set: { var p = params; p.mode = $0; onChange(p) }
                )) {
                    ForEach(AdaptiveJPEGMode.allCases, id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityLabel("Mode")
            }

            if params.mode == .targetSize {
                ControlRow(label: "Target Size") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            TextField("", value: Binding(
                                get: { params.targetKB },
                                // The model clamps targetKB on assignment.
                                set: { var p = params; p.targetKB = $0; onChange(p) }
                            ), format: .number.grouping(.never))
                            .keyboardType(.numberPad)
                            .textFieldStyle(.roundedBorder)
                            .monospacedDigit()
                            .accessibilityLabel("Target size in kilobytes")
                            Text("KB")
                                .font(AppFont.mono(12))
                                .foregroundStyle(Color.text2)
                                .accessibilityHidden(true)
                        }
                        caption(AdaptiveJPEGCopy.targetDetail)
                    }
                }
            }

            if let qualityCeiling {
                ControlRow(label: "Max Quality") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(qualityCeiling)%")
                            .font(AppFont.mono(12))
                            .foregroundStyle(Color.text1)
                            .monospacedDigit()
                        caption("\(AdaptiveJPEGCopy.ceiling) Change it in Output.")
                    }
                }
                .accessibilityElement(children: .combine)
            }

            ControlRow(label: "Export Only") {
                caption(AdaptiveJPEGCopy.exportOnly)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(AppFont.body(12))
            .foregroundStyle(Color.text2)
            .fixedSize(horizontal: false, vertical: true)
    }
}
