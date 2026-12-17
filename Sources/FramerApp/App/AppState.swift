import SwiftUI
import FramerCore

struct PresetOperationAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// Transient result of the most recent import, shown as a banner over the canvas.
/// A fresh `id` per import lets the view restart its auto-dismiss timer.
struct ImportNotice: Identifiable, Equatable {
    let id = UUID()
    let summary: PhotoImportSummary
}

@MainActor
@Observable
final class AppState {
    var library: [PhotoItem] = []
    var importNotice: ImportNotice?
    var selectedItems: Set<PhotoItem.ID> = []
    var currentConfig: ProcessingConfig = .default
    var activePresetName: String?
    /// Snapshot of the config when a preset was applied — used to detect manual overrides.
    var appliedPresetConfig: ProcessingConfig?

    /// True when a preset is active but config has been manually modified.
    var isPresetModified: Bool {
        guard activePresetName != nil, let applied = appliedPresetConfig else { return false }
        return currentConfig != applied
    }

    /// Discards manual edits and restores the settings of the active preset as
    /// it was applied. No-op unless a preset is active.
    func revertToAppliedPreset() {
        guard activePresetName != nil, let applied = appliedPresetConfig else { return }
        currentConfig = applied
    }
    var presets: [Preset] = []
    let presetStore: PresetStore
    var presetOperationAlert: PresetOperationAlert?
    var exportQueue: [ExportJob] = []
    private var exportTasks: [UUID: Task<Void, Never>] = [:]

    /// True while any export is queued or running (closing the window must
    /// not quit the app out from under it).
    var hasActiveExports: Bool {
        exportQueue.contains { job in
            switch job.status {
            case .queued, .running: return true
            case .done, .cancelled, .failed: return false
            }
        }
    }
    private var reservedExportPaths: Set<String> = []
    /// Export requests whose folder was already opened in Finder.
    @ObservationIgnored private var revealedExportRequests: Set<UUID> = []

    /// Cached preset-preview thumbnails. A separate `@Observable` instance so
    /// writes during a background render batch invalidate only views that
    /// actually read the cache (the Presets grid), not every view tracking
    /// AppState properties generally.
    let presetThumbnailCache = PresetThumbnailCache()

    /// The window's undo manager, handed over by `ContentView`. Photo
    /// removal and rotation register their undo steps here.
    @ObservationIgnored weak var undoManager: UndoManager?

    /// Which preset was active when a config was in force, for configs a
    /// preset application moved away from or to. Undo/redo restore only the
    /// config; this puts the matching preset name back with it.
    @ObservationIgnored private var presetContexts: [(config: ProcessingConfig, context: PresetContext)] = []
    private static let presetContextLimit = 24

    /// Set by `applyPreset(_:)`, consumed by the undo hook to name the step.
    @ObservationIgnored private var pendingConfigUndoName: String?

