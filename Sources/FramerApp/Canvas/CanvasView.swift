import SwiftUI
import UniformTypeIdentifiers
import FramerCore

struct CanvasView: View {
    @Environment(AppState.self) var appState
    @State private var viewModel = PreviewViewModel()
    @Binding var showOriginal: Bool
    @State private var isDropTargeted = false
    @State private var zoomState =  ZoomState()
    @State private var viewportSize: CGSize = .zero
    @State private var scrollMonitor: Any?
    @State private var magnifyBase: CGFloat = 1.0
    @State private var isHoveringViewport = false
    @State private var panStartOffset: CGSize = .zero
    @State private var mouseLocationInViewport: CGPoint = .zero
    @State private var showDeleteAllConfirm = false

    var body: some View {
        content
            .onAppear {
                updatePreview()
                installScrollMonitor()
            }
            .onDisappear { removeScrollMonitor() }
            .onChange(of: appState.selectedItems) { _, _ in
                showOriginal = false
                zoomState.fitToWindow()
                updatePreview()
            }
            .onChange(of: showOriginal) { _, show in
                if show { viewModel.loadOriginalIfNeeded(for: appState.selectedPhoto) }
                // Recompute fitScale for the now-displayed image
                if let img = displayedImage {
                    updateFitScale(img: img, viewSize: viewportSize)
                }
            }
            .onChange(of: appState.currentConfig) { _, _ in
                updatePreview()
            }
            .onChange(of: appState.selectedPhoto?.rotation) { _, _ in updatePreview() }
    }

