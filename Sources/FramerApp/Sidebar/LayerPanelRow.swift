import SwiftUI
import FramerCore

struct LayerPanelRowResolvedState: Equatable, Sendable {
    let chassis: SidebarState
    let availability: SidebarState
}

enum LayerPanelRowStateResolver {
    static func resolve(
        isExpanded: Bool,
        isHovering: Bool,
        isEnabled: Bool,
        isDragging: Bool,
        isDropTarget: Bool
    ) -> LayerPanelRowResolvedState {
        let chassis: SidebarState

        if isDropTarget {
            chassis = .dropTarget
        } else if isDragging {
            chassis = .dragging
        } else if isExpanded {
            chassis = .expanded
        } else if isHovering {
            chassis = .hover
        } else {
            chassis = .default
        }

        return LayerPanelRowResolvedState(
            chassis: chassis,
            availability: isEnabled ? .default : .disabled
        )
    }
}

struct LayerPanelRow: View {
    @Binding var layer: CompositionLayer
    let isDragging: Bool
    let isDropTarget: Bool
    let onDelete: () -> Void
    var onMoveUp: (() -> Void)?
    var onMoveDown: (() -> Void)?
    /// Invoked when a reorder drag begins from this row's grip handle, so the
    /// owning list can mark the row as the active drag source.
    var onDragStart: () -> Void = {}
    /// Inserts a copy of this layer directly below it. Nil hides the command.
    var onDuplicate: (() -> Void)?

    @State private var isHovering = false
    @State private var isExpanded: Bool
    @State private var isHoveringVisibilityToggle = false
    @State private var isHoveringDelete = false
    @FocusState private var isDeleteFocused: Bool

    /// - Parameter startsExpanded: true for a layer the user has just added
    ///   or duplicated, so its controls are immediately visible. Only read
    ///   when the row is first created.
    init(
        layer: Binding<CompositionLayer>,
        isDragging: Bool,
        isDropTarget: Bool,
        startsExpanded: Bool = false,
        onDelete: @escaping () -> Void,
        onMoveUp: (() -> Void)? = nil,
        onMoveDown: (() -> Void)? = nil,
        onDragStart: @escaping () -> Void = {},
        onDuplicate: (() -> Void)? = nil
    ) {
        _layer = layer
        self.isDragging = isDragging
        self.isDropTarget = isDropTarget
        self.onDelete = onDelete
        self.onMoveUp = onMoveUp
        self.onMoveDown = onMoveDown
        self.onDragStart = onDragStart
        self.onDuplicate = onDuplicate
        _isExpanded = State(initialValue: startsExpanded)
    }

