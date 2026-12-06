import SwiftUI
import FramerCore

struct PresetPreviewRenderKey: Equatable {
    let photoID: UUID?
    let photoRotation: Int?
    let presets: [Preset]
}

private enum PresetPreviewGridLayout {
    static let actionVerticalPadding = 7.0
    static let saveCardBorderDash: [CGFloat] = [4]
}

struct PresetPreviewGrid: View {
    @Environment(AppState.self) var appState
    @Environment(\.sidebarMetrics) private var metrics
    // Thumbnails live on AppState (see presetThumbnails / presetThumbnailsKey)
    // so collapsing + re-expanding the Presets section doesn't discard work.
    // A single Task? (not a dictionary keyed by fresh UUIDs) is sufficient —
    // only one batch is ever in flight, and cancel-before-replace prevents
    // the .onChange-plus-.onAppear race where the first task's handle was
    // leaked under a one-use key and could never be cancelled.
    @State private var renderTask: Task<Void, Never>?
    @State private var renamingPreset: Preset?
    @State private var renameText = ""
    @State private var showingSavePrompt = false
    @State private var saveText = ""
    @State private var pendingDeletion: Preset?
    @State private var pendingUpdate: Preset?

    private let maxConcurrentPresetRenders = 4

    private var columns: [GridItem] {
        let inset = metrics.expandedBodyInset
        return [
            GridItem(.flexible(), spacing: inset),
            GridItem(.flexible(), spacing: inset),
            GridItem(.flexible(), spacing: inset),
        ]
    }

    private var renderKey: PresetPreviewRenderKey {
        PresetPreviewRenderKey(
            photoID: appState.selectedPhoto?.id,
            photoRotation: appState.selectedPhoto?.rotation,
            presets: appState.presets
        )
    }

