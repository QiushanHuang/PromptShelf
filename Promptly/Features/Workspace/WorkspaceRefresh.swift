import Foundation

/// Merge invalidations across one run-loop turn. While the workspace is
/// hidden, keep only an invalidation bit. Draft writes are independent.
@MainActor
final class WorkspaceRefresh {
    private var isVisible = false
    private var connected = false
    private var pending = false
    private var scheduled = false
    private let deliver: () -> Void

    init(deliver: @escaping () -> Void) {
        self.deliver = deliver
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        scheduleIfNeeded()
    }

    func willRead() {
        connected = true
        pending = false
    }

    func reset() {
        connected = false
        pending = false
    }

    func invalidate() {
        pending = true
        scheduleIfNeeded()
    }

    private func scheduleIfNeeded() {
        guard connected, isVisible, pending, !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scheduled = false
            guard self.connected, self.isVisible, self.pending else { return }
            self.pending = false
            self.deliver()
        }
    }
}
