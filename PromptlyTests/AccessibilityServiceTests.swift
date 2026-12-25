import XCTest
@testable import Promptly

@MainActor
final class AccessibilityServiceTests: XCTestCase {
    private var sut: AccessibilityService?
    private var trustState = false
    private var requestCallCount = 0
    private var debuggerDetected = false
    private var xcodeSessionId: String?
    private var trustCheckCount = 0
    private var scheduledDelays: [UInt64] = []
    private let center = NotificationCenter()

    override func setUp() async throws {
        trustState = false
        requestCallCount = 0
        debuggerDetected = false
        xcodeSessionId = nil
        sut = AccessibilityService(
            isProcessTrustedProvider: { [weak self] in
                self?.trustCheckCount += 1
                return self?.trustState ?? false
            },
            requestProcessTrustedProvider: { [weak self] _ in
                guard let self else { return false }
                self.requestCallCount += 1
                return self.trustState
            },
            debuggerDetector: { [weak self] in
                self?.debuggerDetected ?? false
            },
            environmentValueProvider: { [weak self] key in
                guard let self else { return nil }
                if key == "XCODE_SESSION_ID" { return self.xcodeSessionId }
                return nil
            },
            notificationCenter: center,
            sleep: { [weak self] delay in self?.scheduledDelays.append(delay) }
        )
    }

    override func tearDown() async throws {
        sut?.stopMonitoring()
        trustState = false
        requestCallCount = 0
        sut = nil
    }

    // MARK: - checkPermission Tests

    func test_checkPermission_returnsBoolean() throws {
        let service = try XCTUnwrap(sut)

        let result = service.checkPermission()

        XCTAssertEqual(result, service.hasPermission)
    }

    func test_hasPermission_matchesCheckResult() throws {
        let service = try XCTUnwrap(sut)

        let checkResult = service.checkPermission()

        XCTAssertEqual(service.hasPermission, checkResult)
    }

    func test_checkPermission_doesNotInvokeRequestProvider() throws {
        let service = try XCTUnwrap(sut)

        _ = service.checkPermission()
        _ = service.checkPermission()

        XCTAssertEqual(requestCallCount, 0, "checkPermission must never invoke the request provider")
    }

    func test_checkPermission_updatesWhenTrustStateChanges() throws {
        let service = try XCTUnwrap(sut)

        XCTAssertFalse(service.checkPermission())

        trustState = true
        XCTAssertTrue(service.checkPermission())
        XCTAssertTrue(service.hasPermission)
    }

    // MARK: - requestPermissionIfNeeded Tests

    func test_requestPermissionIfNeeded_withoutPrompt_doesNotCrash() throws {
        let service = try XCTUnwrap(sut)

        let result = service.requestPermissionIfNeeded(showPrompt: false)

        XCTAssertEqual(result, service.hasPermission)
    }

    func test_hasPromptedThisSession_initiallyFalse() throws {
        let service = try XCTUnwrap(sut)

        XCTAssertFalse(service.hasPromptedThisSession)
    }

    func test_requestPermissionIfNeeded_setsHasPromptedThisSession_whenShowPromptTrue() throws {
        let service = try XCTUnwrap(sut)

        _ = service.requestPermissionIfNeeded(showPrompt: true)

        XCTAssertTrue(service.hasPromptedThisSession)
    }

    func test_requestPermissionIfNeeded_doesNotPromptTwice() throws {
        let service = try XCTUnwrap(sut)

        _ = service.requestPermissionIfNeeded(showPrompt: true)
        XCTAssertTrue(service.hasPromptedThisSession)
        XCTAssertEqual(requestCallCount, 1)

        _ = service.requestPermissionIfNeeded(showPrompt: true)

        XCTAssertEqual(requestCallCount, 1)
    }

    func test_requestPermissionIfNeeded_skipsPromptWhenAlreadyGranted() throws {
        let service = try XCTUnwrap(sut)
        trustState = true

        let result = service.requestPermissionIfNeeded(showPrompt: true)

        XCTAssertTrue(result)
        XCTAssertEqual(requestCallCount, 0, "Should not invoke request provider when already trusted")
        XCTAssertFalse(service.hasPromptedThisSession)
    }

    func test_requestPermissionIfNeeded_invokesRequestProviderExactlyOnce() throws {
        let service = try XCTUnwrap(sut)

        _ = service.requestPermissionIfNeeded(showPrompt: true)

        XCTAssertEqual(requestCallCount, 1)
    }

    // MARK: - Monitoring Tests

    func test_startMonitoring_setsIsMonitoring() throws {
        let service = try XCTUnwrap(sut)

        service.startMonitoring()

        XCTAssertTrue(service.isMonitoring)

        service.stopMonitoring()
    }

    func test_stopMonitoring_clearsIsMonitoring() throws {
        let service = try XCTUnwrap(sut)
        service.startMonitoring()
        XCTAssertTrue(service.isMonitoring)

        service.stopMonitoring()

        XCTAssertFalse(service.isMonitoring)
    }

