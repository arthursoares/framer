import SwiftUI
import PhotosUI
import ImageIO
import FramerCore

struct EditorOperationAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// Copy for the Share menu. Edits are shared by every photo in the library, so
/// the menu says so and names how many photos "Share All" will render.
enum ShareScopeCopy {
    static let singleActionTitle = "Share"
    static let currentActionTitle = "Share Current Photo"

    static func allActionTitle(photoCount: Int) -> String {
        "Share All \(photoCount) Photos"
    }

    /// Shown only when there is more than one photo.
    static func editsNote(photoCount: Int) -> String? {
        photoCount > 1 ? "Edits apply to all \(photoCount) photos" : nil
    }
}

/// What to do with a finished share render before the share sheet opens.
enum ShareDecision: Equatable {
    /// Every photo rendered: open the share sheet.
    case shareNow
    /// Some photos failed: ask the user first (share the rest / retry / cancel).
    case confirmPartial(ShareConfirmationPrompt)
    /// Nothing rendered: show an error, no share sheet.
    case allFailed
}

/// User-facing copy for the "some photos failed" confirmation.
struct ShareConfirmationPrompt: Equatable {
    let title: String
    let message: String
    let shareTitle: String
    let retryTitle = "Retry Failed"
    let cancelTitle = "Cancel"
}

/// A render held back while the user decides what to do about failed photos.
struct PendingShare: Identifiable {
    var id = UUID()
    /// Every folder holding rendered output (the first run, plus any retries).
    var workDirectories: [URL]
    var files: [URL]
    var failures: [ShareFailure]
    let totalCount: Int
    /// Set once the user chose Retry Failed, so dismissing the dialog does not discard.
    var isRetrying = false

    init(result: ShareRenderResult, totalCount: Int) {
        workDirectories = [result.workDirectory]
        files = result.files
        failures = result.failures
        self.totalCount = totalCount
    }

    /// Adds the output of a "Retry Failed" run. Photos that rendered stay;
    /// `failures` becomes whatever still failed.
    func merging(retry result: ShareRenderResult) -> PendingShare {
        var merged = self
        merged.id = UUID()
        merged.isRetrying = false
        merged.workDirectories.append(result.workDirectory)
        merged.files += result.files
        merged.failures = result.failures
        return merged
    }
}

enum BatchShareCompletion {
    /// Most failed photos named in the confirmation; the rest are summarised.
    static let maxListedFailures = 3

    /// Pure decision for a finished render. `okCount` photos rendered out of
    /// `totalCount`; `failures` names the ones that did not.
    static func decision(
        okCount: Int,
        totalCount: Int,
        failures: [ShareFailure]
    ) -> ShareDecision {
        guard okCount > 0 else { return .allFailed }
        guard okCount < totalCount else { return .shareNow }
        return .confirmPartial(ShareConfirmationPrompt(
            title: "\(okCount) of \(totalCount) Photos Ready",
            message: failureMessage(failedCount: totalCount - okCount, failures: failures),
            shareTitle: "Share \(okCount) \(okCount == 1 ? "Photo" : "Photos")"
        ))
    }

    /// Alert for a render where nothing could be prepared.
    static func allFailedAlert(totalCount: Int) -> EditorOperationAlert {
        EditorOperationAlert(
            title: totalCount == 1 ? "Photo Not Shared" : "Photos Not Shared",
            message: totalCount == 1
                ? "Framer couldn’t prepare this photo for sharing."
                : "Framer couldn’t prepare any photos for sharing."
        )
    }

    static func failureMessage(failedCount: Int, failures: [ShareFailure]) -> String {
        let header = "\(failedCount) \(failedCount == 1 ? "photo couldn’t" : "photos couldn’t") be prepared."
        guard !failures.isEmpty else { return header }
        var lines = failures.prefix(maxListedFailures).map { "\($0.fileName) — \($0.reason)" }
        let hidden = failedCount - lines.count
        if hidden > 0 {
            lines.append("and \(hidden) more")
        }
        return ([header] + lines).joined(separator: "\n")
    }

    static func removeDirectories(_ directories: [URL]) {
        for directory in directories {
            try? FileManager.default.removeItem(at: directory)
        }
    }
}

