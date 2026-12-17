import SwiftUI
import FramerCore

private enum ExportBarLayout {
    static let buttonSpacing = 4.0
    static let buttonVerticalPadding = 7.0
    static let queuePopoverWidth = 260.0
    static let visibleFailureCount = 5
    static let queueIndicatorVerticalPadding = 3.0
    /// The preset list in the multi-preset sheet scrolls past this height.
    static let sheetPresetListMaxHeight = 220.0
    /// The job list in the queue popover scrolls past this height.
    static let queueListMaxHeight = 320.0
    /// Failure rows of one job scroll past this height once expanded.
    static let failureListMaxHeight = 140.0
    static let scrollbarClearance = 6.0
    /// How long the "Exported N photos" confirmation stays in the footer.
    static let completionMessageSeconds = 10.0
}

/// One-line description of what an export will write, so format, quality,
/// metadata handling and file naming are visible before the folder picker.
enum ExportSummary {
    static func formatText(_ format: OutputFormat) -> String {
        switch format {
        case .png: return "PNG"
        case .jpeg(let quality): return "JPEG \(quality)%"
        }
    }

    /// Like `formatText(_:)`, but with Optimize JPEG on the quality is the
    /// upper limit and the policy is named —
    /// "JPEG 90% · Optimized (Balanced)" / "JPEG 90% · Target ~1000 KB".
    static func formatText(config: ProcessingConfig) -> String {
        guard let adaptive = config.adaptiveJPEG,
              case .jpeg(let quality) = config.outputFormat else {
            return formatText(config.outputFormat)
        }
        return AdaptiveJPEGCopy.exportSummary(quality: quality, policy: adaptive.summary)
    }

    /// The name the first file will get (a `_2` is added only if it is taken).
    static func sampleFileName(config: ProcessingConfig, suffix: String, sourceName: String?) -> String {
        let stem = sourceName.map { ($0 as NSString).deletingPathExtension } ?? "photo"
        let ext = config.outputFormat == .png ? "png" : "jpg"
        return "\(stem)_\(suffix).\(ext)"
    }

    /// Draft copy (to be proofread): per-version metadata status shown in the
    /// multi-preset export sheet. Keep these strings here, in one place.
    static let metadataKeptText = "Metadata kept"
    static let metadataRemovedText = "Metadata removed"

    static func metadataStatusText(config: ProcessingConfig) -> String {
        PresetApplication.keepsMetadata(config) ? metadataKeptText : metadataRemovedText
    }

    static func settingsText(config: ProcessingConfig) -> String {
        "\(formatText(config: config)) · \(config.noMetadata ? "EXIF removed" : "EXIF kept")"
    }

    static func text(config: ProcessingConfig, suffix: String, sourceName: String?) -> String {
        "\(settingsText(config: config)) · \(sampleFileName(config: config, suffix: suffix, sourceName: sourceName))"
    }

    static let namingHelp = "Files are named <photo>_<preset or framed>.<ext>. If a name is already taken a number (_2) is added; existing files are never overwritten."
}

extension ExportJob.JobStatus {
    var isFinished: Bool {
        switch self {
        case .done, .cancelled, .failed: return true
        case .queued, .running: return false
        }
    }
}

extension AppState {
    /// Removes finished jobs. A job whose request still has queued or running
    /// siblings stays, so an in-flight request's result is never half-erased.
    func clearFinishedExports() {
        let activeRequests = Set(exportQueue.filter { !$0.status.isFinished }.map(\.requestID))
        exportQueue.removeAll { $0.status.isFinished && !activeRequests.contains($0.requestID) }
    }
}

// MARK: - Request-level result

/// What one export request (one user action, possibly several preset versions
/// and therefore several jobs) amounts to. Pure: computed from the queue.
struct ExportRequestSummary: Hashable {
    enum Outcome: Hashable {
        /// At least one job is queued or running.
        case inProgress
        /// Every job finished and every file was written.
        case succeeded
        /// Finished, with at least one file that failed (a cancelled job's
        /// failures count too).
        case hasFailures
        /// Finished without failures, but at least one job was cancelled —
        /// even if every file of it had already been attempted.
        case cancelled
    }

    let requestID: UUID
    let outcome: Outcome
    /// Files the request set out to write (photos × versions).
    let totalFiles: Int
    let exportedFiles: Int
    let failedFiles: Int
    /// Files attempted so far — written, failed, or finished by a running job.
    let processedFiles: Int
    let jobCount: Int
    /// Jobs currently in the `.failed` state, i.e. what "Retry Failed" re-runs.
    let failedJobCount: Int
    /// Jobs of the request that were cancelled.
    let cancelledJobCount: Int
    let outputDirectory: URL?

