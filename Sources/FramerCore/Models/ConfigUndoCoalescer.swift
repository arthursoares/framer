import Foundation

/// Coalescing undo for `ProcessingConfig` edits.
///
/// Hook `onChange(of: appState.currentConfig)` at the platform root and feed
/// every mutation through `configChanged`. One undo entry is registered per
/// *editing burst* — a slider drag emits dozens of changes per second, but
/// ⌘Z should restore the value before the drag, not replay it tick by tick.
/// A burst ends after 300 ms without changes.
///
/// This replaces per-control `registerUndo` plumbing: with the single hook,
/// every control (sliders, pickers, color wells, layer add/move/delete,
/// preset application) is undoable through one mechanism.
@MainActor
public final class ConfigUndoCoalescer {
    private var burstActive = false
    private var burstTask: Task<Void, Never>?
    /// Set just before an undo/redo restore mutates the config so the
    /// resulting `onChange` notification isn't recorded as a fresh edit.
    private var expectedRestore: ProcessingConfig?

    public init() {}

    /// Feed every observed config change here.
    /// - Parameters:
    ///   - actionName: the Edit-menu title for the undo step ("Undo Apply
    ///     Preset"). Callers that know what the edit was pass it; otherwise
    ///     it is derived from the change (`actionName(from:to:)`).
    ///   - current: reads the live config (used at undo time to build redo).
    ///   - restore: writes the config back (the undo/redo action).
    public func configChanged(
        from old: ProcessingConfig,
        to new: ProcessingConfig,
        undoManager: UndoManager?,
        actionName: String? = nil,
        current: @escaping @MainActor () -> ProcessingConfig,
        restore: @escaping @MainActor (ProcessingConfig) -> Void
    ) {
        if let expected = expectedRestore, expected == new {
            expectedRestore = nil
            return
        }
        guard old != new, let undoManager else { return }

        if !burstActive {
            burstActive = true
            register(
                baseline: old,
                actionName: actionName ?? Self.actionName(from: old, to: new),
                undoManager: undoManager,
                current: current,
                restore: restore
            )
        }
        burstTask?.cancel()
        burstTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.burstActive = false
        }
    }

    /// Menu title for an undo entry, so Edit shows "Undo Delete Layer" rather
    /// than a generic "Undo Edit". Layer structure changes are recognised by
    /// layer-id sets/order; everything else stays "Edit".
    public static func actionName(from old: ProcessingConfig, to new: ProcessingConfig) -> String {
        let oldIDs = (old.layers ?? []).map(\.id)
        let newIDs = (new.layers ?? []).map(\.id)
        guard oldIDs != newIDs else { return "Edit" }
        let oldSet = Set(oldIDs), newSet = Set(newIDs)
        if newIDs.count == oldIDs.count + 1, oldSet.isSubset(of: newSet) { return "Add Layer" }
        if newIDs.count == oldIDs.count - 1, newSet.isSubset(of: oldSet) { return "Delete Layer" }
        if oldSet == newSet, newIDs.count == oldIDs.count { return "Reorder Layers" }
        return "Edit"
    }

    private func register(
        baseline: ProcessingConfig,
        actionName: String,
        undoManager: UndoManager,
        current: @escaping @MainActor () -> ProcessingConfig,
        restore: @escaping @MainActor (ProcessingConfig) -> Void
    ) {
        undoManager.registerUndo(withTarget: self) { [weak undoManager] coalescer in
            MainActor.assumeIsolated {
                // Registering while an undo executes lands the entry on the
                // redo stack — this is what makes redo work.
                if let undoManager {
                    coalescer.register(
                        baseline: current(),
                        actionName: actionName,
                        undoManager: undoManager,
                        current: current,
                        restore: restore
                    )
                }
                coalescer.burstTask?.cancel()
                coalescer.burstActive = false
                coalescer.expectedRestore = baseline
                restore(baseline)
            }
        }
        undoManager.setActionName(actionName)
    }
}