    var body: some View {
        @Bindable var appState = appState

        VStack(alignment: .leading, spacing: metrics.expandedBodyInset) {
            if appState.isPresetModified, let activeName = appState.activePresetName {
                modifiedPresetBar(activeName)
            }

            LazyVGrid(columns: columns, spacing: metrics.expandedBodyInset) {
                ForEach(appState.presets) { preset in
                    let isActive = appState.activePresetName == preset.name
                    let hasPhoto = appState.selectedPhoto != nil
                    let thumbnail = hasPhoto ? appState.presetThumbnailCache.thumbnail(for: preset.id) : nil
                    let renderFailed = hasPhoto && thumbnail == nil && appState.presetThumbnailCache.hasFailed(presetID: preset.id)
                    PresetPreviewCard(
                        preset: preset,
                        isActive: isActive,
                        thumbnail: thumbnail,
                        isRendering: hasPhoto && thumbnail == nil && !renderFailed,
                        renderFailed: renderFailed,
                        isModified: isActive && appState.isPresetModified,
                        outputNote: PresetOutputSummary.description(
                            applying: preset.config,
                            over: appState.currentConfig
                        ),
                        onTap: { apply(preset) }
                    )
                    .contextMenu {
                        Button {
                            apply(preset)
                        } label: {
                            Label("Apply", systemImage: "checkmark.circle")
                        }
                        Button {
                            pendingUpdate = preset
                        } label: {
                            Label("Update with Current Settings", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .disabled(preset.config == appState.currentConfig)
                        Button {
                            renameText = preset.name
                            renamingPreset = preset
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        Button {
                            exportPreset(preset)
                        } label: {
                            Label("Export…", systemImage: "square.and.arrow.up")
                        }
                        Divider()
                        Button(role: .destructive) {
                            pendingDeletion = preset
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .confirmationDialog(
                        "Delete “\(preset.name)”?",
                        isPresented: Binding(
                            get: { pendingDeletion?.id == preset.id },
                            set: { if !$0, pendingDeletion?.id == preset.id { pendingDeletion = nil } }
                        ),
                        titleVisibility: .visible
                    ) {
                        Button("Delete Preset", role: .destructive) {
                            if appState.deletePreset(preset) {
                                appState.presetThumbnailCache.remove(presetID: preset.id)
                            }
                            pendingDeletion = nil
                        }
                        Button("Cancel", role: .cancel) { pendingDeletion = nil }
                    } message: {
                        Text("This removes the saved preset from Framer.")
                    }
                }

                saveCard
            }

            HStack(spacing: Spacing.sm) {
                supportActionButton("Import", systemImage: "square.and.arrow.down", action: importPresets)

                Spacer(minLength: metrics.expandedBodyInset)

                supportActionButton("Show in Finder", systemImage: "folder", action: showInFinder)
            }
        }

        .confirmationDialog(
            "Update “\(pendingUpdate?.name ?? "")”?",
            isPresented: Binding(
                get: { pendingUpdate != nil },
                set: { if !$0 { pendingUpdate = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingUpdate
        ) { preset in
            Button("Replace Saved Settings", role: .destructive) {
                appState.updatePreset(preset)
                pendingUpdate = nil
            }
            Button("Cancel", role: .cancel) { pendingUpdate = nil }
        } message: { _ in
            Text("This overwrites the saved preset with your current settings. It can’t be undone.")
        }
        .onChange(of: renderKey) { _, _ in
            schedulePreviewRenders()
        }
        .onAppear {
            schedulePreviewRenders()
        }
        .onDisappear {
            // Cancel in-flight work if the grid is torn down (section
            // collapse, window close, navigation). The @State Task would
            // otherwise keep running and write stale previews into
            // appState.presetThumbnailCache.thumbnails from the background actor context.
            renderTask?.cancel()
            renderTask = nil
        }
        .alert("Rename Preset", isPresented: Binding(
            get: { renamingPreset != nil },
            set: { if !$0 { renamingPreset = nil } }
        )) {
            TextField("Preset name", text: $renameText)
            Button("Cancel", role: .cancel) { renamingPreset = nil }
            Button("Rename") {
                if let preset = renamingPreset, appState.renamePreset(preset, to: renameText) {
                    renamingPreset = nil
                }
            }
            .disabled(appState.presetNameProblem(renameText, excluding: renamingPreset?.id) != nil)
        } message: {
            Text(appState.presetNameProblem(renameText, excluding: renamingPreset?.id) ?? "Choose a clear name for this preset.")
        }
        .alert(item: $appState.presetOperationAlert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
        }
    }

    private func apply(_ preset: Preset) {
        // One undoable "Apply Preset" step that also restores the previous
        // active preset name on undo.
        appState.applyPreset(preset)
    }

    /// Shown while the active preset has unsaved edits: says so, and offers
    /// the three ways out (overwrite it, keep as a new preset, or discard).
    private func modifiedPresetBar(_ activeName: String) -> some View {
        let activePreset = appState.presets.first { $0.name == activeName }

        return VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: Spacing.sm) {
                Circle()
                    .fill(Color.accent)
                    .frame(width: 6, height: 6)
                Text("Changes to “\(activeName)” aren’t saved")
                    .font(AppFont.controlLabel)
                    .foregroundStyle(Color.text1)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)

            if let activePreset {
                supportActionButton("Save Changes", systemImage: "square.and.arrow.down.on.square") {
                    pendingUpdate = activePreset
                }
            }

            HStack(spacing: Spacing.sm) {
                supportActionButton("Save as New", systemImage: "plus.square.on.square") {
                    saveText = suggestedPresetName
                    showingSavePrompt = true
                }
                supportActionButton("Revert", systemImage: "arrow.uturn.backward") {
                    appState.revertToAppliedPreset()
                }
            }
        }
    }

    private var saveCard: some View {
        Button {
            saveText = suggestedPresetName
            showingSavePrompt = true
        } label: {
            let supportStyle = SidebarStateStyle.hover

            VStack(alignment: .leading, spacing: metrics.expandedBodyInset) {
                ZStack {
                    RoundedRectangle(cornerRadius: CornerRadius.md)
                        .fill(Color.surface3)

                    Image(systemName: "plus")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.text2)
                }
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    RoundedRectangle(cornerRadius: CornerRadius.md)
                        .stroke(Color.borderDefault, lineWidth: 1)
                }

                HStack(spacing: Spacing.sm) {
                    Text("Save Preset")
                        .font(AppFont.controlLabel)
                        .foregroundStyle(Color.text1)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.text2)
                }
            }
            .padding(metrics.expandedBodyInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(supportStyle.backgroundColor, in: RoundedRectangle(cornerRadius: CornerRadius.lg))
            .overlay {
                RoundedRectangle(cornerRadius: CornerRadius.lg)
                    .strokeBorder(
                        supportStyle.borderColor,
                        style: StrokeStyle(lineWidth: 1, dash: PresetPreviewGridLayout.saveCardBorderDash)
                    )
            }
        }
        .buttonStyle(.plain)
        .alert("Save Preset", isPresented: $showingSavePrompt) {
            TextField("Preset name", text: $saveText)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if appState.saveCurrentPreset(named: saveText) {
                    showingSavePrompt = false
                }
            }
            .disabled(appState.presetNameProblem(saveText) != nil)
        } message: {
            Text(appState.presetNameProblem(saveText) ?? "Name these settings so you can find them again.")
        }
    }

    private func supportActionButton(
        _ title: LocalizedStringKey,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        let supportStyle = SidebarStateStyle.hover

        return Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(AppFont.buttonText)
                .foregroundStyle(Color.text1)
                .padding(.horizontal, metrics.outerInset)
                .padding(.vertical, PresetPreviewGridLayout.actionVerticalPadding)
                .frame(maxWidth: .infinity)
                .background(supportStyle.backgroundColor, in: RoundedRectangle(cornerRadius: CornerRadius.md))
                .overlay {
                    RoundedRectangle(cornerRadius: CornerRadius.md)
                        .stroke(supportStyle.borderColor, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Preview Rendering

    /// Refreshes `appState.presetThumbnailCache.thumbnails` against the current render key.
    /// - If the key changed since the cache was last populated, all stale
    ///   thumbnails are dropped and every preset is re-rendered.
    /// - If the key matches (common case: user expanded/collapsed the Presets
    ///   section without changing photo or preset list), only presets with
    ///   missing thumbnails are rendered — the rest are served from cache.
    private func schedulePreviewRenders() {
        // Cancel any in-flight work. Either we're about to re-enqueue the
        // same set (key changed) or we're going to filter down to just the
        // missing ones below.
        renderTask?.cancel()
        renderTask = nil

        guard let photo = appState.selectedPhoto else { return }

        let presets = appState.presets
        let currentKey = renderKey

        if appState.presetThumbnailCache.key != currentKey {
            // Input changed (new photo, rotation, or preset list) — cache is
            // stale. Drop everything and rebuild under the new key.
            appState.presetThumbnailCache.resetKey(currentKey)
        }

        // Only render presets that don't already have a thumbnail cached.
        // This is what makes the section collapse/expand cheap: when the view
        // remounts with the same key, `missingPresets` is empty.
        let missingPresets = presets.filter { appState.presetThumbnailCache.thumbnail(for: $0.id) == nil }
        guard !missingPresets.isEmpty else { return }

        let url = photo.url
        let rotation = photo.rotation
        let compactPreviewMaxDimension = 320

        renderTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }

            let processor = FrameProcessor()
            await withTaskGroup(of: Void.self) { group in
                var nextIndex = 0

                func enqueueNext() {
                    guard nextIndex < missingPresets.count else { return }
                    let preset = missingPresets[nextIndex]
                    nextIndex += 1

                    group.addTask {
                        guard !Task.isCancelled else { return }
                        do {
                            let cgImage = try await Task.detached {
                                try await processor.previewCGImage(
                                    for: url,
                                    config: preset.config,
                                    rotation: rotation,
                                    maxDimension: compactPreviewMaxDimension
                                )
                            }.value
                            guard !Task.isCancelled else { return }

                            let scale = NSScreen.main?.backingScaleFactor ?? 2.0
                            // Build the NSImage on the main actor — NSImage is
                            // not Sendable, so it must not be captured by the
                            // MainActor.run closure from this background context.
                            // The CGImage (Sendable) crosses the boundary instead.
                            await MainActor.run {
                                let preview = NSImage(cgImage: cgImage, size: NSSize(
                                    width: CGFloat(cgImage.width) / scale,
                                    height: CGFloat(cgImage.height) / scale
                                ))
                                appState.presetThumbnailCache.store(preview, for: preset.id)
                            }
                        } catch {
                            // Cancellation is routine (photo changed mid-render);
                            // only a real failure should show the error glyph.
                            guard !Task.isCancelled, !(error is CancellationError) else { return }
                            await MainActor.run {
                                appState.presetThumbnailCache.markFailed(presetID: preset.id)
                            }
                        }
                    }
                }

                for _ in 0..<min(maxConcurrentPresetRenders, missingPresets.count) {
                    enqueueNext()
                }

                while await group.next() != nil {
                    guard !Task.isCancelled else {
                        group.cancelAll()
                        return
                    }
                    enqueueNext()
                }
            }
        }
    }

    private var suggestedPresetName: String {
        let baseName = "Preset"
        let existingNames = Set(appState.presets.map(\.name))
        var name = baseName
        var counter = 1
        while existingNames.contains(name) {
            counter += 1
            name = "\(baseName) \(counter)"
        }
        return name
    }

    // MARK: - Import / Export

    private func exportPreset(_ preset: Preset) {
        guard let data = appState.presetExportData(preset) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(safeFilenameStem(preset.name)).json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                appState.reportPresetExportFailure(for: preset)
            }
        }
    }

    private func importPresets() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.json]
        panel.message = "Select preset .json files to import"
        if panel.runModal() == .OK {
            appState.importPresets(from: panel.urls)
        }
    }

    private func safeFilenameStem(_ name: String) -> String {
        let stem = name
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "_")
        return stem.isEmpty ? "Preset" : stem
    }

    private func showInFinder() {
        NSWorkspace.shared.open(appState.presetStore.storageDirectory)
    }
}
