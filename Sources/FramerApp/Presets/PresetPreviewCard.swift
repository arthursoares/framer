import SwiftUI
import FramerCore

private enum PresetPreviewCardLayout {
    static let cornerRadius = CornerRadius.lg
    static let thumbnailCornerRadius = CornerRadius.md
}

struct PresetPreviewCard: View {
    let preset: Preset
    let isActive: Bool
    let thumbnail: NSImage?
    /// True while a photo is selected and this preset's preview is still being
    /// rendered (shows a spinner). Ignored once a thumbnail exists.
    var isRendering = false
    /// True when this preset's preview render failed (shows an error glyph).
    var renderFailed = false
    /// True for the active preset when the current settings differ from it.
    var isModified = false
    /// e.g. "Sets output: PNG" — present when applying would change output settings.
    var outputNote: String?
    let onTap: () -> Void

    @Environment(\.sidebarMetrics) private var metrics

    private var stateStyle: SidebarStateStyle {
        isActive ? .selectedCurrent : .hover
    }

    private var accessibilityDescription: String {
        var parts = [preset.name]
        if isActive { parts.append(isModified ? "active, modified" : "active") }
        if let outputNote { parts.append(outputNote) }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: metrics.expandedBodyInset) {
                ZStack {
                    Color.surface3

                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else if renderFailed {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.text3)
                            .help("Preview couldn’t be rendered")
                    } else if isRendering {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: PresetPreviewCardLayout.thumbnailCornerRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: PresetPreviewCardLayout.thumbnailCornerRadius)
                        .stroke(Color.borderDefault, lineWidth: 1)
                }

                HStack(spacing: Spacing.sm) {
                    Text(preset.name)
                        .font(AppFont.controlLabel)
                        .foregroundStyle(isActive ? Color.accent : Color.text1)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    if isActive {
                        if isModified {
                            Circle()
                                .fill(Color.accent)
                                .frame(width: 6, height: 6)
                        }
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accent)
                    }
                }

                // Spelled out, not an icon: applying this preset changes output
                // settings (format, quality, metadata), which must be unmissable.
                if let outputNote {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Image(systemName: "doc.badge.gearshape")
                            .font(.system(size: 9, weight: .semibold))
                        Text(outputNote)
                            .font(AppFont.body(9))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .foregroundStyle(Color.text2)
                    .accessibilityHidden(true)
                }
            }
            .padding(metrics.expandedBodyInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(stateStyle.backgroundColor, in: RoundedRectangle(cornerRadius: PresetPreviewCardLayout.cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: PresetPreviewCardLayout.cornerRadius)
                    .stroke(stateStyle.borderColor, lineWidth: 1)
            }
            .opacity(stateStyle.opacity)
        }
        .buttonStyle(.plain)
        .help(outputNote ?? "")
        .accessibilityLabel(accessibilityDescription)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
