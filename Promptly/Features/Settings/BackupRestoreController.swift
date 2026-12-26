import Foundation
import Observation

@MainActor
@Observable
final class BackupRestoreController {
    struct Request: Identifiable, Equatable {
        let id: UUID
        let url: URL
    }

    enum State: Equatable {
        case idle
        case awaitingConfirmation(Request)
        case applying(Request)
        case failed(Request, message: String)
    }

    enum Outcome: Equatable {
        case ignored
        case staged
        case failed(String)
    }

    private(set) var state = State.idle {
        didSet {
            if case .failed = state { return }
            restoreError = nil
        }
    }
    // Retain the typed reason so changing the language can refresh it without a second restore.
    private var restoreError: DatabaseRestoreError?
    private let stageRestore: (URL) throws -> Void

    var failure: (request: Request, message: String)? {
        guard case let .failed(request, message) = state else { return nil }
        return (request, restoreError?.localizedDescription ?? message)
    }

    init(stageRestore: @escaping (URL) throws -> Void) {
        self.stageRestore = stageRestore
    }

    func select(_ url: URL) -> Request {
        let request = Request(id: UUID(), url: url)
        state = .awaitingConfirmation(request)
        return request
    }

    func cancel(_ request: Request) {
        switch state {
        case let .awaitingConfirmation(current), let .failed(current, _):
            if current == request { state = .idle }
        case .idle, .applying:
            break
        }
    }

    func confirm(_ request: Request) -> Outcome {
        guard case let .awaitingConfirmation(current) = state, current == request else { return .ignored }
        return apply(request)
    }

    func retry(_ request: Request) -> Outcome {
        guard case let .failed(current, _) = state, current == request else { return .ignored }
        return apply(request)
    }

    private func apply(_ request: Request) -> Outcome {
        state = .applying(request)
        do {
            try stageRestore(request.url)
            state = .idle
            return .staged
        } catch {
            restoreError = error as? DatabaseRestoreError
            let message = error.localizedDescription
            state = .failed(request, message: message)
            return .failed(message)
        }
    }
}