    init(requestID: UUID, jobs: [ExportJob]) {
        var total = 0, exported = 0, failed = 0, cancelledJobs = 0, runningProcessed = 0
        var jobCount = 0, failedJobs = 0
        var active = false
        var directory: URL?
        for job in jobs where job.requestID == requestID {
            jobCount += 1
            directory = directory ?? job.outputDirectory
            let count = job.items.count
            total += count
            switch job.status {
            case .queued:
                active = true
            case .running:
                active = true
                runningProcessed += min(job.completedCount, count)
            case .done:
                exported += count
            case .failed:
                failedJobs += 1
                // A job that failed before any file was planned has no per-file
                // failures: every file in it is unwritten.
                let jobFailed = job.failures.isEmpty ? count : min(job.failures.count, count)
                failed += jobFailed
                exported += count - jobFailed
            case .cancelled:
                // Written, failed and never-attempted files are tracked apart:
                // a failed file is not "exported", and a cancelled job stays
                // cancelled even when every file had already been attempted.
                cancelledJobs += 1
                let written = min(job.succeededCount, count)
                let jobFailed = min(job.failures.count, count - written)
                exported += written
                failed += jobFailed
            }
        }
        self.requestID = requestID
        self.totalFiles = total
        self.exportedFiles = exported
        self.failedFiles = failed
        self.processedFiles = exported + failed + runningProcessed
        self.jobCount = jobCount
        self.failedJobCount = failedJobs
        self.cancelledJobCount = cancelledJobs
        self.outputDirectory = directory
        if active {
            outcome = .inProgress
        } else if failed > 0 {
            outcome = .hasFailures
        } else if cancelledJobs > 0 {
            outcome = .cancelled
        } else {
            outcome = .succeeded
        }
    }

    /// One summary per request, in queue order.
    static func requests(in jobs: [ExportJob]) -> [ExportRequestSummary] {
        var seen: Set<UUID> = []
        var ordered: [UUID] = []
        for job in jobs where seen.insert(job.requestID).inserted { ordered.append(job.requestID) }
        return ordered.map { ExportRequestSummary(requestID: $0, jobs: jobs) }
    }

    /// Combined progress of every request still in progress, or nil when
    /// nothing is exporting.
    static func activeProgress(in jobs: [ExportJob]) -> (processed: Int, total: Int)? {
        let active = requests(in: jobs).filter { $0.outcome == .inProgress }
        guard !active.isEmpty else { return nil }
        return (active.reduce(0) { $0 + $1.processedFiles }, active.reduce(0) { $0 + $1.totalFiles })
    }

    /// The most recently queued request, once nothing is exporting any more.
    static func latestFinished(in jobs: [ExportJob]) -> ExportRequestSummary? {
        guard let last = jobs.last, activeProgress(in: jobs) == nil else { return nil }
        return ExportRequestSummary(requestID: last.requestID, jobs: jobs)
    }

    var canRetry: Bool { outcome == .hasFailures && failedJobCount > 0 }

    // MARK: Draft copy (to be proofread) — keep export-result strings here.

    static func filesText(_ count: Int) -> String { "\(count) \(count == 1 ? "file" : "files")" }

    static func progressText(processed: Int, total: Int) -> String {
        "Exporting \(processed) of \(filesText(total))…"
    }

    var progressText: String { Self.progressText(processed: processedFiles, total: totalFiles) }

    /// "Exported 30 files" · "28 of 30 files exported · 2 failed"
    var resultText: String {
        switch outcome {
        case .inProgress: return progressText
        case .succeeded: return "Exported \(Self.filesText(totalFiles))"
        case .hasFailures:
            let base = "Exported \(exportedFiles) of \(Self.filesText(totalFiles)) · \(failedFiles) failed"
            return cancelledJobCount > 0 ? base + " · cancelled" : base
        case .cancelled: return "Exported \(exportedFiles) of \(Self.filesText(totalFiles)) · cancelled"
        }
    }
}

// MARK: - Primary action

/// Which footer button carries the accent treatment. Exactly one action is
/// primary whenever any photo can be exported.
enum ExportActionLayout: Equatable {
    enum Primary: Equatable { case exportSelected, exportAll }

    /// One photo in the library: a single "Export" button.
    case single
    /// Export Selected + Export All; `primary` is nil only for an empty library.
    case pair(primary: Primary?)

