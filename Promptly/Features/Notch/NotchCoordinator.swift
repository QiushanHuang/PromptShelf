import Foundation

@MainActor
protocol NotchEntryPresenting: AnyObject {
    func show(onActivate: @escaping () -> Void)
    func hide()
    func configurationChanged()
}

extension NotchEntryPresenting {
    func configurationChanged() { }
}

/// Owns the optional entry, not a second prompt library or launcher.
@MainActor
final class NotchCoordinator {
    private let presenter: any NotchEntryPresenting
    private let onActivate: () -> Void
    private var isRunning = false
    private var isEnabled = true
    private var isPresented = false
    private var generation = 0

    convenience init(onActivate: @escaping () -> Void) {
        self.init(onActivate: onActivate, presenter: NotchShelfPresenter())
    }

    init(onActivate: @escaping () -> Void, presenter: any NotchEntryPresenting) {
        self.presenter = presenter
        self.onActivate = onActivate
    }

    func start() {
        isRunning = true
        reconcile()
    }

    func stop() {
        isRunning = false
        reconcile()
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        reconcile()
    }

    func configurationChanged() { presenter.configurationChanged() }

    private func reconcile() {
        let shouldPresent = isRunning && isEnabled
        guard shouldPresent != isPresented else { return }
        isPresented = shouldPresent
        generation += 1
        if shouldPresent {
            let currentGeneration = generation
            presenter.show { [weak self] in
                guard let self, self.isPresented, self.generation == currentGeneration else { return }
                self.onActivate()
            }
        } else {
            presenter.hide()
        }
    }
}