    @Environment(\.sidebarMetrics) private var metrics
    /// Optional: only the Adaptive JPEG badge reads it (to say "Unused"), and
    /// rows hosted without app state (tests, snapshots) must still render.
    @Environment(AppState.self) private var appState: AppState?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: LayerPanelRowLayout.headerSpacing) {
                dragHandle

                Button(action: toggleExpanded) {
                    HStack(spacing: LayerPanelRowLayout.headerSpacing) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.text3)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .frame(width: LayerPanelRowLayout.disclosureSize, height: LayerPanelRowLayout.disclosureSize)

                        Image(systemName: layer.iconName)
                            .foregroundStyle(iconColor)
                            .frame(width: LayerPanelRowLayout.iconWidth)

                        Text(layer.label)
                            .font(AppFont.layerName)
                            .foregroundStyle(titleColor)

                        Spacer()

                        if !layerSummary.isEmpty {
                            Text(layerSummary)
                                .font(AppFont.badgeSummary)
                                .foregroundStyle(summaryColor)
                                .padding(.horizontal, LayerPanelRowLayout.badgeHorizontalPadding)
                                .padding(.vertical, LayerPanelRowLayout.badgeVerticalPadding)
                                .background(Color.surface4, in: Capsule())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(layer.label)
                .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                .accessibilityHint("Expand or collapse layer controls")
                // VoiceOver / Switch Control equivalents of the drag handle,
                // context menu and hover-only delete button (mirrors the iOS
                // layer strip's custom actions).
                .accessibilityAction(named: Text("Move \(layer.label) up")) { onMoveUp?() }
                .accessibilityAction(named: Text("Move \(layer.label) down")) { onMoveDown?() }
                .accessibilityAction(named: Text("Duplicate \(layer.label) layer")) { onDuplicate?() }
                .accessibilityAction(named: Text("Delete \(layer.label) layer")) { onDelete() }

                Button {
                    layer.isEnabled.toggle()
                } label: {
                    Image(systemName: layer.isEnabled ? "eye" : "eye.slash")
                        .font(.caption)
                        .foregroundStyle(visibilityIconColor)
                        .frame(width: LayerPanelRowLayout.visibilityWidth, height: LayerPanelRowLayout.visibilityHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isHoveringVisibilityToggle = $0 }
                .help(layer.isEnabled ? "Hide layer" : "Show layer")
                .accessibilityLabel(layer.isEnabled ? "Disable layer" : "Enable layer")

                Button {
                    onDelete()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2)
                        .foregroundStyle(deleteIconColor)
                        .frame(width: LayerPanelRowLayout.deleteWidth, height: LayerPanelRowLayout.deleteHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($isDeleteFocused)
                .onHover { isHoveringDelete = $0 }
                // Revealed on row hover or keyboard focus. Resting 0.4 opacity
                // made a small destructive target look permanently armed next
                // to the visibility toggle. Always laid out, so showing it
                // never shifts the row; the context menu and VoiceOver action
                // cover non-pointer use.
                .opacity(isHovering || isDeleteFocused ? 1 : 0)
                .motion(LayerPanelRowLayout.hoverAnimation, value: isHovering)
                .padding(.leading, LayerPanelRowLayout.deleteLeadingGap)
                .help("Delete layer (⌘Z to undo)")
                .accessibilityLabel("Delete layer")
            }
            .padding(.horizontal, LayerPanelRowLayout.headerHorizontalPadding)
            .padding(.vertical, LayerPanelRowLayout.headerVerticalPadding)
            .onHover { isHovering = $0 }

            if isExpanded {
                VStack(alignment: .leading, spacing: LayerPanelRowLayout.controlsSpacing) {
                    layerControls
                }
                .padding(.top, LayerPanelRowLayout.expandedTopPadding)
                .padding(.bottom, LayerPanelRowLayout.expandedBottomPadding)
                .padding(.leading, LayerPanelRowChassis.expandedLeadingInset(metrics: metrics))
                .padding(.trailing, LayerPanelRowChassis.expandedTrailingInset(metrics: metrics))
                .foregroundStyle(Color.text1)
                .tint(Color.accent)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.md)
                .fill(chassisStyle.backgroundColor)
        )
        .opacity(rowOpacity)
        .overlay(
            RoundedRectangle(cornerRadius: CornerRadius.md)
                .stroke(chassisStyle.borderColor, lineWidth: 1)
        )
        .contextMenu {
            if let onMoveUp {
                Button { onMoveUp() } label: {
                    Label("Move Up", systemImage: "chevron.up")
                }
            }

            if let onMoveDown {
                Button { onMoveDown() } label: {
                    Label("Move Down", systemImage: "chevron.down")
                }
            }

            if let onDuplicate {
                Divider()

                Button { onDuplicate() } label: {
                    Label("Duplicate Layer", systemImage: "plus.square.on.square")
                }
            }

            Divider()

            Button {
                layer.isEnabled.toggle()
            } label: {
                Label(
                    layer.isEnabled ? "Disable Layer" : "Enable Layer",
                    systemImage: layer.isEnabled ? "eye.slash" : "eye"
                )
            }

            Divider()

            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("Delete Layer", systemImage: "trash")
            }
        }
    }

    private var resolvedState: LayerPanelRowResolvedState {
        LayerPanelRowStateResolver.resolve(
            isExpanded: isExpanded,
            isHovering: isHovering,
            isEnabled: layer.isEnabled,
            isDragging: isDragging,
            isDropTarget: isDropTarget
        )
    }

    private var chassisStyle: SidebarStateStyle {
        SidebarStateStyle.style(for: resolvedState.chassis)
    }

    private var availabilityStyle: SidebarStateStyle {
        SidebarStateStyle.style(for: resolvedState.availability)
    }

    private var rowOpacity: Double {
        resolvedState.chassis == .dragging ? chassisStyle.opacity : availabilityStyle.opacity
    }

    private var titleColor: Color {
        resolvedState.availability == .disabled ? availabilityStyle.foregroundColor : chassisStyle.foregroundColor
    }

    private var iconColor: Color {
        resolvedState.availability == .disabled ? availabilityStyle.foregroundColor : Color.text2
    }

    private var summaryColor: Color {
        resolvedState.availability == .disabled ? availabilityStyle.foregroundColor : Color.text2
    }

    private var visibilityIconColor: Color {
        if isHoveringVisibilityToggle {
            return Color.text1
        }

        return layer.isEnabled ? Color.text2 : Color.text3
    }

    private var deleteIconColor: Color {
        isHoveringDelete ? Color.error : Color.text3
    }

    private func toggleExpanded() {
        Motion.withAnimation(LayerPanelRowLayout.expandAnimation) {
            isExpanded.toggle()
        }
    }

    /// Standalone reorder grip. Kept OUT of the disclosure `Button` on purpose:
    /// when `.draggable` was attached to the whole row (and the row body was a
    /// button), the button's press gesture swallowed the drag, so reordering
    /// barely worked — notably worse on macOS Sequoia. Isolating the drag on a
    /// non-button handle lets the system drag gesture start cleanly.
    private var dragHandle: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 11))
            .foregroundStyle(Color.text3)
            .opacity(0.6)
            .frame(width: LayerPanelRowLayout.handleWidth, height: LayerPanelRowLayout.handleHitHeight)
            .contentShape(Rectangle())
            .draggable(layer.id.uuidString) { dragPreview }
            .help("Drag to reorder layer")
            .accessibilityLabel("Reorder handle")
            .accessibilityHint("Drag to reorder this layer")
    }

    private var dragPreview: some View {
        Label(layer.label, systemImage: layer.iconName)
            .foregroundStyle(SidebarStateStyle.dragging.foregroundColor)
            .padding(.horizontal, Spacing.md)
            .padding(.vertical, Spacing.sm)
            .background(
                SidebarStateStyle.dragging.backgroundColor,
                in: RoundedRectangle(cornerRadius: CornerRadius.md)
            )
            .overlay(
                RoundedRectangle(cornerRadius: CornerRadius.md)
                    .stroke(SidebarStateStyle.dragging.borderColor, lineWidth: 1)
            )
            .onAppear { onDragStart() }
    }

    @ViewBuilder
    private var layerControls: some View {
        switch layer {
        case .border(let params):
            BorderLayerControls(params: params) { layer = .border($0) }
        case .padding(let params):
            PaddingLayerControls(params: params) { layer = .padding($0) }
        case .canvas(let params):
            CanvasLayerControls(params: params) { layer = .canvas($0) }
        case .resize(let params):
            ResizeLayerControls(params: params) { layer = .resize($0) }
        case .overlay(let params):
            OverlayLayerControls(params: params) { layer = .overlay($0) }
        case .orientation(let params):
            OrientationLayerControls(params: params) { layer = .orientation($0) }
        case .caption(let params):
            CaptionLayerControls(params: params) { layer = .caption($0) }
        case .dither(let params):
            DitherLayerControls(params: params) { layer = .dither($0) }
        case .aspectRatio(let params):
            AspectRatioLayerControls(params: params) { layer = .aspectRatio($0) }
        case .lut(let params):
            LUTLayerControls(params: params) { layer = .lut($0) }
        case .shader(let params):
            ShaderLayerControls(params: params) { layer = .shader($0) }
        case .gpuEffect(let params):
            GPUEffectLayerControls(params: params) { layer = .gpuEffect($0) }
        case .adaptiveJPEG(let params):
            AdaptiveJPEGLayerControls(params: params) { layer = .adaptiveJPEG($0) }
        }
    }

    private var layerSummary: String {
        if !layer.isEnabled {
            return "Disabled"
        }

        switch layer {
        case .border(let params):
            switch params.thickness {
            case .pixels(let pixels):
                return "\(pixels)px"
            case .percent(let percent):
                return "\(Int(percent))%"
            }
        case .padding(let params):
            return "\(params.thickness)px"
        case .canvas(let params):
            return "\(params.width)x\(params.height)"
        case .resize(let params):
            return "max \(params.maxWidth)x\(params.maxHeight)"
        case .overlay(let params):
            if params.overlayName.isEmpty {
                return "None"
            }

            return "\(params.kind.label) \(Int(params.opacity))%"
        case .orientation(let params):
            return params.target.rawValue.capitalized
        case .caption(let params):
            switch params.mode {
            case .template:
                return "Template"
            case .custom:
                return "Custom"
            case .none:
                return "Off"
            }
        case .dither(let params):
            return params.algorithm.label
        case .aspectRatio(let params):
            return "\(params.ratioWidth):\(params.ratioHeight)"
        case .lut(let params):
            return params.lutName.isEmpty ? "None" : params.lutName
        case .shader, .gpuEffect:
            // The row title already names the effect; the badge only carries
            // non-default blend/opacity (empty → no badge).
            return layer.compositeSummary
        case .adaptiveJPEG(let params):
            // Collapsed rows must not advertise a policy the export won't
            // use (PNG output, or a later enabled Adaptive JPEG layer).
            if let config = appState?.currentConfig,
               AdaptiveJPEGLayerStatus.resolve(layerID: params.id, isEnabled: params.enabled, config: config).isUnused {
                return "Unused"
            }
            return params.summary
        }
    }
}

