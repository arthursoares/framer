import SwiftUI
import AppKit
import FramerCore

// MARK: - LayerListSection

struct LayerListSection: View {
    @Binding var layers: [CompositionLayer]
    @State private var draggingLayerID: UUID?
    @State private var dropTargetIndex: Int?
    /// The layer most recently added or duplicated. Its row is created
    /// expanded (`startsExpanded`) and the list scrolls to it.
    @State private var newlyAddedLayerID: UUID?

    var body: some View {
        SidebarSection("LAYERS (\(layers.count))", metrics: SidebarMetrics(expandedBodyInset: 0)) {
            ScrollViewReader { proxy in
                layerStack
                    .onChange(of: newlyAddedLayerID) { _, id in
                        guard let id else { return }
                        // Let the new (expanded) row lay out before scrolling to it.
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(80))
                            proxy.scrollTo(id, anchor: .top)
                        }
                    }
            }
        }
    }

    private var layerStack: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if layers.count > 1 {
                // Render order is the array order: FrameProcessor
                // .applyConfiguredLayers iterates `layers` first to last,
                // each layer consuming the previous layer's output.
                Text("Applied top → bottom")
                    .font(AppFont.controlLabel)
                    .foregroundStyle(Color.text3)
                    .padding(.horizontal, Spacing.xs * 2)
                    .accessibilityLabel("Layers are applied from top to bottom")
            }

            ForEach(Array(layers.enumerated()), id: \.element.id) { index, layer in
                LayerPanelRow(
                    layer: binding(for: layer),
                    isDragging: draggingLayerID == layer.id,
                    isDropTarget: dropTargetIndex == index,
                    startsExpanded: layer.id == newlyAddedLayerID,
                    onDelete: { removeLayer(at: index) },
                    onMoveUp: index > 0 ? { moveLayer(from: index, to: index - 1) } : nil,
                    onMoveDown: index < layers.count - 1 ? { moveLayer(from: index, to: index + 1) } : nil,
                    onDragStart: { draggingLayerID = layer.id },
                    onDuplicate: { duplicateLayer(id: layer.id) }
                )
                .id(layer.id)
                // Drop indicator is an overlay rather than a view inserted
                // into the layout flow: inserting it used to push the row
                // down on hover, sliding it out from under the cursor and
                // flipping `isTargeted` off — a flicker loop that made drops
                // hard to land. An overlay never reflows the list.
                .overlay(alignment: .top) {
                    if dropTargetIndex == index {
                        dropIndicator
                            .offset(y: -Spacing.xs)
                    }
                }
                .dropDestination(for: String.self) { items, _ in
                    dropTargetIndex = nil
                    draggingLayerID = nil
                    guard let droppedIDString = items.first,
                          let droppedID = UUID(uuidString: droppedIDString),
                          let fromIndex = layers.firstIndex(where: { $0.id == droppedID }),
                          fromIndex != index else { return false }

                    let toOffset = index > fromIndex ? index + 1 : index

                    Motion.withAnimation(.easeInOut(duration: 0.2)) {
                        layers.move(fromOffsets: IndexSet(integer: fromIndex), toOffset: toOffset)
                    }
                    return true
                } isTargeted: { targeted in
                    Motion.withAnimation(.easeInOut(duration: 0.15)) {
                        dropTargetIndex = targeted ? index : (dropTargetIndex == index ? nil : dropTargetIndex)
                    }
                }
            }

            addLayerMenu
                .padding(.top, Spacing.xs)
        }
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
        .transition(.opacity.combined(with: .scale(scale: 0.8)))
    }

    private var addLayerMenu: some View {
        // Driven by the shared `LayerCatalog` (FramerCore) — the same
        // grouped list the iOS app shows. Every entry builds its layer with
        // default parameters; `.shader` / `.gpuEffect` entries are pre-scoped
        // to one style/kind so each reads as its own first-class filter.
        Menu {
            ForEach(LayerCatalog.groupedEntries, id: \.group) { section in
                Menu {
                    ForEach(section.entries) { entry in
                        Button { addLayer(entry.makeLayer()) } label: {
                            Label(entry.title, systemImage: entry.systemImage)
                        }
                        .help(entry.summary)
                    }
                } label: {
                    Label(section.group.title, systemImage: section.group.systemImage)
                }
            }
        } label: {
            Label("Add Layer", systemImage: "plus.circle")
                .foregroundStyle(Color.text2)
        }
    }

    // Layer mutations no longer register undo here — every config edit
    // (including these) is captured by the ConfigUndoCoalescer hook in
    // ContentView, which coalesces slider bursts and covers controls this
    // per-call plumbing never reached.
    private func removeLayer(at index: Int) {
        _ = Motion.withAnimation(.easeInOut(duration: 0.2)) {
            layers.remove(at: index)
        }
    }

    /// Appends at the end of the stack (the last layer to be applied), then
    /// expands and scrolls to the new row so the user lands on its controls.
    private func addLayer(_ layer: CompositionLayer) {
        newlyAddedLayerID = layer.id
        Motion.withAnimation(.easeInOut(duration: 0.2)) {
            layers.append(layer)
        }
    }

    private func duplicateLayer(id: UUID) {
        var updated = layers
        guard let copyID = updated.duplicateLayer(id: id) else { return }
        newlyAddedLayerID = copyID
        Motion.withAnimation(.easeInOut(duration: 0.2)) {
            layers = updated
        }
    }

    private func moveLayer(from source: Int, to destination: Int) {
        Motion.withAnimation(.easeInOut(duration: 0.2)) {
            layers.swapAt(source, destination)
        }
    }

    /// ID-keyed binding. Previously this was indexed by `Int`, which captured
    /// the index at creation time — SwiftUI reads a detail view's binding
    /// once after its row is deleted or reordered (before the view is torn
    /// down), and `layers[staleIdx]` went out of bounds. Looking up by
    /// `layer.id` keeps the read valid across any structural mutation.
    ///
    /// The captured `fallback` is the layer value as of binding-creation
    /// time. It's only used if the layer has been removed AND `layers` is
    /// empty (deleting the last row) — SwiftUI's teardown tick would
    /// otherwise read `layers[0]` on an empty array. Returning the
    /// snapshot lets the dying view finish its render cycle cleanly.
    private func binding(for layer: CompositionLayer) -> Binding<CompositionLayer> {
        let id = layer.id
        let fallback = layer
        return Binding(
            get: { layers.first(where: { $0.id == id }) ?? fallback },
            set: { newValue in
                if let idx = layers.firstIndex(where: { $0.id == id }) {
                    layers[idx] = newValue
                }
            }
        )
    }
}
