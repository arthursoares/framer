import SwiftUI
import FramerCore

private enum ExportBarLayout {
    static let buttonSpacing = 4.0
    static let buttonVerticalPadding = 7.0
    static let queuePopoverWidth = 260.0
    static let visibleFailureCount = 5
    static let queueIndicatorVerticalPadding = 3.0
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

    /// Like `formatText(_:)`, but an active Adaptive JPEG layer turns the
    /// fixed "JPEG 90%" into its policy with the slider as a ceiling —
    /// "JPEG Balanced, max 90%" / "JPEG ~1000 KB, max 90%".
    static func formatText(config: ProcessingConfig) -> String {
        guard let adaptive = config.adaptiveJPEG,
              case .jpeg(let quality) = config.outputFormat else {
            return formatText(config.outputFormat)
        }
        return "JPEG \(adaptive.summary), max \(quality)%"
    }

    /// The name the first file will get (a `_2` is added only if it is taken).
    static func sampleFileName(config: ProcessingConfig, suffix: String, sourceName: String?) -> String {
        let stem = sourceName.map { ($0 as NSString).deletingPathExtension } ?? "photo"
        let ext = config.outputFormat == .png ? "png" : "jpg"
        return "\(stem)_\(suffix).\(ext)"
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
    func clearFinishedExports() {
        exportQueue.removeAll { $0.status.isFinished }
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
    @State private var dismissedCompletionIDs: Set<UUID> = []

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.borderDefault).frame(height: 1)
            VStack(spacing: metrics.expandedBodyInset) {
                HStack(spacing: metrics.expandedBodyInset) {
                    actionButton(
                        title: "Export Selected",
                        actionDescription: "Export selected photos",
                        systemImage: "square.and.arrow.up",
                        count: appState.selectedItems.isEmpty ? nil : appState.selectedItems.count,
                        stateStyle: .hover,
                        countBackground: Color.surface3,
                        countForeground: Color.text1,
                        action: {
                            directExport(selectedPhotos)
                        }
                    )
                    .disabled(appState.selectedItems.isEmpty)

                    actionButton(
                        title: "Export All",
                        actionDescription: "Export all photos",
                        systemImage: "square.and.arrow.up.on.square",
                        count: appState.library.isEmpty ? nil : appState.library.count,
                        stateStyle: .selectedCurrent,
                        countBackground: Color.accentGlow,
                        countForeground: Color.accent,
                        action: {
                            directExport(appState.library)
                        }
                    )
                    .disabled(appState.library.isEmpty)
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

    /// Most recent finished job to confirm, until it times out or is dismissed.
    private var completedJob: ExportJob? {
        guard !appState.exportQueue.contains(where: { $0.status == .running || $0.status == .queued }) else { return nil }
        guard let job = appState.exportQueue.last, job.status == .done,
              !dismissedCompletionIDs.contains(job.id) else { return nil }
        return job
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
            if let job = completedJob {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: ExportBarLayout.buttonSpacing) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.success)
                            .accessibilityHidden(true)
                        Text("Exported \(job.items.count) \(job.items.count == 1 ? "photo" : "photos")")
                            .font(AppFont.body(11))
                            .foregroundStyle(Color.text1)
                    }
                    Button("Show in Finder") {
                        NSWorkspace.shared.open(job.outputDirectory)
                    }
                    .buttonStyle(.plain)
                    .font(AppFont.body(11, weight: .semibold))
                    .foregroundStyle(Color.accent)
                    .help("Show \(job.outputDirectory.lastPathComponent) in Finder")
                }
                .lineLimit(1)
                .task(id: job.id) {
                    AccessibilityNotification.Announcement(
                        "Exported \(job.items.count) \(job.items.count == 1 ? "photo" : "photos")"
                    ).post()
                    try? await Task.sleep(for: .seconds(ExportBarLayout.completionMessageSeconds))
                    dismissedCompletionIDs.insert(job.id)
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
            if let job = summary.firstRunning {
                ProgressView(value: job.progress)
                    .progressViewStyle(.circular)
                    .controlSize(.mini)
                    .tint(Color.accent)
                Text("\(job.completedCount)/\(job.items.count)")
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
        var firstRunning: ExportJob?
        var hasFailed: Bool = false
        var hasQueued: Bool = false
        var hasCancelled: Bool = false
    }

    private func queueSummary() -> QueueSummary {
        appState.exportQueue.reduce(into: QueueSummary()) { summary, job in
            switch job.status {
            case .running:
                if summary.firstRunning == nil { summary.firstRunning = job }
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
        if let job = summary.firstRunning {
            return "Exporting \(job.completedCount) of \(job.items.count) photos"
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
        stateStyle: SidebarStateStyle,
        countBackground: Color,
        countForeground: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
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

    /// Primary path: straight to the folder picker, using the current settings.
    private func directExport(_ items: [PhotoItem]) {
        guard !items.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.message = "Choose output folder"
        if !lastExportDirectory.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: lastExportDirectory)
        }
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        lastExportDirectory = dir.path
        appState.exportItems(items, to: dir)
    }

    private func performExport() {
        showingExportSheet = false
        let items = pendingExportItems
        guard !items.isEmpty else { return }
        guard includeCurrentSettings || !selectedPresetIDs.isEmpty else { return }

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.message = "Choose output folder"
        if !lastExportDirectory.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: lastExportDirectory)
        }
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        lastExportDirectory = dir.path

        if includeCurrentSettings {
            appState.exportItems(items, to: dir)
        }

        let presetConfigs = appState.presets
            .filter { selectedPresetIDs.contains($0.id) }
            .map { (name: $0.name, config: $0.config) }

        if !presetConfigs.isEmpty {
            appState.exportItems(items, to: dir, withPresets: presetConfigs)
        }

        selectedPresetIDs.removeAll()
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

                        ForEach(appState.presets) { preset in
                            Toggle(isOn: presetToggleBinding(preset.id)) {
                                HStack(spacing: 6) {
                                    Text(preset.name)
                                        .font(AppFont.body(12))
                                    Spacer(minLength: 0)
                                    versionDetail(
                                        config: preset.config,
                                        suffix: AppState.exportSuffix(presetName: preset.name)
                                    )
                                }
                            }
                        }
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
        Text("\(ExportSummary.formatText(config: config)) · _\(suffix)")
            .font(AppFont.mono(9))
            .foregroundStyle(Color.text3)
            .lineLimit(1)
            .truncationMode(.middle)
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

struct ExportQueuePopover: View {
    @Environment(AppState.self) var appState
    @Environment(\.sidebarMetrics) private var metrics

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

            ForEach(appState.exportQueue) { job in
                jobRow(job)
            }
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
                    ForEach(job.failures.prefix(ExportBarLayout.visibleFailureCount)) { failure in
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
                    if job.failures.count > ExportBarLayout.visibleFailureCount {
                        Text("+\(job.failures.count - ExportBarLayout.visibleFailureCount) more")
                            .font(AppFont.body(10))
                            .foregroundStyle(Color.text3)
                    }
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