    static func resolve(libraryCount: Int, selectedCount: Int) -> ExportActionLayout {
        if libraryCount == 1 { return .single }
        if libraryCount == 0 { return .pair(primary: nil) }
        // A strict subset is selected: exporting it is the likely intent, and
        // "all" must not look like the default.
        if selectedCount > 0, selectedCount < libraryCount { return .pair(primary: .exportSelected) }
        return .pair(primary: .exportAll)
    }
}

// MARK: - Missing-asset warning before export

/// Draft copy (to be proofread) for layers whose LUT / overlay file is gone.
enum LayerAssetWarningCopy {
    static func missingText(for asset: MissingLayerAsset) -> String {
        switch asset.kind {
        case .lut: return "Missing LUT: \(asset.displayName)"
        case .overlay: return "Missing overlay: \(asset.displayName)"
        }
    }
    static let layerHint = "This layer is skipped until you choose a replacement or turn it off."
    static let replaceMenuTitle = "Choose Replacement"
}

enum ExportAssetWarning {
    static let title = "Export with missing files?"
    static let footnote = "These layers will be skipped, so exported photos won’t match the preview."
    static let exportAnywayTitle = "Export Anyway"
    static let cancelTitle = "Cancel"

    /// One entry per distinct missing file, however many layers or versions use it.
    static func unique(_ assets: [MissingLayerAsset]) -> [MissingLayerAsset] {
        var seen: Set<String> = []
        return assets.filter { seen.insert("\($0.kind.rawValue)|\($0.reference)").inserted }
    }

    static func detailText(for assets: [MissingLayerAsset]) -> String {
        let lines = unique(assets).map(LayerAssetWarningCopy.missingText(for:))
        return (lines + ["", footnote]).joined(separator: "\n")
    }

    /// Missing assets across every config an export will use. Parses LUTs and
    /// decodes overlays on first use, so it runs off the main thread (both are
    /// cached and then shared with the render).
    static func missingAssets(in configs: [ProcessingConfig]) async -> [MissingLayerAsset] {
        let layerSets = configs.map { $0.layers ?? [] }
        let found = await Task.detached(priority: .userInitiated) {
            layerSets.map { LayerAssetCheck.missingAssets(in: $0) }
        }.value
        return unique(found.flatMap { $0 })
    }

    /// True when the user chose to export anyway.
    @MainActor
    static func confirmExport(despite assets: [MissingLayerAsset]) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detailText(for: assets)
        alert.alertStyle = .warning
        alert.addButton(withTitle: cancelTitle)
        alert.addButton(withTitle: exportAnywayTitle)
        return alert.runModal() == .alertSecondButtonReturn
    }
}