    func test_deallocation_removesApplicationActivationObserver() {
        let center = NotificationCenterMock()
        var service: AccessibilityService? = AccessibilityService(
            isProcessTrustedProvider: { true },
            notificationCenter: center
        )
        service?.startMonitoring()

        service = nil

        XCTAssertEqual(center.removeObserverCallCount, 1)
    }

    func test_stopMonitoring_cancelsBoundedRechecksBeforeTheyPublish() async {
        let sleep = ControlledSleep()
        var trustState = false
        var checkCount = 0
        let service = AccessibilityService(
            isProcessTrustedProvider: { checkCount += 1; return trustState },
            notificationCenter: NotificationCenter(),
            sleep: sleep.sleep
        )
        service.refreshPermission()
        await sleep.waitUntilStarted()
        let baseline = checkCount

        service.stopMonitoring()
        trustState = true
        sleep.resume()
        await Task.yield()

        XCTAssertEqual(checkCount, baseline)
        XCTAssertFalse(service.hasPermission)
    }

    func test_startMonitoring_checksPermissionImmediately() throws {
        let service = try XCTUnwrap(sut)
        trustState = true

        service.startMonitoring()

        XCTAssertTrue(service.hasPermission)

        service.stopMonitoring()
    }

    func test_startMonitoring_idempotent() throws {
        let service = try XCTUnwrap(sut)

        service.startMonitoring()
        service.startMonitoring()

        XCTAssertTrue(service.isMonitoring)

        service.stopMonitoring()
    }

    func test_startMonitoring_doesNotSchedulePerpetualPolling() throws {
        let service = try XCTUnwrap(sut)

        service.startMonitoring()

        XCTAssertTrue(scheduledDelays.isEmpty)
    }

    func test_applicationActivation_checksPermission_withoutDuplicateObservers() async throws {
        let service = try XCTUnwrap(sut)
        service.startMonitoring()
        service.startMonitoring()
        let baseline = trustCheckCount
        trustState = true

        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await Task.yield()

        XCTAssertEqual(trustCheckCount, baseline + 1)
        XCTAssertTrue(service.hasPermission)
    }

    // MARK: - Refresh Permission Tests

    func test_refreshPermission_updatesImmediately() throws {
        let service = try XCTUnwrap(sut)
        trustState = true

        service.refreshPermission()

        XCTAssertTrue(service.hasPermission)
    }

    func test_refreshPermission_schedulesBoundedRechecks_whenNotGranted() async throws {
        let service = try XCTUnwrap(sut)

        service.refreshPermission()
        XCTAssertFalse(service.hasPermission)

        await Task.yield()
        await Task.yield()

        XCTAssertEqual(scheduledDelays, [500_000_000, 1_000_000_000, 2_000_000_000])
    }

    // MARK: - Debug Properties Tests

    func test_appBundlePath_isNotEmpty() throws {
        let service = try XCTUnwrap(sut)
        XCTAssertFalse(service.appBundlePath.isEmpty)
    }

    func test_isRunningUnderDebugger_reflectsDebuggerDetector_changesOverTime() throws {
        let service = try XCTUnwrap(sut)
        XCTAssertFalse(service.isRunningUnderDebugger)

        debuggerDetected = true
        XCTAssertTrue(service.isRunningUnderDebugger)
    }

    func test_isRunningUnderDebugger_trueWhenXcodeEnvironmentPresent() throws {
        let service = try XCTUnwrap(sut)
        XCTAssertFalse(service.isRunningUnderDebugger)

        xcodeSessionId = "some-session"
        XCTAssertTrue(service.isRunningUnderDebugger)
    }

    // MARK: - Delayed Recheck Tests

    func test_requestPermissionIfNeeded_schedulesBoundedDelayedRechecks_whenNotGranted() async throws {
        let service = try XCTUnwrap(sut)

        _ = service.requestPermissionIfNeeded(showPrompt: true)
        XCTAssertFalse(service.hasPermission)

        await Task.yield()
        await Task.yield()

        XCTAssertEqual(scheduledDelays, [500_000_000, 1_000_000_000, 2_000_000_000])
    }
}

private final class NotificationCenterMock: AccessibilityNotificationCenter, @unchecked Sendable {
    private let lock = NSLock()
    private var observer: NSObjectProtocol?
    private var storedRemoveObserverCallCount = 0

    var removeObserverCallCount: Int {
        lock.withLock { storedRemoveObserverCallCount }
    }

    func addObserver(
        forName name: NSNotification.Name?,
        object obj: Any?,
        queue: OperationQueue?,
        using block: @Sendable @escaping (Notification) -> Void
    ) -> NSObjectProtocol {
        let token = NSObject()
        lock.withLock { observer = token }
        return token
    }

    func removeObserver(_ observer: Any) {
        lock.withLock {
            storedRemoveObserverCallCount += 1
            self.observer = nil
        }
    }
}

@MainActor
private final class ControlledSleep {
    private var continuation: CheckedContinuation<Void, Never>?
    private var startedContinuation: CheckedContinuation<Void, Never>?

    func sleep(_ delay: UInt64) async {
        _ = delay
        startedContinuation?.resume()
        startedContinuation = nil
        await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilStarted() async {
        guard continuation == nil else { return }
        await withCheckedContinuation { startedContinuation = $0 }
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
}