    /// Where Preferences live. Injectable so tests don't read the user's settings.
    private let defaults: UserDefaults
    /// Reveals a finished export's folder (Preferences → "Show output folder
    /// in Finder after export"). Injectable for tests.
    @ObservationIgnored var revealFolder: @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) }

    init(
        presetStore: PresetStore = PresetStore(),
        initializeDefaults: Bool = true,
        defaults: UserDefaults = .standard
    ) {
        self.presetStore = presetStore
        self.defaults = defaults
        // Preferences → Output seeds a *new session* only. Presets, restored
        // state and the user's later edits all replace this explicitly.
        currentConfig.outputFormat = ExportPreferences.outputFormat(defaults: defaults)
        if initializeDefaults {
            presetStore.initializeDefaults()
        }
        _ = loadPresets()
    }

    @discardableResult
    func loadPresets(reportFailure: Bool = false) -> Bool {
        do {
            presets = try presetStore.list()
            return true
        } catch {
            if reportFailure {
                presetOperationAlert = PresetOperationAlert(
                    title: "Presets Unavailable",
                    message: "Framer couldn’t refresh your presets. Try again."
                )
            }
            return false
        }
    }

    func presetNameProblem(_ proposedName: String, excluding presetID: UUID? = nil) -> String? {
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return "Enter a preset name." }
        if let duplicate = presets.first(where: {
            $0.id != presetID && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }) {
            return "A preset named “\(duplicate.name)” already exists."
        }
        return nil
    }

    // MARK: - Config undo

    struct PresetContext {
        var name: String?
        var applied: ProcessingConfig?
    }

    /// Applies a preset as one undoable step ("Undo Apply Preset").
    ///
    /// "Strip metadata" is sticky: a preset can turn it on but never off, so
    /// picking a look can't silently re-enable EXIF in exports.
    func applyPreset(_ preset: Preset) {
        let applied = PresetApplication.config(applying: preset.config, over: currentConfig)
        if applied != currentConfig {
            rememberPresetContext(for: currentConfig)
            pendingConfigUndoName = "Apply Preset"
        }
        currentConfig = applied
        activePresetName = preset.name
        appliedPresetConfig = applied
        rememberPresetContext(for: applied)
    }

    /// The undo step name for the config change being reported (nil → generic).
    /// `applyPreset` only sets it when the config actually changes, so it is
    /// always consumed by the resulting `onChange`.
    func takePendingConfigUndoName() -> String? {
        defer { pendingConfigUndoName = nil }
        return pendingConfigUndoName
    }

    /// Undo / redo of a config step: restores the config and, when a preset
    /// application is involved, the preset name that belonged to it. Undoing
    /// "Apply Preset" must not leave the old settings labelled with the new
    /// preset's name.
    func restoreConfigFromUndo(_ config: ProcessingConfig) {
        currentConfig = config
        if let entry = presetContexts.last(where: { $0.config == config }) {
            activePresetName = entry.context.name
            appliedPresetConfig = entry.context.applied
        }
    }

    private func rememberPresetContext(for config: ProcessingConfig) {
        presetContexts.removeAll { $0.config == config }
        presetContexts.append((config, PresetContext(name: activePresetName, applied: appliedPresetConfig)))
        if presetContexts.count > Self.presetContextLimit {
            presetContexts.removeFirst(presetContexts.count - Self.presetContextLimit)
        }
    }

    @discardableResult
    func saveCurrentPreset(named proposedName: String) -> Bool {
        guard validatePresetName(proposedName) else { return false }
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let preset = Preset(name: name, config: currentConfig)
        do {
            try presetStore.save(preset)
            presets = try presetStore.list()
            activePresetName = preset.name
            appliedPresetConfig = preset.config
            return true
        } catch {
            presetOperationAlert = PresetOperationAlert(
                title: "Preset Not Saved",
                message: "Framer couldn’t save “\(name)”. Check that the presets folder is available, then try again."
            )
            return false
        }
    }

    @discardableResult
    func updatePreset(_ preset: Preset) -> Bool {
        let updated = Preset(id: preset.id, name: preset.name, config: currentConfig)
        do {
            try presetStore.save(updated)
            presets = try presetStore.list()
            activePresetName = updated.name
            appliedPresetConfig = updated.config
            return true
        } catch {
            presetOperationAlert = PresetOperationAlert(
                title: "Preset Not Updated",
                message: "Framer couldn’t update “\(preset.name)”. Your saved preset was left unchanged."
            )
            return false
        }
    }

    @discardableResult
    func renamePreset(_ preset: Preset, to proposedName: String) -> Bool {
        guard validatePresetName(proposedName, excluding: preset.id) else { return false }
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let updated = Preset(id: preset.id, name: name, config: preset.config)
        do {
            try presetStore.save(updated)
            presets = try presetStore.list()
            if activePresetName == preset.name {
                activePresetName = name
            }
            return true
        } catch {
            presetOperationAlert = PresetOperationAlert(
                title: "Preset Not Renamed",
                message: "Framer couldn’t rename “\(preset.name)”. Its original name is unchanged."
            )
            return false
        }
    }

    @discardableResult
    func deletePreset(_ preset: Preset) -> Bool {
        do {
            try presetStore.delete(id: preset.id)
            presets = try presetStore.list()
            if activePresetName == preset.name {
                activePresetName = nil
                appliedPresetConfig = nil
            }
            return true
        } catch {
            presetOperationAlert = PresetOperationAlert(
                title: "Preset Not Deleted",
                message: "Framer couldn’t delete “\(preset.name)”. It remains in your presets."
            )
            return false
        }
    }

    /// The user's answer to an import collision.
    struct ImportConflictDecision {
        var resolution: PresetImportResolution
        /// Use `resolution` for every further collision in this import without asking again.
        var applyToRemaining = false
    }

    /// Asks how to resolve an import collision. Injectable so tests never block
    /// on a modal alert; the default shows Keep Both / Replace / Skip.
    @ObservationIgnored var resolveImportConflict: @MainActor (PresetImportConflict) -> ImportConflictDecision = { conflict in
        AppState.promptForImportConflict(conflict)
    }

    /// Imports preset files without ever silently overwriting: a preset that
    /// collides with an existing one (same ID or name) is resolved by the user.
    func importPresets(from urls: [URL]) {
        var importedCount = 0
        var skippedCount = 0
        var failedPresetCount = 0
        var failedFileCount = 0
        var known = (try? presetStore.list()) ?? presets
        var rememberedResolution: PresetImportResolution?
        for url in urls {
            do {
                let data = try Data(contentsOf: url)
                let decodedPresets = try presetStore.decodeImportData(data)
                for preset in decodedPresets {
                    do {
                        var resolution = PresetImportResolution.keepBoth
                        if let conflict = presetStore.importConflict(for: preset, among: known) {
                            if conflict.isIdentical {
                                skippedCount += 1
                                continue
                            }
                            if let remembered = rememberedResolution {
                                resolution = remembered
                            } else {
                                let decision = resolveImportConflict(conflict)
                                resolution = decision.resolution
                                if decision.applyToRemaining { rememberedResolution = resolution }
                            }
                        }
                        if let saved = try presetStore.importPreset(preset, resolution: resolution, among: known) {
                            known.removeAll { $0.id == saved.id }
                            known.append(saved)
                            importedCount += 1
                        } else {
                            skippedCount += 1
                        }
                    } catch {
                        failedPresetCount += 1
                    }
                }
            } catch {
                failedFileCount += 1
            }
        }

        if importedCount > 0 {
            guard loadPresets(reportFailure: true) else { return }
        }
        let skippedNote = skippedCount > 0 ? " \(skippedCount) skipped." : ""
        if failedPresetCount > 0 || failedFileCount > 0 {
            let title = importedCount > 0 ? "Some Presets Weren’t Imported" : "Presets Not Imported"
            let message: String
            if importedCount > 0 {
                message = "Imported \(importedCount) \(importedCount == 1 ? "preset" : "presets"). \(Self.importFailureDescription(failedPresets: failedPresetCount, failedFiles: failedFileCount))\(skippedNote)"
            } else if failedPresetCount == 0, failedFileCount == 1 {
                message = "The selected file couldn’t be imported.\(skippedNote)"
            } else if failedPresetCount == 1, failedFileCount == 0 {
                message = "The preset couldn’t be imported.\(skippedNote)"
            } else {
                message = "No presets were imported. \(Self.importFailureDescription(failedPresets: failedPresetCount, failedFiles: failedFileCount))\(skippedNote)"
            }
            presetOperationAlert = PresetOperationAlert(title: title, message: message)
        } else if importedCount > 0 || skippedCount > 0 {
            presetOperationAlert = PresetOperationAlert(
                title: importedCount > 0 ? "Presets Imported" : "No Presets Imported",
                message: Self.importSummary(imported: importedCount, skipped: skippedCount)
            )
        }
    }

    /// "Imported 3 presets · 1 skipped"
    static func importSummary(imported: Int, skipped: Int) -> String {
        var text = "Imported \(imported) \(imported == 1 ? "preset" : "presets")"
        if skipped > 0 { text += " · \(skipped) skipped" }
        return text
    }

    private static func promptForImportConflict(_ conflict: PresetImportConflict) -> ImportConflictDecision {
        let alert = NSAlert()
        alert.alertStyle = .warning
        let name = conflict.incoming.name
        if !conflict.canReplace {
            alert.messageText = "“\(name)” can’t replace an existing file"
            alert.informativeText = "A file for this preset is already in your presets folder and can’t be read. Keep Both imports it as a separate preset and leaves the existing file untouched."
        } else if conflict.idConflict {
            alert.messageText = "“\(name)” is already in your presets"
            alert.informativeText = "You already have this preset. Keep Both imports it as a separate preset. Replace overwrites any changes you made."
        } else {
            alert.messageText = "A preset named “\(name)” already exists"
            alert.informativeText = "Keep Both imports it under a new name. Replace overwrites the existing preset."
        }
        alert.addButton(withTitle: "Keep Both")
        let replace = alert.addButton(withTitle: "Replace")
        replace.hasDestructiveAction = true
        replace.isEnabled = conflict.canReplace
        alert.addButton(withTitle: "Skip")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Apply to all remaining conflicts"

        let resolution: PresetImportResolution
        switch alert.runModal() {
        case .alertSecondButtonReturn: resolution = .replace
        case .alertThirdButtonReturn: resolution = .skip
        default: resolution = .keepBoth
        }
        return ImportConflictDecision(
            resolution: resolution,
            applyToRemaining: alert.suppressionButton?.state == .on
        )
    }

    private static func importFailureDescription(failedPresets: Int, failedFiles: Int) -> String {
        let presetPart = "\(failedPresets) \(failedPresets == 1 ? "preset" : "presets")"
        let filePart = "\(failedFiles) \(failedFiles == 1 ? "file" : "files")"
        if failedPresets > 0, failedFiles > 0 {
            return "\(presetPart) and \(filePart) couldn’t be imported."
        }
        return "\(failedPresets > 0 ? presetPart : filePart) couldn’t be imported."
    }

    func presetExportData(_ preset: Preset) -> Data? {
        do {
            return try presetStore.exportData(for: preset)
        } catch {
            reportPresetExportFailure(for: preset)
            return nil
        }
    }

    func reportPresetExportFailure(for preset: Preset) {
        presetOperationAlert = PresetOperationAlert(
            title: "Preset Not Exported",
            message: "Framer couldn’t export “\(preset.name)”. Choose another location and try again."
        )
    }

    private func validatePresetName(_ proposedName: String, excluding presetID: UUID? = nil) -> Bool {
        guard let problem = presetNameProblem(proposedName, excluding: presetID) else { return true }
        presetOperationAlert = PresetOperationAlert(title: "Choose Another Name", message: problem)
        return false
    }

    var selectedPhoto: PhotoItem? {
        library.first { selectedItems.contains($0.id) }
    }

    /// ⌘A / Edit ▸ Select All Photos.
    func selectAllPhotos() {
        selectedItems = Set(library.map(\.id))
    }

    @discardableResult
    func selectAdjacentPhoto(forward: Bool, from focusedPhotoID: PhotoItem.ID? = nil) -> PhotoItem.ID? {
        guard !library.isEmpty else { return nil }
        let currentID = focusedPhotoID ?? selectedPhoto?.id
        let currentIndex = currentID.flatMap { id in library.firstIndex(where: { $0.id == id }) }
        let nextIndex: Int
        if let index = currentIndex {
            nextIndex = forward ? min(index + 1, library.count - 1) : max(index - 1, 0)
        } else {
            nextIndex = 0
        }
        let nextID = library[nextIndex].id
        selectedItems = [nextID]
        return nextID
    }

    // MARK: - Export

    /// Every export entry point takes a `request` ID. Jobs that share one are
    /// reported together (aggregate progress and result, one Finder reveal, one
    /// "Retry Failed"). Callers that issue several calls for one user action
    /// (e.g. current settings + presets) pass the same ID to each.
    @discardableResult
    func exportItems(_ items: [PhotoItem], to directory: URL, request: UUID = UUID()) -> UUID {
        exportItems(items, to: directory, config: currentConfig, suffix: Self.exportSuffix(presetName: activePresetName), request: request)
        return request
    }

    @discardableResult
    func exportItems(
        _ items: [PhotoItem],
        to directory: URL,
        withPresets presetConfigs: [(name: String, config: ProcessingConfig)],
        request: UUID = UUID()
    ) -> UUID {
        for (name, config) in presetConfigs {
            let suffix = Self.exportSuffix(presetName: name)
            exportItems(items, to: directory, config: config, suffix: suffix, request: request)
        }
        return request
    }

    /// Retries every failed job of one export request (see `retryJob`).
    func retryFailedExports(inRequest request: UUID) {
        for job in exportQueue where job.requestID == request {
            if case .failed = job.status { retryJob(job) }
        }
    }

    /// Opens the request's folder once, when the whole request has finished
    /// without failures or cancellation and the preference is on. A request
    /// that later succeeds through "Retry Failed" reveals then, still once.
    private func revealFinishedRequest(_ request: UUID, directory: URL) {
        guard !revealedExportRequests.contains(request),
              ExportRequestSummary(requestID: request, jobs: exportQueue).outcome == .succeeded,
              ExportPreferences.opensFinderAfterExport(defaults: defaults) else { return }
        revealedExportRequests.insert(request)
        revealFolder(directory)
    }

    private func exportItems(_ items: [PhotoItem], to directory: URL, config: ProcessingConfig, suffix: String, request: UUID) {
        var job = ExportJob(items: items, config: config, outputDirectory: directory, label: suffix)
        job.groupID = request
        do {
            job.destinations = try Self.plannedOutputURLs(
                for: items, config: config, directory: directory, suffix: suffix,
                reservedPaths: reservedExportPaths
            )
        } catch {
            job.status = .failed("Could not inspect the export folder: \(error.localizedDescription)")
            exportQueue.append(job)
            return
        }
        exportQueue.append(job)
        startRun(jobID: job.id, indices: Array(items.indices))
    }

    /// Renders `indices` of the job's items onto the job's planned destinations.
    /// A fresh export runs every index; a retry runs only the failed ones, so
    /// files that already succeeded are never rewritten or duplicated.
    private func startRun(jobID jobId: UUID, indices: [Int]) {
        guard let queueIndex = exportQueue.firstIndex(where: { $0.id == jobId }) else { return }
        let job = exportQueue[queueIndex]
        let items = job.items
        let destinations = job.destinations
        let config = job.config
        let directory = job.outputDirectory
        let total = items.count
        let alreadyDone = total - indices.count

        let paths = Set(indices.map { Self.exportPathKey(destinations[$0]) })
        reservedExportPaths.formUnion(paths)
        exportQueue[queueIndex].status = .running
        exportQueue[queueIndex].failures = []
        exportQueue[queueIndex].completedCount = alreadyDone
        // A retry run only re-runs failed items; everything else succeeded before.
        exportQueue[queueIndex].succeededCount = alreadyDone
        exportQueue[queueIndex].progress = total == 0 ? 0 : Double(alreadyDone) / Double(total)

        // `.utility` priority avoids the same CoreGraphics priority inversion
        // the preview render hits: `processor.process` runs on the FrameProcessor
        // actor, which escalates to the awaiter's QoS; at User-initiated the
        // synchronous CG draws inside BorderRenderer block on CG's Default-QoS
        // internal threads. Export is batch work with its own progress UI, so
        // utility is the right band — TaskGroup children inherit this priority.
        let task = Task(priority: .utility) {
            defer {
                exportTasks.removeValue(forKey: jobId)
                reservedExportPaths.subtract(paths)
            }
            let maxConcurrency = Self.recommendedExportConcurrency(itemCount: indices.count)
            var succeeded = alreadyDone
            var failures: [ExportItemFailure] = []

            await withTaskGroup(of: ExportItemOutcome.self) { group in
                var next = 0

                func enqueueNext() {
                    guard next < indices.count else { return }
                    let itemIndex = indices[next]
                    next += 1
                    let item = items[itemIndex]
                    let outURL = destinations[itemIndex]
                    group.addTask {
                        if Task.isCancelled { return .cancelled }
                        let processor = FrameProcessor()
                        do {
                            try await processor.process(input: item.url, output: outURL, config: config, rotation: item.rotation)
                            return .succeeded
                        } catch is CancellationError {
                            return .cancelled
                        } catch {
                            return .failed(ExportItemFailure(
                                index: itemIndex,
                                fileName: item.url.lastPathComponent,
                                message: error.localizedDescription,
                                leftPartialFile: FileManager.default.fileExists(atPath: outURL.path)
                            ))
                        }
                    }
                }

                // Seed initial batch up to max concurrency
                for _ in 0..<min(maxConcurrency, indices.count) { enqueueNext() }

                // Drain results and feed remaining items one-for-one. Every
                // outcome is recorded, also after a cancel: items already in
                // flight still finish (or fail), and what happened to them must
                // not be lost. A cancelled outcome means "not attempted".
                for await outcome in group {
                    switch outcome {
                    case .succeeded: succeeded += 1
                    case .failed(let failure): failures.append(failure)
                    case .cancelled: break
                    }
                    let attempted = succeeded + failures.count

                    if let qIdx = exportQueue.firstIndex(where: { $0.id == jobId }) {
                        exportQueue[qIdx].succeededCount = succeeded
                        exportQueue[qIdx].failures = failures.sorted { $0.index < $1.index }
                        exportQueue[qIdx].completedCount = attempted
                        exportQueue[qIdx].progress = Double(attempted) / Double(total)
                    }

                    if Task.isCancelled {
                        group.cancelAll()   // no further items are started
                    } else {
                        enqueueNext()
                    }
                }
            }

            if let qIdx = exportQueue.firstIndex(where: { $0.id == jobId }) {
                let sortedFailures = failures.sorted { $0.index < $1.index }
                exportQueue[qIdx].succeededCount = succeeded
                exportQueue[qIdx].failures = sortedFailures
                exportQueue[qIdx].completedCount = succeeded + failures.count
                if Task.isCancelled || succeeded + failures.count < total {
                    // Cancelled — never reported as done, and never reveals the folder.
                    exportQueue[qIdx].status = .cancelled
                } else if failures.isEmpty {
                    exportQueue[qIdx].status = .done
                    revealFinishedRequest(exportQueue[qIdx].requestID, directory: directory)
                } else {
                    exportQueue[qIdx].status = .failed("\(failures.count) of \(total) failed")
                }
            }
        }
        exportTasks[jobId] = task
    }

    /// Where a failed item should be rewritten on retry. The planned path is
    /// reused only when nothing else could own it: it is free, or the only
    /// thing there is the partial file the failed attempt itself left behind.
    /// If the user (or another job) has since taken the name, the item gets a
    /// fresh collision-free name instead of overwriting someone else's file.
    nonisolated static func retryDestination(
        planned: URL, leftPartialFile: Bool, item: PhotoItem, config: ProcessingConfig,
        directory: URL, suffix: String, reservedPaths: Set<String>
    ) throws -> URL {
        let reserved = reservedPaths.contains(exportPathKey(planned))
        let exists = FileManager.default.fileExists(atPath: planned.path)
        if !reserved, !exists || leftPartialFile { return planned }
        return try plannedOutputURLs(
            for: [item], config: config, directory: directory, suffix: suffix,
            reservedPaths: reservedPaths
        )[0]
    }

    nonisolated static func outputURL(for item: PhotoItem, config: ProcessingConfig, directory: URL, suffix: String) -> URL {
        let ext = config.outputFormat == .png ? "png" : "jpg"
        let stem = item.url.deletingPathExtension().lastPathComponent
        return directory.appendingPathComponent("\(stem)_\(suffix).\(ext)")
    }

    /// Reserve every destination before parallel rendering starts, including
    /// names occupied by earlier jobs that have not written their files yet.
    nonisolated static func plannedOutputURLs(
        for items: [PhotoItem], config: ProcessingConfig, directory: URL,
        suffix: String, reservedPaths: Set<String> = []
    ) throws -> [URL] {
        let existing = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        var occupied = reservedPaths
        occupied.formUnion(existing.map { exportPathKey(directory.appendingPathComponent($0)) })

        return items.map { item in
            let preferred = outputURL(for: item, config: config, directory: directory, suffix: suffix)
            let ext = preferred.pathExtension
            let stem = preferred.deletingPathExtension().lastPathComponent
            var candidate = preferred
            var number = 2
            while occupied.contains(exportPathKey(candidate)) {
                candidate = directory.appendingPathComponent("\(stem)_\(number).\(ext)")
                number += 1
            }
            occupied.insert(exportPathKey(candidate))
            return candidate
        }
    }

    nonisolated private static func exportPathKey(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
            .precomposedStringWithCanonicalMapping.lowercased()
    }

    // MARK: - Photo Import

    /// Adds the given files and folders (recursively, bounded depth) to the
    /// library and publishes a summary via `importNotice` so the UI can say what
    /// was added and what was skipped (RAW, unsupported, duplicates, unreadable).
    @discardableResult
    func addPhotos(from urls: [URL], unreadableCount: Int = 0) -> PhotoImportSummary {
        var plan = PhotoImport.plan(urls: urls, existing: Set(library.map(\.url)))
        // Items the drop target couldn't even resolve to a URL.
        plan.summary.unreadable += unreadableCount
        let newItems = plan.files.map { PhotoItem(url: $0) }
        let wasEmpty = library.isEmpty
        library.append(contentsOf: newItems)
        // Auto-select first photo when adding to empty library
        if wasEmpty, let first = newItems.first {
            selectedItems = [first.id]
        }
        importNotice = ImportNotice(summary: plan.summary)
        return plan.summary
    }

    func rotateItem(_ id: PhotoItem.ID, clockwise: Bool) {
        guard let idx = library.firstIndex(where: { $0.id == id }) else { return }
        let delta = clockwise ? 90 : -90
        setRotation(
            (library[idx].rotation + delta + 360) % 360,
            for: id,
            actionName: clockwise ? "Rotate Right" : "Rotate Left"
        )
    }

    /// Sets a photo's rotation and registers the inverse. Running as part of
    /// an undo, the same call registers the redo.
    private func setRotation(_ rotation: Int, for id: PhotoItem.ID, actionName: String) {
        guard let idx = library.firstIndex(where: { $0.id == id }) else { return }
        let previous = library[idx].rotation
        library[idx].rotation = rotation
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                target.setRotation(previous, for: id, actionName: actionName)
            }
        }
        undoManager?.setActionName(actionName)
    }

    // MARK: - Library undo

    private struct LibrarySnapshot {
        var library: [PhotoItem]
        var selectedItems: Set<PhotoItem.ID>
    }

    private var librarySnapshot: LibrarySnapshot {
        LibrarySnapshot(library: library, selectedItems: selectedItems)
    }

    /// Registers an undo step that puts `snapshot` back (and, when run,
    /// registers the redo that restores the state it replaced).
    private func registerLibraryUndo(restoring snapshot: LibrarySnapshot, actionName: String) {
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                let current = target.librarySnapshot
                target.library = snapshot.library
                target.selectedItems = snapshot.selectedItems
                target.registerLibraryUndo(restoring: current, actionName: actionName)
            }
        }
        undoManager?.setActionName(actionName)
    }

    // MARK: - Photo Removal

    /// Removes the given photos from the in-app library. Original files on
    /// disk are left untouched — this only clears them from the session.
    ///
    /// If the removal empties the current selection, a neighbouring photo is
    /// selected (the one that slid into the first removed slot, clamped to the
    /// new bounds) so the editor keeps showing a photo instead of dropping to
    /// the empty state.
    func removeItems(_ ids: Set<PhotoItem.ID>) {
        guard !ids.isEmpty else { return }
        let before = librarySnapshot
        defer {
            // Ids that match no photo remove nothing and must not leave an undo step.
            if library.count != before.library.count {
                registerLibraryUndo(restoring: before, actionName: "Remove from Framer")
            }
        }
        let firstRemovedIndex = library.firstIndex { ids.contains($0.id) }
        let removedFromSelection = !selectedItems.isDisjoint(with: ids)
        library.removeAll { ids.contains($0.id) }
        selectedItems.subtract(ids)
        if removedFromSelection, selectedItems.isEmpty, let anchor = firstRemovedIndex, !library.isEmpty {
            let neighbour = min(anchor, library.count - 1)
            selectedItems = [library[neighbour].id]
        }
    }

    /// Removes every currently selected photo. See `removeItems(_:)`.
    func removeSelected() {
        removeItems(selectedItems)
    }

    /// Removes all photos from the library and clears the selection. Original
    /// files on disk are left untouched.
    func removeAllPhotos() {
        guard !library.isEmpty else { return }
        registerLibraryUndo(restoring: librarySnapshot, actionName: "Remove All from Framer")
        library.removeAll()
        selectedItems.removeAll()
    }

    /// Retries only the items that failed, onto their originally planned
    /// paths, inside the same queue entry. Items that already succeeded are
    /// not touched, so a retry never leaves `_2` duplicates behind.
    func retryJob(_ job: ExportJob) {
        guard let queueIndex = exportQueue.firstIndex(where: { $0.id == job.id }),
              case .failed = exportQueue[queueIndex].status else { return }
        let current = exportQueue[queueIndex]
        let suffix = current.label ?? Self.exportSuffix(presetName: activePresetName)

        // The job never got a plan (the export folder couldn't be inspected):
        // nothing was rendered, so plan everything again.
        guard !current.destinations.isEmpty else {
            do {
                exportQueue[queueIndex].destinations = try Self.plannedOutputURLs(
                    for: current.items, config: current.config, directory: current.outputDirectory,
                    suffix: suffix, reservedPaths: reservedExportPaths
                )
            } catch {
                exportQueue[queueIndex].status = .failed("Could not inspect the export folder: \(error.localizedDescription)")
                return
            }
            startRun(jobID: current.id, indices: Array(current.items.indices))
            return
        }

        let failures = current.failures.sorted { $0.index < $1.index }
        guard !failures.isEmpty else { return }
        // Items retried together must not be re-planned onto each other's paths.
        var reserved = reservedExportPaths
        reserved.formUnion(failures.map { Self.exportPathKey(current.destinations[$0.index]) })
        for failure in failures {
            let planned = current.destinations[failure.index]
            do {
                // A path is only "reserved against" this item when another job
                // or another retried item holds it, not the item's own plan.
                var others = reserved
                if !reservedExportPaths.contains(Self.exportPathKey(planned)) {
                    others.remove(Self.exportPathKey(planned))
                }
                let destination = try Self.retryDestination(
                    planned: planned,
                    leftPartialFile: failure.leftPartialFile,
                    item: current.items[failure.index],
                    config: current.config,
                    directory: current.outputDirectory,
                    suffix: suffix,
                    reservedPaths: others
                )
                reserved.insert(Self.exportPathKey(destination))
                exportQueue[queueIndex].destinations[failure.index] = destination
            } catch {
                exportQueue[queueIndex].status = .failed("Could not inspect the export folder: \(error.localizedDescription)")
                return
            }
        }
        startRun(jobID: current.id, indices: failures.map(\.index))
    }

    /// Marks the job cancelled at once; the still-running task keeps recording
    /// what finished or failed in flight (`succeededCount` / `failures`) and
    /// then confirms `.cancelled`. A cancelled job is not retryable: `retryJob`
    /// only re-runs `.failed` jobs, so unattempted files are never marked done.
    func cancelJob(_ job: ExportJob) {
        guard case .running = job.status else { return }
        exportTasks[job.id]?.cancel()
        exportTasks.removeValue(forKey: job.id)
        if let idx = exportQueue.firstIndex(where: { $0.id == job.id }) {
            exportQueue[idx].status = .cancelled
        }
    }

    /// Sanitized filename suffix from preset name, falling back to "framed".
    static func exportSuffix(presetName: String?) -> String {
        guard let name = presetName, !name.isEmpty else { return "framed" }
        // Replace non-alphanumeric characters with underscores, collapse runs
        let sanitized = name
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return sanitized.isEmpty ? "framed" : sanitized
    }

    nonisolated static func recommendedExportConcurrency(
        itemCount: Int,
        cpuCount: Int = ProcessInfo.processInfo.activeProcessorCount
    ) -> Int {
        guard itemCount > 0 else { return 1 }
        let available = max(1, cpuCount)
        let uiFriendlyCap = min(6, max(1, available - 1))
        return min(itemCount, uiFriendlyCap)
    }
}