struct ExportBar: View {
    @Environment(AppState.self) var appState
    @Environment(\.sidebarMetrics) private var metrics
    @AppStorage("lastExportDirectory") private var lastExportDirectory: String = ""
    @State private var showingExportSheet = false
    @State private var showingQueuePopover = false
    @State private var pendingExportItems: [PhotoItem] = []
    @State private var selectedPresetIDs: Set<UUID> = []
    @State private var includeCurrentSettings = true
    /// Results (success or failure) the user already dismissed. Keyed by the
    /// whole summary, so a retry that changes the result shows up again.
    @State private var dismissedResults: Set<ExportRequestSummary> = []

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.borderDefault).frame(height: 1)
            VStack(spacing: metrics.expandedBodyInset) {
                actionRow

                if let failed = visibleFailedResult {
                    failureBanner(failed)
                }

                infoRow
            }
            .padding(.horizontal, metrics.outerInset)
            .padding(.vertical, metrics.expandedBodyInset)
            .background(Color.surface1)
        }
        .onReceive(NotificationCenter.default.publisher(for: .framerExportSelected)) { _ in
            directExport(selectedPhotos)
        }
        .onReceive(NotificationCenter.default.publisher(for: .framerExportAll)) { _ in
            directExport(appState.library)
        }
        .sheet(isPresented: $showingExportSheet) {
            exportSheet
        }
    }

    // MARK: - Summary / completion row

    private var selectedPhotos: [PhotoItem] {
        appState.library.filter { appState.selectedItems.contains($0.id) }
    }

    private var actionLayout: ExportActionLayout {
        ExportActionLayout.resolve(libraryCount: appState.library.count, selectedCount: selectedPhotos.count)
    }

    @ViewBuilder
    private var actionRow: some View {
        let selectedCount = selectedPhotos.count
        switch actionLayout {
        case .single:
            actionButton(
                title: "Export",
                actionDescription: "Export photo",
                systemImage: "square.and.arrow.up",
                count: nil,
                isPrimary: true,
                action: { directExport(appState.library) }
            )
        case .pair(let primary):
            HStack(spacing: metrics.expandedBodyInset) {
                actionButton(
                    title: "Export Selected",
                    actionDescription: "Export selected photos",
                    systemImage: "square.and.arrow.up",
                    count: selectedCount == 0 ? nil : selectedCount,
                    isPrimary: primary == .exportSelected,
                    action: { directExport(selectedPhotos) }
                )
                .disabled(selectedCount == 0)

                actionButton(
                    title: "Export All",
                    actionDescription: "Export all photos",
                    systemImage: "square.and.arrow.up.on.square",
                    count: appState.library.isEmpty ? nil : appState.library.count,
                    isPrimary: primary == .exportAll,
                    action: { directExport(appState.library) }
                )
                .disabled(appState.library.isEmpty)
            }
        }
    }

    /// Progress of every export that is still queued or running, combined.
    private var activeProgress: (processed: Int, total: Int)? {
        ExportRequestSummary.activeProgress(in: appState.exportQueue)
    }

    /// The latest request's result, once nothing is exporting, unless the user
    /// dismissed it (or its success banner timed out).
    private var visibleResult: ExportRequestSummary? {
        guard let result = ExportRequestSummary.latestFinished(in: appState.exportQueue),
              result.outcome == .succeeded || result.outcome == .hasFailures,
              !dismissedResults.contains(result) else { return nil }
        return result
    }

    private var visibleSuccessResult: ExportRequestSummary? {
        visibleResult.flatMap { $0.outcome == .succeeded ? $0 : nil }
    }

    private var visibleFailedResult: ExportRequestSummary? {
        visibleResult.flatMap { $0.outcome == .hasFailures ? $0 : nil }
    }

    private func revealFolder(of result: ExportRequestSummary) {
        if let directory = result.outputDirectory { NSWorkspace.shared.open(directory) }
    }

    private var summaryText: String {
        let sample = appState.selectedPhoto ?? appState.library.first
        return ExportSummary.text(
            config: appState.currentConfig,
            suffix: AppState.exportSuffix(presetName: appState.activePresetName),
            sourceName: sample?.url.lastPathComponent
        )
    }

    private var summarySample: (config: ProcessingConfig, suffix: String, sourceName: String?) {
        let sample = appState.selectedPhoto ?? appState.library.first
        return (
            appState.currentConfig,
            AppState.exportSuffix(presetName: appState.activePresetName),
            sample?.url.lastPathComponent
        )
    }

    /// Settings on one line, the first file name below it, so a long name
    /// truncates on its own line instead of hiding the format and metadata.
    private var summaryView: some View {
        let sample = summarySample
        return VStack(alignment: .leading, spacing: 1) {
            Text(ExportSummary.settingsText(config: sample.config))
            Text(ExportSummary.sampleFileName(config: sample.config, suffix: sample.suffix, sourceName: sample.sourceName))
                .truncationMode(.middle)
        }
        .font(AppFont.mono(9))
        .foregroundStyle(Color.text2)
        .lineLimit(1)
        .help(ExportSummary.namingHelp)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Export settings")
        .accessibilityValue(summaryText)
    }

    private var infoRow: some View {
        HStack(spacing: metrics.expandedBodyInset) {
            if let progress = activeProgress {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ExportRequestSummary.progressText(processed: progress.processed, total: progress.total))
                        .font(AppFont.body(11))
                        .foregroundStyle(Color.text1)
                        .lineLimit(1)
                    ProgressView(value: Double(progress.processed), total: Double(max(progress.total, 1)))
                        .progressViewStyle(.linear)
                        .tint(Color.accent)
                        .frame(height: 3)
                }
                .accessibilityElement(children: .combine)
            } else if let result = visibleSuccessResult {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: ExportBarLayout.buttonSpacing) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.success)
                            .accessibilityHidden(true)
                        Text(result.resultText)
                            .font(AppFont.body(11))
                            .foregroundStyle(Color.text1)
                    }
                    Button("Show in Finder") {
                        revealFolder(of: result)
                    }
                    .buttonStyle(.plain)
                    .font(AppFont.body(11, weight: .semibold))
                    .foregroundStyle(Color.accent)
                    .help("Show \(result.outputDirectory?.lastPathComponent ?? "the export folder") in Finder")
                }
                .lineLimit(1)
                .task(id: result) {
                    AccessibilityNotification.Announcement(result.resultText).post()
                    try? await Task.sleep(for: .seconds(ExportBarLayout.completionMessageSeconds))
                    dismissedResults.insert(result)
                }
            } else {
                summaryView
            }
            Spacer(minLength: 0)
            if !appState.exportQueue.isEmpty {
                queueButton
            }
            if !appState.presets.isEmpty {
                presetsMenu
            }
        }
    }

    /// A request that finished with failed files: stays until dismissed, with
    /// the aggregate result and the actions that resolve it.
    private func failureBanner(_ result: ExportRequestSummary) -> some View {
        VStack(alignment: .leading, spacing: ExportBarLayout.buttonSpacing) {
            HStack(alignment: .firstTextBaseline, spacing: ExportBarLayout.buttonSpacing) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.error)
                    .accessibilityHidden(true)
                Text(result.resultText)
                    .font(AppFont.body(11))
                    .foregroundStyle(Color.text1)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            HStack(spacing: metrics.controlColumnSpacing) {
                if result.canRetry {
                    bannerButton("Retry Failed", help: "Retry only the files that failed") {
                        appState.retryFailedExports(inRequest: result.requestID)
                    }
                }
                bannerButton("Show in Finder", help: "Show \(result.outputDirectory?.lastPathComponent ?? "the export folder") in Finder") {
                    revealFolder(of: result)
                }
                bannerButton("Details", help: "Show which files failed and why") {
                    showingQueuePopover = true
                }
                Spacer(minLength: 0)
                Button {
                    dismissedResults.insert(result)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.text3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss export result")
                .help("Dismiss")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: result) {
            AccessibilityNotification.Announcement(result.resultText).post()
        }
    }

    private func bannerButton(_ title: String, help: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(AppFont.body(11, weight: .semibold))
            .foregroundStyle(Color.accent)
            .lineLimit(1)
            .help(help)
    }

    private var queueButton: some View {
        Button {
            showingQueuePopover.toggle()
        } label: {
            queueIndicator
                .padding(.horizontal, metrics.expandedBodyInset)
                .padding(.vertical, ExportBarLayout.queueIndicatorVerticalPadding)
                .background(SidebarStateStyle.hover.backgroundColor, in: RoundedRectangle(cornerRadius: CornerRadius.md))
                .overlay {
                    RoundedRectangle(cornerRadius: CornerRadius.md)
                        .stroke(SidebarStateStyle.hover.borderColor, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show export queue")
        .accessibilityValue(queueAccessibilityValue)
        .help("Show export progress and finished jobs")
        .popover(isPresented: $showingQueuePopover) {
            ExportQueuePopover()
        }
    }

    private var presetsMenu: some View {
        Menu {
            Button("Selected Photos…") { promptPresetExport(selectedPhotos) }
                .disabled(appState.selectedItems.isEmpty)
            Button("All Photos…") { promptPresetExport(appState.library) }
                .disabled(appState.library.isEmpty)
        } label: {
            Text("With Presets…")
                .font(AppFont.body(10))
                .foregroundStyle(Color.text2)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(Color.text2)
        .disabled(appState.library.isEmpty)
        .accessibilityLabel("Export with Presets")
        .help("Export with Presets…: export several versions in one go, one per preset")
    }

    @ViewBuilder
    private var queueIndicator: some View {
        // Single-pass summary of the export queue. Previously this computed
        // three independent `.filter` passes over `exportQueue`; one reduce
        // captures the only states that affect the indicator.
        let summary = queueSummary()

        HStack(spacing: ExportBarLayout.buttonSpacing) {
            if summary.hasRunning, let progress = activeProgress {
                ProgressView(value: Double(progress.processed), total: Double(max(progress.total, 1)))
                    .progressViewStyle(.circular)
                    .controlSize(.mini)
                    .tint(Color.accent)
                Text("\(progress.processed)/\(progress.total)")
                    .font(AppFont.photoCount)
                    .foregroundStyle(Color.text2)
            } else if summary.hasFailed {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.error)
            } else if summary.hasQueued {
                Image(systemName: "clock")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.text2)
            } else if summary.hasCancelled {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.text3)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.success)
            }
        }
    }

    private struct QueueSummary {
        var hasRunning: Bool = false
        var hasFailed: Bool = false
        var hasQueued: Bool = false
        var hasCancelled: Bool = false
    }

    private func queueSummary() -> QueueSummary {
        appState.exportQueue.reduce(into: QueueSummary()) { summary, job in
            switch job.status {
            case .running:
                summary.hasRunning = true
            case .failed:
                summary.hasFailed = true
            case .cancelled:
                summary.hasCancelled = true
            case .queued:
                summary.hasQueued = true
            case .done:
                break
            }
        }
    }

    private var queueAccessibilityValue: String {
        let summary = queueSummary()
        if summary.hasRunning, let progress = activeProgress {
            return ExportRequestSummary.progressText(processed: progress.processed, total: progress.total)
        }
        if summary.hasFailed { return "Some exports failed" }
        if summary.hasQueued { return "Exports waiting to start" }
        if summary.hasCancelled { return "Exports cancelled" }
        return "Exports finished"
    }

    private func actionButton(
        title: LocalizedStringKey,
        actionDescription: LocalizedStringKey,
        systemImage: String,
        count: Int?,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        // Primary = the accent treatment; secondary = the quiet one.
        let stateStyle: SidebarStateStyle = isPrimary ? .selectedCurrent : .hover
        let countBackground = isPrimary ? Color.accentGlow : Color.surface3
        let countForeground = isPrimary ? Color.accent : Color.text1
        return Button(action: action) {
            HStack(spacing: ExportBarLayout.buttonSpacing) {
                Image(systemName: systemImage)
                    .font(.system(size: 10))
                Text(title)
                    .font(AppFont.buttonText)

                if let count {
                    Text("\(count)")
                        .font(AppFont.badgeSummary)
                        .foregroundStyle(countForeground)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(countBackground, in: Capsule())
                }
            }
            .lineLimit(1)
            .foregroundStyle(stateStyle.foregroundColor)
            .padding(.horizontal, metrics.expandedBodyInset)
            .padding(.vertical, ExportBarLayout.buttonVerticalPadding)
            .frame(maxWidth: .infinity)
            .background(stateStyle.backgroundColor, in: RoundedRectangle(cornerRadius: CornerRadius.md))
            .overlay {
                RoundedRectangle(cornerRadius: CornerRadius.md)
                    .stroke(stateStyle.borderColor, lineWidth: 1)
            }
            .opacity(stateStyle.opacity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(actionDescription)
        .accessibilityValue("\(count ?? 0) photos")
        .help(Text(actionDescription))
    }

    // MARK: - Export Logic

    /// Secondary path: pick several presets and export one version of each.
    private func promptPresetExport(_ items: [PhotoItem]) {
        guard !items.isEmpty, !appState.presets.isEmpty else { return }
        pendingExportItems = items
        showingExportSheet = true
    }

    /// Primary path: warn about missing LUT/overlay files, then the folder
    /// picker, using the current settings.
    private func directExport(_ items: [PhotoItem]) {
        guard !items.isEmpty else { return }
        let configs = [appState.currentConfig]
        Task { @MainActor in
            guard await confirmMissingAssets(in: configs),
                  let dir = chooseOutputDirectory() else { return }
            appState.exportItems(items, to: dir)
        }
    }

    private func performExport() {
        showingExportSheet = false
        let items = pendingExportItems
        guard !items.isEmpty else { return }
        guard includeCurrentSettings || !selectedPresetIDs.isEmpty else { return }

        let includeCurrent = includeCurrentSettings
        let presetConfigs = appState.presets
            .filter { selectedPresetIDs.contains($0.id) }
            .map { (name: $0.name, config: exportConfig(for: $0)) }
        let configs = (includeCurrent ? [appState.currentConfig] : []) + presetConfigs.map(\.config)

        Task { @MainActor in
            guard await confirmMissingAssets(in: configs),
                  let dir = chooseOutputDirectory() else { return }

            // One request for every version, so the footer reports them as one
            // result and Finder opens once.
            let request = UUID()
            if includeCurrent {
                appState.exportItems(items, to: dir, request: request)
            }
            if !presetConfigs.isEmpty {
                appState.exportItems(items, to: dir, withPresets: presetConfigs, request: request)
            }
            selectedPresetIDs.removeAll()
        }
    }

    /// Returns true to proceed. Asks first only when an enabled layer's LUT or
    /// overlay file cannot be found (it would be silently skipped).
    @MainActor
    private func confirmMissingAssets(in configs: [ProcessingConfig]) async -> Bool {
        let missing = await ExportAssetWarning.missingAssets(in: configs)
        guard !missing.isEmpty else { return true }
        return ExportAssetWarning.confirmExport(despite: missing)
    }

    @MainActor
    private func chooseOutputDirectory() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.message = "Choose output folder"
        if !lastExportDirectory.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: lastExportDirectory)
        }
        guard panel.runModal() == .OK, let dir = panel.url else { return nil }
        lastExportDirectory = dir.path
        return dir
    }

    private var exportSheet: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                Text("Export \(pendingExportItems.count) photo\(pendingExportItems.count == 1 ? "" : "s") with Presets")
                    .font(AppFont.body(14, weight: .semibold))
                    .foregroundStyle(Color.text0)

                Toggle(isOn: $includeCurrentSettings) {
                    HStack(spacing: 6) {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(Color.text2)
                        Text("Current Settings")
                            .font(AppFont.body(12))
                        if let name = appState.activePresetName {
                            Text("(\(name))")
                                .font(AppFont.body(11))
                                .foregroundStyle(Color.text2)
                        }
                        Spacer(minLength: 0)
                        versionDetail(
                            config: appState.currentConfig,
                            suffix: AppState.exportSuffix(presetName: appState.activePresetName)
                        )
                    }
                }

                if !appState.presets.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Also export with presets:")
                            .font(AppFont.body(11))
                            .foregroundStyle(Color.text2)

                        // Heading above and buttons below stay pinned; only the
                        // preset rows scroll, however many presets there are.
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(appState.presets) { preset in
                                    Toggle(isOn: presetToggleBinding(preset.id)) {
                                        HStack(spacing: 6) {
                                            Text(preset.name)
                                                .font(AppFont.body(12))
                                            Spacer(minLength: 0)
                                            versionDetail(
                                                config: exportConfig(for: preset),
                                                suffix: AppState.exportSuffix(presetName: preset.name)
                                            )
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.trailing, ExportBarLayout.scrollbarClearance)
                        }
                        .frame(maxHeight: ExportBarLayout.sheetPresetListMaxHeight)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(20)

            Divider()

            HStack {
                Button("Cancel") {
                    showingExportSheet = false
                    selectedPresetIDs.removeAll()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                let totalExports = (includeCurrentSettings ? 1 : 0) + selectedPresetIDs.count
                Button(totalExports > 1 ? "Export \(totalExports) Versions" : "Export") {
                    performExport()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(totalExports == 0)
            }
            .padding(20)
        }
        .frame(width: 340)
    }

    /// "PNG · _film_fade" — the format and file-name suffix of one version.
    private func versionDetail(config: ProcessingConfig, suffix: String) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text("\(ExportSummary.formatText(config: config)) · _\(suffix)")
                .font(AppFont.mono(9))
                .foregroundStyle(Color.text3)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(ExportSummary.metadataStatusText(config: config))
                .font(AppFont.body(9, weight: .medium))
                .foregroundStyle(config.noMetadata ? Color.text2 : Color.text3)
                .lineLimit(1)
        }
    }

    /// What a preset version actually exports with: the preset's settings, but
    /// with "Strip metadata" kept on if the user has it on (same rule as applying).
    private func exportConfig(for preset: Preset) -> ProcessingConfig {
        PresetApplication.config(applying: preset.config, over: appState.currentConfig)
    }

    private func presetToggleBinding(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { selectedPresetIDs.contains(id) },
            set: { enabled in
                if enabled { selectedPresetIDs.insert(id) }
                else { selectedPresetIDs.remove(id) }
            }
        )
    }
}