/// Chassis layout constants that are metrics-derived (not raw `Spacing.*`).
/// Exposed internal so `LayerPanelRowLayoutTests` can assert the contract
/// without view-hierarchy introspection. A regression that hard-codes a
/// different value in `LayerPanelRow.body` would fail the test because the
/// body uses the same entry points below.
enum LayerPanelRowChassis {
    /// Leading padding applied to the expanded body so its inner editor
    /// label column aligns with the section grid's outer inset. Replaces
    /// the pass-1 `Spacing.xl + Spacing.xs` (20pt) fixed value.
    static func expandedLeadingInset(metrics: SidebarMetrics) -> CGFloat {
        metrics.outerInset
    }

    /// Trailing padding on the expanded body. Kept half the leading inset
    /// so layer rows stay visually tight on the right edge.
    static func expandedTrailingInset(metrics: SidebarMetrics) -> CGFloat {
        metrics.outerInset / 2
    }
}

private enum LayerPanelRowLayout {
    static let headerSpacing = Spacing.sm
    static let disclosureSize = Spacing.xl
    static let handleWidth = Spacing.xl + Spacing.xs
    /// Vertical hit area for the drag grip — matched to the eye/delete controls
    /// so the handle is comfortably grabbable without enlarging the row.
    static let handleHitHeight = Spacing.xl + Spacing.xs
    static let iconWidth = Spacing.xl + Spacing.xs
    static let badgeHorizontalPadding = Spacing.sm
    static let badgeVerticalPadding = Spacing.xs / 2
    static let visibilityWidth = Spacing.xl + (Spacing.xs * 2)
    static let visibilityHeight = Spacing.xl + Spacing.xs
    static let deleteWidth = Spacing.xl + Spacing.xs
    /// Extra gap between the visibility toggle and the delete button so the
    /// destructive control isn't a near-miss of the adjacent toggle.
    static let deleteLeadingGap = Spacing.xs
    static let deleteHeight = Spacing.xl + Spacing.xs
    static let headerHorizontalPadding = Spacing.xs * 2
    static let headerVerticalPadding = Spacing.xs * 2
    static let controlsSpacing = Spacing.md
    static let expandedTopPadding = Spacing.xs * 2
    static let expandedBottomPadding = Spacing.sm * 2
    static let hoverAnimation = Animation.easeInOut(duration: 0.15)
    static let expandAnimation = Animation.easeInOut(duration: 0.15)
}