struct PhotoItem: Identifiable, Hashable, Sendable {
    let id = UUID()
    let url: URL
    /// Manual rotation in degrees (0, 90, 180, 270).
    var rotation: Int = 0

    static func == (lhs: PhotoItem, rhs: PhotoItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// One item that failed to export, with the reason shown in the queue popover.
struct ExportItemFailure: Identifiable, Equatable, Sendable {
    /// Index into the job's `items` / `destinations`.
    let index: Int
    let fileName: String
    let message: String
    /// A file exists at the planned path after the failure — i.e. this
    /// attempt's own partial output, which a retry may safely overwrite.
    let leftPartialFile: Bool
    var id: Int { index }
}

enum ExportItemOutcome: Sendable {
    case succeeded
    case failed(ExportItemFailure)
    case cancelled
}

struct ExportJob: Identifiable {
    let id = UUID()
    let items: [PhotoItem]
    let config: ProcessingConfig
    let outputDirectory: URL
    var label: String?
    var progress: Double = 0
    /// Files attempted so far (written or failed). Progress only: use
    /// `succeededCount` / `failures` for what actually happened.
    var completedCount: Int = 0
    /// Files written successfully, including those a retry run inherits from
    /// the earlier run. Authoritative for a `.cancelled` job; `.done` and
    /// `.failed` jobs are derived from their item count and `failures`.
    var succeededCount: Int = 0
    var status: JobStatus = .queued
    /// Planned output path for each item, reserved when the job starts.
    var destinations: [URL] = []
    /// Per-item errors from the latest run. Kept when the run is cancelled, so
    /// a failed file is never mistaken for an exported or a not-attempted one.
    var failures: [ExportItemFailure] = []
    /// The export request (one user action) this job belongs to; several jobs
    /// share it when a request writes one version per preset. Nil for jobs
    /// created outside `AppState.exportItems`.
    var groupID: UUID?

    /// Grouping key: the request, or the job itself when it has none.
    var requestID: UUID { groupID ?? id }

    enum JobStatus: Equatable {
        case queued, running, done, cancelled, failed(String)
    }
}
