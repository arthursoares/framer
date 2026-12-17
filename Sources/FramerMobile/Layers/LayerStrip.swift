import SwiftUI
import FramerCore

struct LayerStrip: View {
    @Environment(AppState.self) var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var layers: Binding<[CompositionLayer]> {
        Binding(
            get: { appState.editorLayers },
            set: { appState.editorLayers = $0 }
        )
    }

    @State private var draggingID: UUID?
    @State private var dropTargetIndex: Int?
    /// Set when a layer is added or duplicated so the strip (capped at 220pt)
    /// scrolls the new row into view.
    @State private var scrollTargetID: UUID?

    var body: some View {
        ScrollViewReader { proxy in
            stripContent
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

    private var stripContent: some View {
        ScrollView {
            VStack(spacing: 4) {
                if layers.wrappedValue.count > 1 {
                    // Render order is the array order (first layer applied first).
                    Text("Applied top → bottom")
                        .font(AppFont.body(11, weight: .regular))
                        .foregroundStyle(Color.text3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                        .accessibilityLabel("Layers are applied from top to bottom")
                }

                ForEach(Array(layers.wrappedValue.enumerated()), id: \.element.id) { index, layer in
                    let placement = dropPlacement(forRowAt: index, layerID: layer.id)
                    VStack(spacing: 0) {
                        // Drop indicator where the layer will actually land
                        if placement == .before {
                            dropIndicator
                        }

                        HStack(spacing: 0) {
                            NavigationLink(value: layer.id) {
                                LayerRow(layer: layer)
                            }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(layer.label)
                            .accessibilityValue(layer.summary(in: appState.currentConfig))
                            .accessibilityHint("Opens controls for this layer")
                            .accessibilityAction(named: Text("Move \(layer.label) up")) {
                                moveLayer(layer.id, direction: .up)
                            }
                            .accessibilityAction(named: Text("Move \(layer.label) down")) {
                                moveLayer(layer.id, direction: .down)
                            }
                            .accessibilityAction(named: Text("Duplicate \(layer.label) layer")) {
                                duplicateLayer(layer.id)
                            }
                            .accessibilityAction(named: Text("Delete \(layer.label) layer")) {
                                deleteLayer(layer.id)
                            }

                            LayerVisibilityButton(
                                layerName: layer.label,
                                isEnabled: layer.isEnabled,
                                action: { toggleVisibility(for: layer.id) }
                            )
                        }
                        .background(Color.surface2, in: RoundedRectangle(cornerRadius: CornerRadius.md))
                        .opacity(draggingID == layer.id ? 0.3 : (layer.isEnabled ? 1.0 : 0.65))
                        .draggable(layer.id.uuidString) {
                            Text(layer.label)
                                .font(AppFont.layerName)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.surface3, in: RoundedRectangle(cornerRadius: CornerRadius.md))
                                .overlay(RoundedRectangle(cornerRadius: CornerRadius.md).stroke(Color.accent.opacity(0.3), lineWidth: 1))
                                .onAppear { draggingID = layer.id }
                                // The preview goes away on drop and on cancel
                                // (released outside any row), so this clears both.
                                .onDisappear { clearDragState() }
                        }
                        .dropDestination(for: String.self) { items, _ in
                            clearDragState()
                            guard let droppedStr = items.first,
                                  let droppedID = UUID(uuidString: droppedStr) else { return false }
                            return moveDroppedLayer(droppedID, to: layer.id)
                        } isTargeted: { targeted in
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
                                dropTargetIndex = targeted ? index : (dropTargetIndex == index ? nil : dropTargetIndex)
                            }
                        }

                        if placement == .after {
                            dropIndicator
                        }
                    }
                    .id(layer.id)
                }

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
            .padding(.horizontal, 16)
        }
        .frame(maxHeight: dynamicTypeSize.isAccessibilitySize ? nil : 220)
    }

    /// Indicator side for the row being hovered, matching `LayerListMutation.move(_:to:)`.
    private func dropPlacement(forRowAt index: Int, layerID: UUID) -> LayerDropPlacement? {
        guard dropTargetIndex == index, let draggingID else { return nil }
        return LayerListMutation.dropPlacement(
            dragged: draggingID, target: layerID, in: layers.wrappedValue
        )
    }

    /// Every way a drag can end (drop, cancel, failed drop) lands here.
    private func clearDragState() {
        draggingID = nil
        dropTargetIndex = nil
    }

    private var dropIndicator: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(Color.accent)
                .frame(width: 5, height: 5)
            Rectangle()
                .fill(Color.accent)
                .frame(height: 2)
            Circle()
                .fill(Color.accent)
                .frame(width: 5, height: 5)
        }
        .padding(.vertical, 2)
        .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.8)))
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

    private func moveDroppedLayer(_ layerID: UUID, to targetID: UUID) -> Bool {
        var updated = layers.wrappedValue
        guard LayerListMutation.move(layerID, to: targetID, in: &updated) else { return false }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            layers.wrappedValue = updated
        }
        return true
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
    /// Optional so the row renders without app state (tests, previews).
    @Environment(AppState.self) private var appState: AppState?

    private var summary: String { layer.summary(in: appState?.currentConfig) }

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
}

/// Which side of the hovered row a dragged layer will land on.
enum LayerDropPlacement: Equatable {
    case before
    case after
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
        let destination = direction == .up ? index - 1 : index + 1
        guard layers.indices.contains(destination) else { return false }
        layers.swapAt(index, destination)
        return true
    }

    @discardableResult
    static func move(_ layerID: UUID, to targetID: UUID, in layers: inout [CompositionLayer]) -> Bool {
        guard layerID != targetID,
              let sourceIndex = layers.firstIndex(where: { $0.id == layerID }),
              let targetIndex = layers.firstIndex(where: { $0.id == targetID }) else { return false }
        let movedLayer = layers.remove(at: sourceIndex)
        layers.insert(movedLayer, at: targetIndex)
        return true
    }

    /// Where `move(_:to:)` puts `dragged` relative to `target`: dragging down
    /// lands below the target row, dragging up lands above it. Nil when there is
    /// no move (same row, or an unknown layer).
    static func dropPlacement(
        dragged: UUID,
        target: UUID,
        in layers: [CompositionLayer]
    ) -> LayerDropPlacement? {
        guard dragged != target,
              let sourceIndex = layers.firstIndex(where: { $0.id == dragged }),
              let targetIndex = layers.firstIndex(where: { $0.id == target }) else { return nil }
        return sourceIndex < targetIndex ? .after : .before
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
        case .adaptiveJPEG(let p): return p.summary
        }
    }

    /// `accessibilitySummary`, except an Adaptive JPEG layer the export won't
    /// use (PNG output, or a later enabled Adaptive JPEG layer) reads "Unused"
    /// instead of advertising its mode.
    func summary(in config: ProcessingConfig?) -> String {
        if case .adaptiveJPEG(let p) = self, let config,
           AdaptiveJPEGLayerStatus.resolve(layerID: p.id, isEnabled: p.enabled, config: config).isUnused {
            return "Unused"
        }
        return accessibilitySummary
    }
}