    private var content: some View {
        VStack(spacing: 0) {
            viewport
            filmstrip
            exifBar
        }
        .background { FilmstripKeyboardMonitorView(appState: appState) }
        .onReceive(NotificationCenter.default.publisher(for: .framerOpenPhotos)) { _ in openFilePicker() }
        .onReceive(NotificationCenter.default.publisher(for: .framerSelectAll)) { _ in
            appState.selectAllPhotos()
        }
        .onReceive(NotificationCenter.default.publisher(for: .framerToggleOriginal)) { _ in
            guard appState.selectedPhoto != nil else { return }
            showOriginal.toggle()
        }
        .onReceive(NotificationCenter.default.publisher(for: .framerDeleteSelected)) { _ in
            Motion.withAnimation { appState.removeSelected() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .framerDeleteAll)) { _ in
            guard !appState.library.isEmpty else { return }
            showDeleteAllConfirm = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .framerRotateCW)) { _ in
            for id in appState.selectedItems { appState.rotateItem(id, clockwise: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .framerRotateCCW)) { _ in
            for id in appState.selectedItems { appState.rotateItem(id, clockwise: false) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .framerPreviousPhoto)) { _ in navigateFilmstrip(forward: false) }
        .onReceive(NotificationCenter.default.publisher(for: .framerNextPhoto)) { _ in navigateFilmstrip(forward: true) }
        .modifier(ZoomCommandReceivers(
            zoomIn: zoomIn, zoomOut: zoomOut, fit: zoomToFit, actualSize: zoomToActualSize
        ))
        .alert("Remove All Photos from Framer?", isPresented: $showDeleteAllConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Remove All", role: .destructive) {
                Motion.withAnimation { appState.removeAllPhotos() }
            }
        } message: {
            Text("This removes all \(appState.library.count) photos from Framer. Your original files won't be deleted, and you can undo this.")
        }
    }

    // Zoom and Before/After are menu commands (View menu) and Space is handled
    // by FilmstripKeyboardMonitor, so none of them depend on which view holds
    // keyboard focus. The canvas no longer needs to be focusable.

    private func zoomIn() {
        guard displayedImage != nil else { return }
        Motion.withAnimation(.easeOut(duration: 0.15)) { zoomState.zoomIn() }
    }

    private func zoomOut() {
        guard displayedImage != nil else { return }
        Motion.withAnimation(.easeOut(duration: 0.15)) { zoomState.zoomOut() }
    }

    private func zoomToFit() {
        Motion.withAnimation(.easeInOut(duration: 0.25)) { zoomState.fitToWindow() }
    }

    private func zoomToActualSize() {
        guard displayedImage != nil else { return }
        Motion.withAnimation(.easeInOut(duration: 0.25)) { zoomState.actualPixels() }
    }

    @ViewBuilder
    private var filmstrip: some View {
        if !appState.library.isEmpty {
            FilmstripView(onToggleOriginal: { showOriginal.toggle() })
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background {
                    Color.surface1
                        .overlay(alignment: .top) {
                            Rectangle().fill(Color.borderDefault).frame(height: 1)
                        }
                }
        }
    }

    @ViewBuilder
    private var exifBar: some View {
        if let exif = viewModel.exifData {
            ExifInfoBar(exif: exif, config: appState.currentConfig, outputSize: viewModel.outputSize)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background {
                    Color.surface1
                        .overlay(alignment: .top) {
                            Rectangle().fill(Color.borderDefault).frame(height: 1)
                        }
                }
        }
    }

    private func updatePreview() {
        viewModel.updatePreview(
            for: appState.selectedPhoto,
            config: appState.currentConfig,
            includeOriginal: showOriginal
        )
    }

    /// SwiftUI can't inspect file names while hovering, so unsupported drops
    /// are rejected here (only drags carrying no file URLs) and otherwise
    /// reported via the import banner once the files are resolved.
    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        guard !fileProviders.isEmpty else { return false }

        let collector = DroppedURLCollector(count: fileProviders.count)
        let group = DispatchGroup()
        for (index, provider) in fileProviders.enumerated() {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { item, _ in
                defer { group.leave() }
                var url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let direct = item as? URL {
                    url = direct
                }
                guard let url else { return }
                let didAccess = url.startAccessingSecurityScopedResource()
                collector.set(url, didAccess: didAccess, at: index)
            }
        }
        // Add everything in one go so a multi-file drop yields one summary.
        group.notify(queue: .main) {
            let resolved = collector.resolved()
            appState.addPhotos(from: resolved.urls, unreadableCount: resolved.failedCount)
            for url in resolved.scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return true
    }

    private func openFilePicker() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.jpeg, .png, .tiff, .heic]
        if panel.runModal() == .OK {
            appState.addPhotos(from: panel.urls)
        }
    }

    private func navigateFilmstrip(forward: Bool) {
        appState.selectAdjacentPhoto(forward: forward)
    }

    // MARK: - Viewport

    private var viewport: some View {
        ZStack {
            Color.surface0
            RadialGradient(
                colors: [Color.accent.opacity(0.02), .clear],
                center: UnitPoint(x: 0.5, y: 0.4),
                startRadius: 0,
                endRadius: 400
            )

            if let img = displayedImage {
                zoomableImage(img)
            } else {
                viewportState
            }

            retainedPreviewProgress
            zoomOverlay
            errorOverlay
            importNoticeOverlay

            if isDropTargeted {
                RoundedRectangle(cornerRadius: CornerRadius.lg)
                    .stroke(Color.accentDim, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .background(Color.accentGlow, in: RoundedRectangle(cornerRadius: CornerRadius.lg))
                    .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                isHoveringViewport = true
                mouseLocationInViewport = location
            case .ended:
                isHoveringViewport = false
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    @ViewBuilder
    private var viewportState: some View {
        if appState.selectedPhoto == nil {
            emptyState
        } else if showOriginal, viewModel.isOriginalLoading {
            loadingState("Loading original…")
        } else if showOriginal, let error = viewModel.originalError {
            failureState(
                title: "Original unavailable",
                message: error,
                retry: retryOriginal,
                secondaryTitle: "Show Edited",
                secondaryAction: showEdited
            )
        } else if !showOriginal, viewModel.isLoading {
            loadingState("Rendering preview…")
        } else if !showOriginal, let error = viewModel.error {
            failureState(title: "Preview unavailable", message: error, retry: updatePreview)
        } else {
            loadingState(showOriginal ? "Loading original…" : "Rendering preview…")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.artframe")
                .font(.system(size: 48))
                .foregroundStyle(Color.text3)
            Text(appState.library.isEmpty ? "Open a photo to begin" : "Choose a photo")
                .font(AppFont.body(16, weight: .medium))
                .foregroundStyle(Color.text2)
            Text(appState.library.isEmpty
                 ? "Add photos from your Mac, or drag them here"
                 : "Select a photo from the filmstrip")
                .font(AppFont.body(13))
                .foregroundStyle(Color.text3)
                .multilineTextAlignment(.center)
            if appState.library.isEmpty {
                Button("Open Photos…", systemImage: "photo.on.rectangle", action: openFilePicker)
                    .font(AppFont.buttonText)
                    .buttonStyle(.borderedProminent)
                    .tint(Color.accentDim)
            }
        }
    }

    @ViewBuilder
    private var errorOverlay: some View {
        if !showOriginal, viewModel.previewImage != nil, let error = viewModel.error {
            VStack {
                Spacer()
                HStack(spacing: Spacing.md) {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .lineLimit(2)
                    Button("Retry", action: updatePreview)
                        .buttonStyle(.bordered)
                }
                .font(AppFont.body(11))
                .foregroundStyle(Color.errorText)
                .padding(8)
                .background(Color.surface2, in: RoundedRectangle(cornerRadius: CornerRadius.md))
                .padding()
            }
        }
    }

    @ViewBuilder
    private var importNoticeOverlay: some View {
        if let notice = appState.importNotice {
            VStack {
                ImportNoticeBanner(summary: notice.summary) {
                    appState.importNotice = nil
                }
                Spacer()
            }
            // Restarts whenever a new import lands; issues linger a little longer.
            .task(id: notice.id) {
                AccessibilityNotification.Announcement(notice.summary.message).post()
                try? await Task.sleep(for: .seconds(notice.summary.hasIssues ? 8 : 4))
                guard !Task.isCancelled else { return }
                if appState.importNotice?.id == notice.id { appState.importNotice = nil }
            }
        }
    }

    @ViewBuilder
    private var retainedPreviewProgress: some View {
        if !showOriginal, viewModel.previewImage != nil, viewModel.isRenderSlow {
            VStack {
                Spacer()
                HStack(spacing: Spacing.sm) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Updating preview…")
                        .font(AppFont.body(11))
                }
                .foregroundStyle(Color.text1)
                .padding(.horizontal, Spacing.md)
                .padding(.vertical, Spacing.sm)
                .background(Color.surface2, in: Capsule())
                .padding()
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func loadingState(_ title: String) -> some View {
        ProgressView(title)
            .font(AppFont.body(13))
            .foregroundStyle(Color.text2)
            .tint(Color.accent)
    }

    private func failureState(
        title: String,
        message: String,
        retry: @escaping () -> Void,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil
    ) -> some View {
        VStack(spacing: Spacing.md) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 30))
                .foregroundStyle(Color.error)
            Text(title)
                .font(AppFont.body(16, weight: .medium))
                .foregroundStyle(Color.text1)
            Text(message)
                .font(AppFont.body(12))
                .foregroundStyle(Color.text2)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            HStack(spacing: Spacing.sm) {
                Button("Retry", action: retry)
                    .buttonStyle(.borderedProminent)
                    .tint(Color.accentDim)
                if let secondaryTitle, let secondaryAction {
                    Button(secondaryTitle, action: secondaryAction)
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(Spacing.xl)
    }

    private func retryOriginal() {
        viewModel.loadOriginalIfNeeded(for: appState.selectedPhoto)
    }

    private func showEdited() {
        showOriginal = false
    }

    // MARK: - Zoomable Image

    private func zoomableImage(_ img: NSImage) -> some View {
        GeometryReader { geo in
            let size = geo.size
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .padding(32)
                .shadow(color: .black.opacity(0.35), radius: 16, y: 4)
                .shadow(color: .black.opacity(0.25), radius: 4, y: 1)
                .scaleEffect(zoomState.scale)
                .offset(zoomState.offset)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
                .gesture(panGesture(viewSize: size))
                .gesture(magnifyGesture(viewSize: size))
                .onTapGesture(count: 2) {
                    Motion.withAnimation(.easeInOut(duration: 0.25)) {
                        zoomState.toggleFitActual()
                    }
                }
                .contextMenu {
                    Button {
                        for id in appState.selectedItems { appState.rotateItem(id, clockwise: true) }
                    } label: {
                        Label("Rotate Right", systemImage: "rotate.right")
                    }
                    Button {
                        for id in appState.selectedItems { appState.rotateItem(id, clockwise: false) }
                    } label: {
                        Label("Rotate Left", systemImage: "rotate.left")
                    }
                }
                .onAppear {
                    updateFitScale(img: img, viewSize: size)
                }
                .onChange(of: geo.size) { _, newSize in
                    viewportSize = newSize
                    updateFitScale(img: img, viewSize: newSize)
                }
                .onChange(of: img.size.width) { _, _ in
                    updateFitScale(img: img, viewSize: size)
                }
                .onChange(of: img.size.height) { _, _ in
                    updateFitScale(img: img, viewSize: size)
                }
        }
    }

    // MARK: - Zoom Overlay

    @ViewBuilder
    private var zoomOverlay: some View {
        if !zoomState.isAtFit {
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    ZoomIndicator(
                        zoomState: zoomState,
                        onFit: {
                            Motion.withAnimation(.easeInOut(duration: 0.25)) {
                                zoomState.fitToWindow()
                            }
                        },
                        onToggle: {
                            Motion.withAnimation(.easeInOut(duration: 0.25)) {
                                zoomState.toggleFitActual()
                            }
                        }
                    )
                    .padding(12)
                }
            }
        }
    }

    // MARK: - Zoom Gestures

    private func magnifyGesture(viewSize: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let delta = value.magnification / magnifyBase
                zoomState.applyMagnification(delta, anchor: CGPoint(x: viewSize.width / 2, y: viewSize.height / 2), viewSize: viewSize)
                magnifyBase = value.magnification
            }
            .onEnded { _ in
                magnifyBase = 1.0
                zoomState.clampOffset(imageSize: fittedImageSize(), viewSize: viewSize)
            }
    }

    private func panGesture(viewSize: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                guard !zoomState.isAtFit else { return }
                if value.translation == .zero {
                    panStartOffset = zoomState.offset
                }
                zoomState.offset = CGSize(
                    width: panStartOffset.width + value.translation.width,
                    height: panStartOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                zoomState.clampOffset(imageSize: fittedImageSize(), viewSize: viewSize)
                panStartOffset = zoomState.offset
            }
    }

    private func updateFitScale(img: NSImage, viewSize: CGSize) {
        let padded = CGSize(width: max(1, viewSize.width - 64), height: max(1, viewSize.height - 64))
        zoomState.updateFitScale(imageSize: img.size, viewSize: padded)
        viewportSize = viewSize
    }

    private var displayedImage: NSImage? {
        showOriginal ? viewModel.originalImage : viewModel.previewImage
    }

    private func fittedImageSize() -> CGSize {
        guard let img = displayedImage else { return .zero }
        let padded = CGSize(width: max(1, viewportSize.width - 64), height: max(1, viewportSize.height - 64))
        let fitW = padded.width / img.size.width
        let fitH = padded.height / img.size.height
        let fit = min(fitW, fitH)
        return CGSize(width: img.size.width * fit, height: img.size.height * fit)
    }

    // MARK: - Scroll Wheel Monitor

    private func installScrollMonitor() {
        // Guard against duplicate registration if onAppear fires multiple times
        if scrollMonitor != nil { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard isHoveringViewport, displayedImage != nil else { return event }
            // Two-finger scroll pans a zoomed image; ⌘-scroll zooms (pinch is
            // the MagnifyGesture). At fit a plain scroll is left alone.
            switch CanvasScrollPolicy.action(
                modifiers: event.modifierFlags,
                deltaX: event.scrollingDeltaX,
                deltaY: event.scrollingDeltaY,
                isAtFit: zoomState.isAtFit
            ) {
            case .zoom(let factor):
                zoomState.zoom(by: factor, anchor: mouseLocationInViewport, viewSize: viewportSize)
                return nil
            case .pan(let delta):
                zoomState.pan(by: delta, imageSize: fittedImageSize(), viewSize: viewportSize)
                return nil
            case .ignore:
                return event
            }
        }
    }

    private func removeScrollMonitor() {
        if let monitor = scrollMonitor {
            NSEvent.removeMonitor(monitor)
            scrollMonitor = nil
        }
    }
}

// MARK: - View-menu zoom commands

/// Receives the View menu's zoom commands. Separate from `CanvasView.content`
/// to keep that already-long modifier chain type-checkable.
private struct ZoomCommandReceivers: ViewModifier {
    let zoomIn: () -> Void
    let zoomOut: () -> Void
    let fit: () -> Void
    let actualSize: () -> Void

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .framerZoomIn)) { _ in zoomIn() }
            .onReceive(NotificationCenter.default.publisher(for: .framerZoomOut)) { _ in zoomOut() }
            .onReceive(NotificationCenter.default.publisher(for: .framerZoomToFit)) { _ in fit() }
            .onReceive(NotificationCenter.default.publisher(for: .framerZoomActualSize)) { _ in actualSize() }
    }
}

