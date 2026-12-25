import SwiftUI
import FramerCore

struct LayerStrip: View {
    @Environment(AppState.self) var appState
    /// Height of the whole editor; the list may use a share of it.
    let availableHeight: CGFloat
    let openLayer: (UUID) -> Void

    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 48
    /// Set when a layer is added or duplicated so the list scrolls the new row
    /// into view.
    @State private var scrollTargetID: UUID?
    @State private var headerHeight: CGFloat = 22
    @State private var footerHeight: CGFloat = 64

    private static let rowSpacing: CGFloat = 4
    private static let bottomPadding: CGFloat = 12

    private var layers: Binding<[CompositionLayer]> {
        Binding(
            get: { appState.editorLayers },
            set: { appState.editorLayers = $0 }
        )
    }

    var body: some View {
        if layers.wrappedValue.isEmpty {
            footer
                .padding(.horizontal, 16)
                .padding(.bottom, Self.bottomPadding)
        } else {
            layerList
                .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private var header: some View {
        if showsHeader {
            // Render order is the array order (first layer applied first).
            Text("Applied top → bottom")
                .font(AppFont.body(11, weight: .regular))
                .foregroundStyle(Color.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
                .background(Color.surface1)
                .accessibilityLabel("Layers are applied from top to bottom")
        }
    }

    private var showsHeader: Bool { layers.wrappedValue.count > 1 }

    @ViewBuilder
    private var footer: some View {
        if appState.usesLegacyFrame {
            Text(EditorConfigDefaults.legacyFrameNotice)
                .font(AppFont.body(12))
                .foregroundStyle(Color.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.surface2, in: RoundedRectangle(cornerRadius: CornerRadius.md))
        } else {
            addLayerButton
        }
    }

    /// A native list kept in edit mode: every row shows the system reorder grip,
    /// which lifts the row at once, moves its neighbours live and scrolls at the
    /// edges. (`.draggable` is for moving data between views: it needed a long
    /// press, showed a "copy" badge and gave no hint of where a row would land.)
    private var layerList: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(layers.wrappedValue) { layer in
                    row(for: layer)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(
                            RoundedRectangle(cornerRadius: CornerRadius.md).fill(Color.surface2)
                        )
                }
                .onMove { layers.wrappedValue.move(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.plain)
            .listRowSpacing(Self.rowSpacing)
            .scrollContentBackground(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .environment(\.defaultMinListRowHeight, rowHeight)
            .environment(\.editMode, .constant(.active))
            // Insets rather than siblings: UIKit cancels a reorder released
            // outside the list's bounds, so overshooting the first or last row
            // must still be inside them. Only a release on Add Layer itself cancels.
            .safeAreaInset(edge: .top, spacing: 0) {
                header.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                footer
                    .padding(.top, 8)
                    .padding(.bottom, Self.bottomPadding)
                    .background { Color.surface1.allowsHitTesting(false) }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
            }
            .frame(height: (showsHeader ? headerHeight : 0) + footerHeight + Self.listHeight(
                rowCount: layers.wrappedValue.count,
                rowHeight: rowHeight,
                availableHeight: availableHeight
            ))
            .onChange(of: scrollTargetID) { _, id in
                guard let id else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(50))
                    proxy.scrollTo(id, anchor: .center)
                    scrollTargetID = nil
                }
            }
        }
    }

    /// Room for the rows: all of them, up to a third of the editor so the photo
    /// stays the focus.
    static func listHeight(rowCount: Int, rowHeight: CGFloat, availableHeight: CGFloat) -> CGFloat {
        let content = CGFloat(rowCount) * (rowHeight + rowSpacing)
        return min(content, max(150, availableHeight * 0.34))
    }

    private func row(for layer: CompositionLayer) -> some View {
        let index = layers.wrappedValue.firstIndex { $0.id == layer.id } ?? 0
        let isFirst = index == 0
        let isLast = index == layers.wrappedValue.count - 1

        return HStack(spacing: 0) {
            Button { openLayer(layer.id) } label: {
                LayerRow(layer: layer)
            }
            // Plain also keeps the two buttons in this row independent; the
            // list's default style fires both from a tap anywhere.
            .buttonStyle(.plain)
            .accessibilityLabel(layer.label)
            .accessibilityValue(layer.accessibilitySummary)
            .accessibilityHint("Opens controls for this layer")
            .accessibilityActions {
                if !isFirst {
                    Button("Move \(layer.label) up") { moveLayer(layer.id, direction: .up) }
                }
                if !isLast {
                    Button("Move \(layer.label) down") { moveLayer(layer.id, direction: .down) }
                }
                Button("Duplicate \(layer.label) layer") { duplicateLayer(layer.id) }
                Button("Delete \(layer.label) layer") { deleteLayer(layer.id) }
            }

            LayerVisibilityButton(
                layerName: layer.label,
                isEnabled: layer.isEnabled,
                action: { toggleVisibility(for: layer.id) }
            )
        }
        .opacity(layer.isEnabled ? 1.0 : 0.65)
        .contextMenu {
            Button("Duplicate", systemImage: "plus.square.on.square") { duplicateLayer(layer.id) }
            if !isFirst {
                Button("Move to Top", systemImage: "arrow.up.to.line") { moveLayer(layer.id, direction: .top) }
            }
            if !isLast {
                Button("Move to Bottom", systemImage: "arrow.down.to.line") { moveLayer(layer.id, direction: .bottom) }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { deleteLayer(layer.id) }
        }
    }

    private var addLayerButton: some View {
        // Driven by the shared `LayerCatalog` (FramerCore) — the same grouped
        // list the macOS app shows.
        Menu {
            ForEach(LayerCatalog.groupedEntries, id: \.group) { section in
                Menu {
                    ForEach(section.entries) { entry in
                        Button { addLayer(entry.makeLayer()) } label: {
                            Label(entry.title, systemImage: entry.systemImage)
                        }
                        .accessibilityHint(entry.summary)
                    }
                } label: {
                    Label(section.group.title, systemImage: section.group.systemImage)
                }
            }
        } label: {
            HStack {
                Image(systemName: "plus.circle")
                Text("Add Layer")
            }
            .font(AppFont.controlLabel)
            .foregroundStyle(Color.text2)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
            .background(Color.surface2, in: RoundedRectangle(cornerRadius: CornerRadius.md))
        }
    }

    private func addLayer(_ layer: CompositionLayer) {
        layers.wrappedValue.append(layer)
        scrollTargetID = layer.id
    }

    private func duplicateLayer(_ layerID: UUID) {
        var updated = layers.wrappedValue
        guard let copyID = updated.duplicateLayer(id: layerID) else { return }
        layers.wrappedValue = updated
        scrollTargetID = copyID
    }

    private func toggleVisibility(for layerID: UUID) {
        updateLayers { LayerListMutation.toggleVisibility(of: layerID, in: &$0) }
    }

    private func moveLayer(_ layerID: UUID, direction: LayerMoveDirection) {
        updateLayers { LayerListMutation.move(layerID, direction: direction, in: &$0) }
    }

    private func deleteLayer(_ layerID: UUID) {
        updateLayers { LayerListMutation.delete(layerID, in: &$0) }
    }

    private func updateLayers(_ mutation: (inout [CompositionLayer]) -> Bool) {
        var updated = layers.wrappedValue
        guard mutation(&updated) else { return }
        layers.wrappedValue = updated
    }
}

struct LayerRow: View {
    let layer: CompositionLayer

    private var summary: String { layer.accessibilitySummary }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: layer.iconName)
                .foregroundStyle(layer.isEnabled ? Color.text2 : Color.text3)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(layer.label)
                    .font(AppFont.layerName)
                    .foregroundStyle(layer.isEnabled ? Color.text0 : Color.text2)
                    .fixedSize(horizontal: false, vertical: true)

                if !summary.isEmpty {
                    Text(summary)
                        .font(AppFont.badgeSummary)
                        .foregroundStyle(Color.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.text3)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        // Without this only the icon, text and chevron take taps.
        .contentShape(Rectangle())
    }
}

struct LayerVisibilityButton: View {
    let layerName: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(
                "Visibility for \(layerName)",
                systemImage: isEnabled ? "eye" : "eye.slash"
            )
                .labelStyle(.iconOnly)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isEnabled ? Color.text2 : Color.text3)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Visibility for \(layerName)")
        .accessibilityValue(isEnabled ? "Visible" : "Hidden")
        .accessibilityHint(isEnabled ? "Hides this layer" : "Shows this layer")
    }
}