struct EditorView: View {
    @Environment(AppState.self) var appState
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var undoCoalescer = ConfigUndoCoalescer()
    /// Open layer editors (at most one), by layer id.
    @State private var layerPath: [UUID] = []
    @State private var editorHeight: CGFloat = 0
    @State private var viewModel = PreviewViewModel()
    @State private var presetCache = PresetPreviewCache()
    @State private var selectedPickerItems: [PhotosPickerItem] = []
    @State private var photoImporter = PhotoImportCoordinator()
    @State private var shareCoordinator = ShareCoordinator()
    @State private var operationAlert: EditorOperationAlert?
    /// Rendered photos held back while the user answers the partial-failure prompt.
    @State private var heldShare: PendingShare?
    @State private var showShareConfirmation = false

    private var heldSharePrompt: ShareConfirmationPrompt? {
        guard let held = heldShare else { return nil }
        let decision = BatchShareCompletion.decision(
            okCount: held.files.count, totalCount: held.totalCount, failures: held.failures
        )
        if case .confirmPartial(let prompt) = decision { return prompt }
        return nil
    }

    private var shareConfirmationBinding: Binding<Bool> {
        Binding(
            get: { showShareConfirmation },
            set: { isPresented in
                showShareConfirmation = isPresented
                guard !isPresented, let id = heldShare?.id else { return }
                // Dismissed without choosing (tap outside). Chosen actions update
                // `heldShare` in the same turn, so check one turn later.
                Task { @MainActor in
                    if let held = heldShare, held.id == id, !held.isRetrying {
                        discardHeldShare()
                    }
                }
            }
        )
    }

    private var layersBinding: Binding<[CompositionLayer]> {
        Binding(
            get: { appState.editorLayers },
            set: { appState.editorLayers = $0 }
        )
    }

    private var presetPreviewRenderKey: MobilePresetPreviewRenderKey {
        MobilePresetPreviewRenderKey(
            photoID: appState.selectedPhoto?.id,
            photoRotation: appState.selectedPhoto?.rotation,
            presets: appState.presets
        )
    }