// MARK: - Dropped URL collection

/// Gathers URLs resolved concurrently by `NSItemProvider` callbacks, keeping
/// drop order and remembering which ones hold a security-scoped access.
private final class DroppedURLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL?]
    private var scoped: [URL] = []

    init(count: Int) { urls = Array(repeating: nil, count: count) }

    func set(_ url: URL, didAccess: Bool, at index: Int) {
        lock.lock(); defer { lock.unlock() }
        urls[index] = url
        if didAccess { scoped.append(url) }
    }

    func resolved() -> (urls: [URL], failedCount: Int, scoped: [URL]) {
        lock.lock(); defer { lock.unlock() }
        let found = urls.compactMap { $0 }
        return (found, urls.count - found.count, scoped)
    }
}

// MARK: - Import banner

/// Transient, non-modal summary of the last import ("Added 12 · 3 RAW files skipped").
struct ImportNoticeBanner: View {
    let summary: PhotoImportSummary
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: Spacing.sm) {
            Image(systemName: summary.hasIssues ? "exclamationmark.triangle" : "checkmark.circle")
                .foregroundStyle(summary.hasIssues ? Color.accent : Color.success)
            Text(summary.message)
                .font(AppFont.body(11))
                .foregroundStyle(Color.text1)
                .lineLimit(2)
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.sm)
        .background(Color.surface2, in: Capsule())
        .overlay(Capsule().stroke(Color.borderActive, lineWidth: 1))
        .padding()
        .onTapGesture(perform: dismiss)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(summary.message)
        .accessibilityHint("Click to dismiss")
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Before/After Toggle

struct BeforeAfterToggle: View {
    @Binding var showOriginal: Bool

    var body: some View {
        HStack(spacing: 0) {
            toggleButton("Before", isActive: showOriginal) {
                showOriginal = true
            }
            toggleButton("After", isActive: !showOriginal) {
                showOriginal = false
            }
        }
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.07), lineWidth: 1))
        .help("Toggle Before/After (Space)")
    }

    private func toggleButton(_ label: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(AppFont.toggleLabel)
                .textCase(.uppercase)
                .foregroundStyle(isActive ? Color.text0 : Color.text3)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isActive ? Color.white.opacity(0.1) : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