enum LayerMoveDirection: Equatable {
    case up
    case down
    case top
    case bottom
}

enum LayerListMutation {
    @discardableResult
    static func toggleVisibility(of layerID: UUID, in layers: inout [CompositionLayer]) -> Bool {
        guard let index = layers.firstIndex(where: { $0.id == layerID }) else { return false }
        layers[index].isEnabled.toggle()
        return true
    }

    @discardableResult
    static func move(
        _ layerID: UUID,
        direction: LayerMoveDirection,
        in layers: inout [CompositionLayer]
    ) -> Bool {
        guard let index = layers.firstIndex(where: { $0.id == layerID }) else { return false }
        let destination = switch direction {
        case .up: index - 1
        case .down: index + 1
        case .top: layers.startIndex
        case .bottom: layers.endIndex - 1
        }
        guard destination != index, layers.indices.contains(destination) else { return false }
        layers.insert(layers.remove(at: index), at: destination)
        return true
    }

    @discardableResult
    static func delete(_ layerID: UUID, in layers: inout [CompositionLayer]) -> Bool {
        guard let index = layers.firstIndex(where: { $0.id == layerID }) else { return false }
        layers.remove(at: index)
        return true
    }
}

extension CompositionLayer {
    var accessibilitySummary: String {
        if !isEnabled { return "Disabled" }
        switch self {
        case .border(let p):
            switch p.thickness {
            case .pixels(let px): return "\(px)px"
            case .percent(let pct): return "\(Int(pct))%"
            }
        case .padding(let p): return "\(p.thickness)px"
        case .canvas(let p): return "\(p.width)×\(p.height)"
        case .resize(let p): return "max \(p.maxWidth)×\(p.maxHeight)"
        case .overlay(let p):
            if p.overlayName.isEmpty { return "None" }
            return "\(p.kind.label) \(Int(p.opacity))%"
        case .orientation(let p): return p.target.rawValue.capitalized
        case .caption(let p):
            switch p.mode {
            case .template: return "Template"
            case .custom: return "Custom"
            case .none: return "Off"
            }
        case .dither(let p): return p.algorithm.label
        case .aspectRatio(let p): return "\(p.ratioWidth):\(p.ratioHeight)"
        case .lut(let p): return p.lutName.isEmpty ? "None" : p.lutName
        // The row title already names the effect; only non-default
        // blend/opacity is worth a second line (empty → line hidden).
        case .shader, .gpuEffect: return compositeSummary
        // Legacy layer: now the Output → Optimize JPEG setting (never listed).
        case .adaptiveJPEG: return ""
        }
    }
}