    var body: some View {
        @Bindable var appState = appState

        NavigationStack(path: $layerPath) {
            VStack(spacing: 0) {
                // Preview area
                PreviewArea(
                    viewModel: viewModel,
                    showingOriginal: $appState.showingOriginal
                )

                // Photo filmstrip (when photos loaded)
                if !appState.library.isEmpty {
                    photoFilmstrip
                }

                // Bottom panel
                BottomPanel(
                    presetCache: presetCache,
                    availableHeight: editorHeight,
                    openLayer: { layerPath = [$0] }
                )
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { editorHeight = $0 }
            .background(Color.surface0)
            .navigationDestination(for: UUID.self) { layerID in
                if let index = layersBinding.wrappedValue.firstIndex(where: { $0.id == layerID }) {
                    LayerDetailView(layer: Binding(
                        get: {
                            guard layersBinding.wrappedValue.indices.contains(index),
                                  layersBinding.wrappedValue[index].id == layerID else {
                                return layersBinding.wrappedValue.first { $0.id == layerID } ?? .border(BorderLayerParams())
                            }
                            return layersBinding.wrappedValue[index]
                        },
                        set: {
                            if let i = layersBinding.wrappedValue.firstIndex(where: { $0.id == layerID }) {
                                layersBinding.wrappedValue[i] = $0
                            }
                        }
                    ), viewModel: viewModel, onDelete: {
                        if let i = layersBinding.wrappedValue.firstIndex(where: { $0.id == layerID }) {
                            layersBinding.wrappedValue.remove(at: i)
                        }
                    })
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(appState.selectedPhoto?.url.deletingPathExtension().lastPathComponent ?? "Framer")
                        .font(AppFont.body(14, weight: .medium))
                        .foregroundStyle(Color.text0)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                ToolbarItem(placement: .topBarLeading) {
                    PhotosPicker(
                        selection: $selectedPickerItems,
                        maxSelectionCount: 50,
                        selectionBehavior: .ordered,
                        matching: .images
                    ) {
                        Image(systemName: "photo.on.rectangle")
                            .foregroundStyle(Color.accent)
                    }
                    .accessibilityLabel("Add Photos")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if appState.selectedPhoto != nil {
                        Button {
                            if let photo = appState.selectedPhoto {
                                appState.rotateItem(photo.id, clockwise: true)
                            }
                        } label: {
                            Image(systemName: "rotate.right")
                                .foregroundStyle(Color.text2)
                        }
                        .accessibilityLabel("Rotate Clockwise")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if viewModel.previewImage != nil {
                        shareControl
                    }
                }
            }
            .toolbarBackground(Color.surface1, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .photosPicker(
            isPresented: $appState.showingPhotosPicker,
            selection: $selectedPickerItems,
            maxSelectionCount: 50,
            selectionBehavior: .ordered,
            matching: .images
        )
        .overlay {
            if photoImporter.isLoading {
                Color.black.opacity(0.5)
                    .ignoresSafeArea()
                    .overlay {
                        VStack(spacing: 12) {
                            ProgressView("Loading photos...")
                                .tint(Color.accent)
                            Button("Cancel") {
                                photoImporter.cancel()
                                selectedPickerItems.removeAll()
                            }
                            .font(AppFont.buttonText)
                            .foregroundStyle(Color.accent)
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityHint("Stops loading photos")
                        }
                        .padding(24)
                        .background(Color.surface2, in: RoundedRectangle(cornerRadius: CornerRadius.lg))
                    }
            }
            if shareCoordinator.isRunning {
                Color.black.opacity(0.5)
                    .ignoresSafeArea()
                    .overlay {
                        VStack(spacing: 12) {
                            ProgressView(
                                value: Double(shareCoordinator.completed),
                                total: Double(max(1, shareCoordinator.total))
                            )
                            .tint(Color.accent)
                            .frame(width: 200)
                            Text(shareCoordinator.total == 1
                                 ? "Preparing photo..."
                                 : "Preparing \(shareCoordinator.completed)/\(shareCoordinator.total)...")
                                .font(AppFont.body(13))
                                .foregroundStyle(Color.text1)
                            Button("Cancel") {
                                shareCoordinator.cancel()
                                discardHeldShare()
                            }
                            .font(AppFont.buttonText)
                            .foregroundStyle(Color.accent)
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityHint("Stops preparing photos for sharing")
                        }
                        .padding(24)
                        .background(Color.surface2, in: RoundedRectangle(cornerRadius: CornerRadius.lg))
                    }
            }
        }
        .onChange(of: selectedPickerItems) { _, items in
            guard !items.isEmpty else {
                selectedPickerItems.removeAll()
                return
            }
            loadPhotos(from: items)
        }
        .onChange(of: appState.showingOriginal) { _, isShowingOriginal in
            if isShowingOriginal {
                viewModel.loadOriginalIfNeeded(for: appState.selectedPhoto)
            }
        }
        .onChange(of: appState.selectedIndex) { _, _ in
            appState.showingOriginal = false
            updatePreview()
        }
        .onChange(of: appState.currentConfig) { old, new in
            // An edit that changes the picture returns to the edited image
            // instead of leaving a stale "Before" on screen.
            if PreviewComparison.isVisualChange(from: old, to: new) {
                appState.showingOriginal = false
            }
            updatePreview()
            // Single undo hook for every config edit (shake / three-finger
            // swipe / ⌘Z on iPad) — see ConfigUndoCoalescer.
            undoCoalescer.configChanged(
                from: old,
                to: new,
                undoManager: undoManager,
                current: { appState.currentConfig },
                restore: { appState.currentConfig = $0 }
            )
        }
        .onChange(of: appState.selectedPhoto?.rotation) { _, _ in updatePreview() }
        .onChange(of: appState.library.count) { _, _ in
            updatePreview()
        }
        .onChange(of: presetPreviewRenderKey) { _, _ in
            regeneratePresetPreviews()
        }
        .onAppear {
            updatePreview()
            regeneratePresetPreviews()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.didReceiveMemoryWarningNotification
        )) { _ in viewModel.handleMemoryWarning() }
        .onDisappear {
            photoImporter.cancel()
            shareCoordinator.cancel()
            discardHeldShare()
        }
        .alert(item: $operationAlert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
        }
        .confirmationDialog(
            heldSharePrompt?.title ?? "",
            isPresented: shareConfirmationBinding,
            titleVisibility: .visible,
            presenting: heldSharePrompt
        ) { prompt in
            Button(prompt.shareTitle) { shareHeldPhotos() }
            Button(prompt.retryTitle) { retryFailedShare() }
            Button(prompt.cancelTitle, role: .cancel) { discardHeldShare() }
        } message: { prompt in
            Text(prompt.message)
        }
    }

    // MARK: - Photo Filmstrip

    /// One photo: a plain Share button. Several: a menu that says how many
    /// photos "Share All" renders and that edits apply to all of them.
    @ViewBuilder
    private var shareControl: some View {
        let count = appState.library.count
        if count <= 1 {
            Button {
                shareCurrent()
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(Color.accent)
            }
            .accessibilityLabel(ShareScopeCopy.singleActionTitle)
        } else {
            Menu {
                if let note = ShareScopeCopy.editsNote(photoCount: count) {
                    Section(note) {
                        shareMenuButtons(photoCount: count)
                    }
                } else {
                    shareMenuButtons(photoCount: count)
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(Color.accent)
            }
            .accessibilityLabel(ShareScopeCopy.singleActionTitle)
        }
    }

    @ViewBuilder
    private func shareMenuButtons(photoCount: Int) -> some View {
        Button {
            shareCurrent()
        } label: {
            Label(ShareScopeCopy.currentActionTitle, systemImage: "square.and.arrow.up")
        }
        Button {
            shareAllProcessed()
        } label: {
            Label(ShareScopeCopy.allActionTitle(photoCount: photoCount), systemImage: "photo.on.rectangle.angled")
        }
    }

    private var photoFilmstrip: some View {
        ScrollViewReader { proxy in
            filmstripContent
                .onAppear { scrollFilmstrip(to: appState.selectedPhoto?.id, with: proxy, animated: false) }
                // Covers taps, swipes on the preview, imports and removals alike.
                .onChange(of: appState.selectedPhoto?.id) { _, id in
                    scrollFilmstrip(to: id, with: proxy, animated: true)
                }
        }
    }

    private func scrollFilmstrip(to id: PhotoItem.ID?, with proxy: ScrollViewProxy, animated: Bool) {
        guard let id else { return }
        withAnimation(animated && !reduceMotion ? .easeInOut(duration: 0.2) : nil) {
            proxy.scrollTo(id, anchor: .center)
        }
    }

    private var filmstripContent: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(appState.library.enumerated()), id: \.element.id) { index, item in
                    Button {
                        appState.selectedIndex = index
                    } label: {
                        ZStack {
                            Color.surface3
                            AsyncThumbnail(url: item.url)
                        }
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(index == appState.selectedIndex ? Color.accent : .clear, lineWidth: 1.5)
                        )
                        .opacity(index == appState.selectedIndex ? 1.0 : 0.55)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Photo \(index + 1)")
                    .accessibilityHint("Select photo")
                    .accessibilityValue(index == appState.selectedIndex ? "Selected" : "")
                    .contextMenu {
                        Button {
                            appState.rotateItem(item.id, clockwise: true)
                        } label: {
                            Label("Rotate Right", systemImage: "rotate.right")
                        }
                        Button {
                            appState.rotateItem(item.id, clockwise: false)
                        } label: {
                            Label("Rotate Left", systemImage: "rotate.left")
                        }
                        Divider()
                        Button(role: .destructive) {
                            withAnimation(reduceMotion ? nil : .default) {
                                let removedIndex = appState.library.firstIndex(where: { $0.id == item.id })
                                appState.library.removeAll { $0.id == item.id }
                                if let removedIndex {
                                    if removedIndex < appState.selectedIndex {
                                        appState.selectedIndex -= 1
                                    } else if removedIndex == appState.selectedIndex {
                                        appState.selectedIndex = min(appState.selectedIndex, max(0, appState.library.count - 1))
                                    }
                                }
                                if appState.selectedIndex >= appState.library.count {
                                    appState.selectedIndex = max(0, appState.library.count - 1)
                                }
                            }
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .background {
            Color.surface1
                .overlay(alignment: .top) {
                    Rectangle().fill(Color.borderDefault).frame(height: 1)
                }
        }
    }

    // MARK: - Actions

    private func updatePreview() {
        viewModel.updatePreview(
            for: appState.selectedPhoto,
            config: appState.currentConfig,
            includeOriginal: appState.showingOriginal
        )
    }

    private func regeneratePresetPreviews() {
        guard let photo = appState.selectedPhoto else {
            presetCache.clear()
            return
        }
        // Rendered in strip order, so the cards on screen get thumbnails first.
        presetCache.regenerate(for: photo, presets: MobilePresetShelf.ordered(appState.presets))
    }

    private func loadPhotos(from items: [PhotosPickerItem]) {
        photoImporter.start {
            var newItems: [PhotoItem] = []
            var temporaryURLs: [URL] = []
            var failureCount = 0
            for (offset, item) in items.enumerated() {
                guard !Task.isCancelled else { break }
                // Keeps the original bytes, name and type (see PhotoImportLoader).
                let number = appState.library.count + offset + 1
                guard let loaded = await PhotoImportLoader.load(item, index: number) else {
                    if !Task.isCancelled { failureCount += 1 }
                    continue
                }
                temporaryURLs.append(loaded.folder)
                newItems.append(loaded.item)
            }
            return PhotoImportResult(
                items: newItems,
                temporaryURLs: temporaryURLs,
                failureCount: failureCount
            )
        } onComplete: { newItems in
            appState.addPhotos(newItems)
        } clearSelection: {
            selectedPickerItems.removeAll()
        } onFeedback: { result in
            if let message = PhotoImportCoordinator.feedbackMessage(for: result) {
                operationAlert = EditorOperationAlert(title: "Photos", message: message)
            }
        }
    }

    private func shareAllProcessed() {
        startShare(items: appState.library)
    }

    /// Same full-resolution render as Share All, for the selected photo only,
    /// so format, quality and metadata settings apply to what is shared.
    private func shareCurrent() {
        guard let photo = appState.selectedPhoto else { return }
        startShare(items: [photo])
    }

    private func startShare(items: [PhotoItem]) {
        let totalCount = items.count
        shareCoordinator.start(items: items, config: appState.currentConfig) { result in
            handleFinishedShare(PendingShare(result: result, totalCount: totalCount))
        }
    }

    /// Decides what happens to a finished render. When some photos failed the
    /// user is asked before the share sheet opens, so the failure is never
    /// reported after the fact.
    private func handleFinishedShare(_ share: PendingShare) {
        let decision = BatchShareCompletion.decision(
            okCount: share.files.count, totalCount: share.totalCount, failures: share.failures
        )
        switch decision {
        case .allFailed:
            BatchShareCompletion.removeDirectories(share.workDirectories)
            operationAlert = BatchShareCompletion.allFailedAlert(totalCount: share.totalCount)
        case .shareNow:
            presentShareSheet(files: share.files, workDirectories: share.workDirectories, totalCount: share.totalCount)
        case .confirmPartial:
            heldShare = share
            showShareConfirmation = true
        }
    }

    private func shareHeldPhotos() {
        guard let held = heldShare else { return }
        heldShare = nil
        showShareConfirmation = false
        presentShareSheet(files: held.files, workDirectories: held.workDirectories, totalCount: held.totalCount)
    }

    /// Renders only the photos that failed, then asks again with the combined result.
    private func retryFailedShare() {
        guard var held = heldShare else { return }
        showShareConfirmation = false
        let failedIDs = Set(held.failures.map(\.itemID))
        let retryItems = appState.library.filter { failedIDs.contains($0.id) }
        guard !retryItems.isEmpty else {
            // The failed photos were removed from the library; nothing left to retry.
            shareHeldPhotos()
            return
        }
        held.isRetrying = true
        heldShare = held
        let previous = held
        let started = shareCoordinator.start(items: retryItems, config: appState.currentConfig) { result in
            heldShare = nil
            handleFinishedShare(previous.merging(retry: result))
        }
        if started == nil {
            // A render is already running; keep the held photos and ask again.
            held.isRetrying = false
            heldShare = held
            showShareConfirmation = true
        }
    }

    /// Drops the held photos and deletes their temporary files.
    private func discardHeldShare() {
        showShareConfirmation = false
        guard let held = heldShare else { return }
        heldShare = nil
        BatchShareCompletion.removeDirectories(held.workDirectories)
    }

    private func presentShareSheet(files: [URL], workDirectories: [URL], totalCount: Int) {
        let noun = totalCount == 1 ? "Photo" : "Photos"
        let activityVC = UIActivityViewController(activityItems: files, applicationActivities: nil)
        activityVC.completionWithItemsHandler = { _, _, _, _ in
            Task { @MainActor in
                BatchShareCompletion.removeDirectories(workDirectories)
            }
        }
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootVC = windowScene.windows.first?.rootViewController else {
            BatchShareCompletion.removeDirectories(workDirectories)
            operationAlert = EditorOperationAlert(
                title: "\(noun) Not Shared",
                message: "Framer couldn’t open the share sheet. Try again."
            )
            return
        }
        var presenter = rootVC
        while let presented = presenter.presentedViewController { presenter = presented }
        activityVC.popoverPresentationController?.sourceView = presenter.view
        presenter.present(activityVC, animated: true)
    }
}

struct PhotoImportResult: Sendable {
    let items: [PhotoItem]
    let temporaryURLs: [URL]
    let failureCount: Int

    init(items: [PhotoItem], temporaryURLs: [URL], failureCount: Int = 0) {
        self.items = items
        self.temporaryURLs = temporaryURLs
        self.failureCount = failureCount
    }
}

@MainActor
@Observable
final class PhotoImportCoordinator {
    private(set) var isLoading = false
    private var task: Task<Void, Never>?
    private var generation: UInt64 = 0

    @discardableResult
    func start(
        operation: @escaping @MainActor () async -> PhotoImportResult,
        onComplete: @escaping @MainActor ([PhotoItem]) -> Void,
        clearSelection: @escaping @MainActor () -> Void,
        onFeedback: @escaping @MainActor (PhotoImportResult) -> Void = { _ in }
    ) -> Task<Void, Never> {
        task?.cancel()
        generation &+= 1
        let requestGeneration = generation
        isLoading = true

        let newTask = Task {
            let result = await operation()
            guard !Task.isCancelled, requestGeneration == generation else {
                Self.removeTemporaryFiles(result.temporaryURLs)
                return
            }

            onComplete(result.items)
            clearSelection()
            onFeedback(result)
            finish(requestGeneration)
        }
        task = newTask
        return newTask
    }

    func cancel() {
        generation &+= 1
        task?.cancel()
        task = nil
        isLoading = false
    }

    private func finish(_ requestGeneration: UInt64) {
        guard requestGeneration == generation else { return }
        task = nil
        isLoading = false
    }

    nonisolated static func feedbackMessage(for result: PhotoImportResult) -> String? {
        guard result.failureCount > 0 else { return nil }
        let failed = result.failureCount
        let failedDescription = "\(failed) \(failed == 1 ? "photo couldn’t" : "photos couldn’t") be loaded."
        if result.items.isEmpty {
            return "No photos were added. \(failedDescription)"
        }
        let added = result.items.count
        return "Added \(added) \(added == 1 ? "photo" : "photos"). \(failedDescription)"
    }

    private nonisolated static func removeTemporaryFiles(_ urls: [URL]) {
        for url in urls {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

// MARK: - Async Thumbnail (simplified for iOS)

struct AsyncThumbnail: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Color.surface3
            }
        }
        .task(id: url) {
            image = await Self.loadThumbnail(from: url)
        }
    }

    private nonisolated static func loadThumbnail(from url: URL) async -> UIImage? {
        if let cached = thumbnailCache.object(forKey: url as NSURL) {
            return cached
        }

        return await Task.detached {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCache: false,
                kCGImageSourceShouldCacheImmediately: false,
                kCGImageSourceThumbnailMaxPixelSize: 200
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return nil
            }
            let image = UIImage(cgImage: cgImage)
            thumbnailCache.setObject(image, forKey: url as NSURL)
            return image
        }.value
    }

    private nonisolated(unsafe) static let thumbnailCache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 500
        return cache
    }()
}
