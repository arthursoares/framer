import SwiftUI
import FramerCore

/// The order the preset strip shows cards in.
///
/// `PresetStore.list()` sorts by name, which puts the capitalised "GPU …" and
/// "Shader …" effect presets ahead of the lowercase framing ones. A first
/// session should meet plain framing before effects, and someone with saved
/// presets should find those first. Built-ins are recognised by identity, not
/// name, so renaming or updating one doesn't move it.
enum MobilePresetShelf {
    /// Presets the person saved, then the framing built-ins in Core's
    /// simplest-first order, then the effect built-ins. Each group keeps the
    /// store's order. Independent of the active preset, so applying a card never
    /// reshuffles the strip.
    static func ordered(_ presets: [Preset]) -> [Preset] {
        let builtIns = PresetStore.builtInPresetIDs
        let framingIDs = PresetStore.framingPresetIDs
        let framingSet = Set(framingIDs)
        let saved = presets.filter { !builtIns.contains($0.id) }
        let framing = framingIDs.compactMap { id in presets.first { $0.id == id } }
        let effects = presets.filter { builtIns.contains($0.id) && !framingSet.contains($0.id) }
        return saved + framing + effects
    }

    /// Shown instead of preset cards while there is no photo to preview them on.
    static let noPhotoHint = "Add a photo to preview presets"
}

struct PresetStrip: View {
    @Environment(AppState.self) var appState
    let cache: PresetPreviewCache
    @State private var showingImporter = false
    @State private var renamingPreset: Preset?
    @State private var renameText = ""
    @State private var saveText = ""
    @State private var pendingDeletion: Preset?
    @State private var pendingUpdate: Preset?

    private func apply(_ preset: Preset) {
        appState.applyPreset(preset)
    }

    @ViewBuilder
    private func presetCard(_ preset: Preset) -> some View {
        let isActive = appState.activePresetName == preset.name
        let isModified = isActive && appState.isPresetModified
        let outputNote = PresetOutputSummary.description(
            applying: preset.config,
            over: appState.currentConfig
        )
        PresetCard(
            preset: preset,
            isActive: isActive,
            isModified: isModified,
            outputNote: outputNote,
            thumbnail: cache.previews[preset.id],
            onTap: { apply(preset) }
        )
        .contextMenu {
            if let outputNote {
                // Informational only: applying this preset also switches output settings.
                Button {} label: {
                    Label(outputNote, systemImage: "doc.badge.gearshape")
                }
                .disabled(true)
            }
            Button {
                apply(preset)
            } label: {
                Label("Apply", systemImage: "checkmark.circle")
            }
            if isModified {
                Button {
                    appState.revertToAppliedPreset()
                } label: {
                    Label("Revert Changes", systemImage: "arrow.uturn.backward")
                }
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
        // Long-press menus are invisible to VoiceOver users: expose the same actions.
        .accessibilityAction(named: "Update with Current Settings") { pendingUpdate = preset }
        .accessibilityAction(named: "Rename") {
            renameText = preset.name
            renamingPreset = preset
        }
        .accessibilityAction(named: "Export") { exportPreset(preset) }
        .accessibilityAction(named: "Delete") { pendingDeletion = preset }
    }

    var body: some View {
        @Bindable var appState = appState

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Save and Import lead the strip so they never sit behind a long scroll.
                // Save card
                Button {
                    saveText = suggestedPresetName
                    appState.showingSavePresetSheet = true
                } label: {
                    VStack(spacing: 0) {
                        ZStack {
                            Color.surface3
                            Image(systemName: "plus")
                                .font(.system(size: 16))
                                .foregroundStyle(Color.text3)
                        }
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: CornerRadius.md))
                        .overlay(
                            RoundedRectangle(cornerRadius: CornerRadius.md)
                                .strokeBorder(Color.text3, style: StrokeStyle(lineWidth: 1, dash: [4]))
                        )

                        Text("Save")
                            .font(AppFont.body(11))
                            .foregroundStyle(Color.text2)
                            .padding(.top, 4)
                    }
                    .frame(width: 72)
                }
                .buttonStyle(.plain)

                // Import card
                Button {
                    showingImporter = true
                } label: {
                    VStack(spacing: 0) {
                        ZStack {
                            Color.surface3.opacity(0.5)
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 14))
                                .foregroundStyle(Color.text3)
                        }
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: CornerRadius.md))
                        .overlay(
                            RoundedRectangle(cornerRadius: CornerRadius.md)
                                .strokeBorder(Color.text3.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4]))
                        )

                        Text("Import")
                            .font(AppFont.body(11))
                            .foregroundStyle(Color.text2)
                            .padding(.top, 4)
                    }
                    .frame(width: 72)
                }
                .buttonStyle(.plain)

                if appState.selectedPhoto == nil {
                    // Cards without a photo would be blank thumbnails.
                    Text(MobilePresetShelf.noPhotoHint)
                        .font(AppFont.body(13))
                        .foregroundStyle(Color.text3)
                        .padding(.horizontal, 8)
                        .frame(maxHeight: .infinity)
                } else {
                    ForEach(MobilePresetShelf.ordered(appState.presets)) { preset in
                        presetCard(preset)
                        .confirmationDialog(
                            "Delete “\(preset.name)”?",
                            isPresented: Binding(
                                get: { pendingDeletion?.id == preset.id },
                                set: { if !$0, pendingDeletion?.id == preset.id { pendingDeletion = nil } }
                            ),
                            titleVisibility: .visible
                        ) {
                            Button("Delete Preset", role: .destructive) {
                                appState.deletePreset(preset)
                                pendingDeletion = nil
                            }
                            Button("Cancel", role: .cancel) { pendingDeletion = nil }
                        } message: {
                            Text("This removes the saved preset from Framer.")
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 100)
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
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                appState.importPresets(from: urls)
            case .failure(let error):
                if (error as? CocoaError)?.code == .userCancelled { return }
                appState.presetOperationAlert = PresetOperationAlert(
                    title: "Presets Not Imported",
                    message: "Framer couldn’t open the selected files. Try choosing them again."
                )
            }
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
        .alert("Save Preset", isPresented: $appState.showingSavePresetSheet) {
            TextField("Preset name", text: $saveText)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                appState.saveCurrentPreset(named: saveText)
            }
            .disabled(appState.presetNameProblem(saveText) != nil)
        } message: {
            Text(appState.presetNameProblem(saveText) ?? "Name these settings so you can find them again.")
        }
        .alert(item: $appState.presetOperationAlert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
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

    private func exportPreset(_ preset: Preset) {
        guard let data = appState.presetExportData(preset) else { return }
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FramerPresetExports", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let tempURL = exportDirectory.appendingPathComponent(AppState.safePresetFilename(for: preset.name))
        do {
            try FileManager.default.createDirectory(at: exportDirectory, withIntermediateDirectories: true)
            try data.write(to: tempURL, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: exportDirectory)
            appState.reportPresetExportFailure(for: preset)
            return
        }
        let activityVC = UIActivityViewController(activityItems: [tempURL], applicationActivities: nil)
        activityVC.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: exportDirectory)
        }
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootVC = windowScene.windows.first?.rootViewController else {
            try? FileManager.default.removeItem(at: exportDirectory)
            appState.reportPresetExportFailure(for: preset)
            return
        }
        var presenter = rootVC
        while let presented = presenter.presentedViewController { presenter = presented }
        activityVC.popoverPresentationController?.sourceView = presenter.view
        presenter.present(activityVC, animated: true)
    }
}