// MARK: - Export Queue Popover

/// Which failures a job row shows: the first few, or all of them once expanded.
enum ExportFailureListing {
    static func visible(_ failures: [ExportItemFailure], expanded: Bool) -> [ExportItemFailure] {
        expanded ? failures : Array(failures.prefix(ExportBarLayout.visibleFailureCount))
    }

    /// More failures than fit inline, so a "Show all" toggle is needed.
    static func isCollapsible(total: Int) -> Bool { total > ExportBarLayout.visibleFailureCount }
}

struct ExportQueuePopover: View {
    @Environment(AppState.self) var appState
    @Environment(\.sidebarMetrics) private var metrics
    @State private var expandedFailureJobs: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.expandedBodyInset) {
            HStack {
                Text("EXPORT QUEUE")
                    .font(AppFont.sectionHeader)
                    .tracking(1.5)
                    .foregroundStyle(Color.text3)
                Spacer()
                if appState.exportQueue.contains(where: { $0.status.isFinished }) {
                    Button("Clear Finished") {
                        appState.clearFinishedExports()
                    }
                    .font(AppFont.body(10))
                    .foregroundStyle(Color.text2)
                    .buttonStyle(.plain)
                    .help("Clear finished, failed, and cancelled exports")
                }
            }

            // The heading and "Clear Finished" above stay put; a long history
            // scrolls instead of growing the popover off screen.
            ScrollView {
                VStack(alignment: .leading, spacing: metrics.expandedBodyInset) {
                    ForEach(appState.exportQueue) { job in
                        jobRow(job)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: ExportBarLayout.queueListMaxHeight)
        }
        .padding(metrics.outerInset)
        .frame(width: ExportBarLayout.queuePopoverWidth)
        .background(Color.surface1)
    }

    private func jobRow(_ job: ExportJob) -> some View {
        let rowStyle = jobRowStyle(job)

        return HStack(spacing: Spacing.sm) {
            statusIcon(job.status)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text("\(job.items.count) photo\(job.items.count == 1 ? "" : "s")")
                        .font(AppFont.body(11))
                        .foregroundStyle(Color.text1)
                    if let label = job.label {
                        Text(label)
                            .font(AppFont.mono(9))
                            .foregroundStyle(Color.text3)
                    }
                }
                .lineLimit(1)
                if job.status == .running {
                    ProgressView(value: job.progress)
                        .progressViewStyle(.linear)
                        .tint(Color.accent)
                        .frame(height: 3)
                }
                if case .failed(let message) = job.status {
                    Text(message)
                        .font(AppFont.body(11))
                        .foregroundStyle(Color.text1)
                        .fixedSize(horizontal: false, vertical: true)
                    failureList(job)
                }
            }
            Spacer()
            if job.status == .done {
                Button {
                    NSWorkspace.shared.open(job.outputDirectory)
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.text2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Reveal export folder")
                .help("Reveal export folder")
            }
            if job.status == .running {
                Button {
                    appState.cancelJob(job)
                } label: {
                    Image(systemName: "xmark.circle")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.text2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel export")
                .help("Cancel export")
            }
            if case .failed = job.status {
                Button {
                    appState.retryJob(job)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.text2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(retryLabel(for: job))
                .help(retryLabel(for: job))
            }
        }
        .padding(.horizontal, metrics.expandedBodyInset)
        .padding(.vertical, metrics.expandedBodyInset)
        .background(rowStyle.backgroundColor, in: RoundedRectangle(cornerRadius: CornerRadius.md))
        .overlay {
            RoundedRectangle(cornerRadius: CornerRadius.md)
                .stroke(rowStyle.borderColor, lineWidth: 1)
        }
    }

    /// The first few failures inline; the rest behind a toggle, in a bounded
    /// scroll area so hundreds of failures can't blow up the row.
    @ViewBuilder
    private func failureList(_ job: ExportJob) -> some View {
        let expanded = expandedFailureJobs.contains(job.id)
        let rows = ExportFailureListing.visible(job.failures, expanded: expanded)

        if expanded {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(rows) { failureRow($0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: ExportBarLayout.failureListMaxHeight)
        } else {
            ForEach(rows) { failureRow($0) }
        }

        if ExportFailureListing.isCollapsible(total: job.failures.count) {
            Button {
                if expanded { expandedFailureJobs.remove(job.id) } else { expandedFailureJobs.insert(job.id) }
            } label: {
                Text(expanded ? "Show Fewer" : "Show All \(job.failures.count) Failures")
                    .font(AppFont.body(10, weight: .semibold))
                    .foregroundStyle(Color.accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(expanded ? "Show fewer failures" : "Show all \(job.failures.count) failures")
        }
    }

    private func failureRow(_ failure: ExportItemFailure) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(failure.fileName)
                .font(AppFont.mono(9))
                .foregroundStyle(Color.text1)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(failure.message)
                .font(AppFont.body(10))
                .foregroundStyle(Color.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .help("\(failure.fileName): \(failure.message)")
    }

    private func retryLabel(for job: ExportJob) -> String {
        let count = job.failures.count
        guard count > 0 else { return "Retry failed export" }
        return "Retry \(count) failed \(count == 1 ? "photo" : "photos")"
    }

    private func jobRowStyle(_ job: ExportJob) -> SidebarStateStyle {
        switch job.status {
        case .running:
            return .focus
        case .queued, .done, .cancelled, .failed:
            return .hover
        }
    }

    @ViewBuilder
    private func statusIcon(_ status: ExportJob.JobStatus) -> some View {
        switch status {
        case .queued:
            Image(systemName: "clock")
                .font(.system(size: 10))
                .foregroundStyle(Color.text3)
        case .running:
            ProgressView()
                .controlSize(.mini)
                .tint(Color.accent)
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 10))
                .foregroundStyle(Color.success)
        case .cancelled:
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 10))
                .foregroundStyle(Color.text3)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(Color.error)
        }
    }
}