struct PresetCard: View {
    let preset: Preset
    let isActive: Bool
    /// True for the active preset when the current settings differ from it.
    var isModified = false
    /// e.g. "Sets output: PNG" — present when applying would change output settings.
    var outputNote: String?
    let thumbnail: UIImage?
    let onTap: () -> Void

    private var accessibilityDescription: String {
        var parts = [preset.name]
        if isActive { parts.append(isModified ? "active, modified" : "active") }
        if let outputNote { parts.append(outputNote) }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                ZStack {
                    Color.surface3
                    if let thumb = thumbnail {
                        Image(uiImage: thumb)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.md))
                .overlay(
                    RoundedRectangle(cornerRadius: CornerRadius.md)
                        .stroke(isActive ? Color.accent : .clear, lineWidth: 2)
                )
                .shadow(color: isActive ? Color.accent.opacity(0.25) : .clear, radius: 6)
                .overlay(alignment: .topTrailing) {
                    if isActive {
                        Circle()
                            .fill(Color.accent)
                            .frame(width: 14, height: 14)
                            .overlay {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 7, weight: .bold))
                                    .foregroundStyle(Color.surface0)
                            }
                            .offset(x: 3, y: -3)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if isModified {
                        // Unsaved edits to the active preset (matches the macOS dot).
                        Circle()
                            .fill(Color.accent)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(Color.surface0, lineWidth: 1.5))
                            .offset(x: -2, y: -2)
                    }
                }

                Text(preset.name)
                    .font(AppFont.body(11))
                    .foregroundStyle(isActive ? Color.accent : Color.text2)
                    .lineLimit(1)
                    .padding(.top, 4)
            }
            .frame(width: 72)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityDescription)
        .accessibilityHint("Touch and hold for more options")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
