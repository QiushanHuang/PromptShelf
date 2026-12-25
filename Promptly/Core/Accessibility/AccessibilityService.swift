import AppKit
import OSLog
import Security

protocol AccessibilityNotificationCenter: AnyObject {
    func addObserver(
        forName name: NSNotification.Name?,
        object obj: Any?,
        queue: OperationQueue?,
        using block: @Sendable @escaping (Notification) -> Void
    ) -> NSObjectProtocol
    func removeObserver(_ observer: Any)
}

extension NotificationCenter: AccessibilityNotificationCenter {}

private final class AccessibilityObservation {
    private let notificationCenter: any AccessibilityNotificationCenter
    private var token: NSObjectProtocol?

    init(notificationCenter: any AccessibilityNotificationCenter, token: NSObjectProtocol) {
        self.notificationCenter = notificationCenter
        self.token = token
    }

    func cancel() {
        guard let token else { return }
        notificationCenter.removeObserver(token)
        self.token = nil
    }

    deinit {
        cancel()
    }
}

/// Centralized service for managing accessibility permission required by global hotkeys and paste simulation.
@MainActor
final class AccessibilityService: ObservableObject {
    static let shared = AccessibilityService()

    @Published private(set) var hasPermission: Bool = false
    @Published private(set) var isMonitoring: Bool = false
    @Published private(set) var hasPromptedThisSession: Bool = false

    typealias DebuggerDetector = () -> Bool
    typealias EnvironmentValueProvider = (String) -> String?
    typealias AsyncSleep = @MainActor (UInt64) async -> Void

    struct DebugContext: Equatable, Sendable {
        let bundleIdentifier: String
        let appBundlePath: String
        let debuggerDetected: Bool
        let xcodeEnvironmentDetected: Bool
    }

    struct CodeSigningContext: Equatable, Sendable {
        let isAdHocSigned: Bool
        let signingIdentifier: String?
        let teamIdentifier: String?
    }

    /// Whether the current process is being run under a debugger (e.g. Xcode),
    /// or has clear signs of being launched from Xcode.
    nonisolated var isRunningUnderDebugger: Bool {
        debuggerDetector() || xcodeEnvironmentDetected
    }

    /// The path of the running app bundle (useful for verifying Accessibility list entries).
    nonisolated var appBundlePath: String { Bundle.main.bundleURL.path }

    nonisolated var debugContext: DebugContext {
        DebugContext(
            bundleIdentifier: Bundle.main.bundleIdentifier ?? "unknown.bundle.id",
            appBundlePath: appBundlePath,
            debuggerDetected: debuggerDetector(),
            xcodeEnvironmentDetected: xcodeEnvironmentDetected
        )
    }

    nonisolated var codeSigningContext: CodeSigningContext? {
        Self.codeSigningContext(for: Bundle.main.bundleURL)
    }

    private let logger = Logger(subsystem: "Promptly", category: "AccessibilityService")
    private let isProcessTrustedProvider: () -> Bool
    private let requestProcessTrustedProvider: (CFDictionary) -> Bool
    nonisolated private let debuggerDetector: DebuggerDetector
    nonisolated private let environmentValueProvider: EnvironmentValueProvider
    private let notificationCenter: any AccessibilityNotificationCenter
    private let sleep: AsyncSleep
    private var recheckTask: Task<Void, Never>?
    private var appDidBecomeActiveObservation: AccessibilityObservation?

    init(
        isProcessTrustedProvider: @escaping () -> Bool = { AXIsProcessTrusted() },
        requestProcessTrustedProvider: @escaping (CFDictionary) -> Bool = { options in
            AXIsProcessTrustedWithOptions(options)
        },
        debuggerDetector: @escaping DebuggerDetector = AccessibilityService.defaultDebuggerDetector,
        environmentValueProvider: @escaping EnvironmentValueProvider = { key in
            ProcessInfo.processInfo.environment[key]
        },
        notificationCenter: any AccessibilityNotificationCenter = NotificationCenter.default,
        sleep: @escaping AsyncSleep = { delay in try? await Task.sleep(nanoseconds: delay) }
    ) {
        self.isProcessTrustedProvider = isProcessTrustedProvider
        self.requestProcessTrustedProvider = requestProcessTrustedProvider
        self.debuggerDetector = debuggerDetector
        self.environmentValueProvider = environmentValueProvider
        self.notificationCenter = notificationCenter
        self.sleep = sleep
        hasPermission = isProcessTrustedProvider()
    }

    // MARK: - Permission Checking

    /// Checks current accessibility permission status without triggering any system prompt.
    /// - Returns: `true` if accessibility permission is granted.
    @discardableResult
    func checkPermission() -> Bool {
        hasPermission = isProcessTrustedProvider()
        return hasPermission
    }

    /// Requests accessibility permission if not already granted.
    /// - Parameter showPrompt: If `true`, asks macOS to show the system permission dialog once per app session.
    /// - Returns: Current permission status after the request.
    @discardableResult
    func requestPermissionIfNeeded(showPrompt: Bool = true) -> Bool {
        hasPermission = isProcessTrustedProvider()
        if hasPermission { return true }

        if showPrompt && !hasPromptedThisSession {
            hasPromptedThisSession = true
            logger.info("Requesting accessibility permission via system dialog")
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
            _ = requestProcessTrustedProvider(options)
        } else if showPrompt && !hasPermission {
            logger.info("Accessibility prompt already shown this session; skipping repeat prompt")
        }

        hasPermission = isProcessTrustedProvider()

        if !hasPermission {
            scheduleDelayedRechecks()
        }

        return hasPermission
    }

    /// Forces an immediate permission check followed by staggered rechecks.
    func refreshPermission() {
        checkPermission()
        if !hasPermission {
            scheduleDelayedRechecks()
        }
    }

    // MARK: - System Settings

    /// Opens System Settings directly to the Accessibility Privacy pane and schedules re-checks.
    func openAccessibilitySettings() {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        guard let url = URL(string: urlString) else {
            logger.error("Failed to create Accessibility settings URL")
            return
        }
        NSWorkspace.shared.open(url)
        logger.info("Opened Accessibility settings pane")
        scheduleDelayedRechecks()
    }

    // MARK: - Relaunch

    /// Relaunches the app by spawning a new process and terminating the current one.
    func relaunchApp() {
        guard let bundleURL = Bundle.main.bundleURL as URL? else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: - Monitoring

    /// Checks immediately and observes app activation while Settings is visible.
    func startMonitoring() {
        checkPermission()
        guard !isMonitoring else { return }
        isMonitoring = true
        logger.debug("Started accessibility permission monitoring")

        let token = notificationCenter.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkPermission()
            }
        }
        appDidBecomeActiveObservation = AccessibilityObservation(
            notificationCenter: notificationCenter,
            token: token
        )

    }

    /// Stops activation observation and any bounded delayed checks.
    func stopMonitoring() {
        recheckTask?.cancel()
        recheckTask = nil
        appDidBecomeActiveObservation?.cancel()
        appDidBecomeActiveObservation = nil
        isMonitoring = false
        logger.debug("Stopped accessibility permission monitoring")
    }

    // MARK: - Private

    /// TCC permission updates can lag; re-check a few times after the user interacts with System Settings.
    private func scheduleDelayedRechecks() {
        recheckTask?.cancel()
        let sleep = sleep
        recheckTask = Task { [weak self] in
            for delay in [500_000_000, 1_000_000_000, 2_000_000_000] as [UInt64] {
                await sleep(delay)
                guard !Task.isCancelled else { return }
                guard let self else { return }
                if self.checkPermission() {
                    self.logger.info("Accessibility permission detected after delayed re-check")
                    return
                }
            }
        }
    }

    nonisolated private var xcodeEnvironmentDetected: Bool {
        let keys = [
            "XCODE_SESSION_ID",
            "LLVM_PROFILE_FILE",
            "__XCODE_BUILT_PRODUCTS_DIR_PATHS"
        ]
        return keys.contains { environmentValueProvider($0) != nil }
    }

    nonisolated private static func defaultDebuggerDetector() -> Bool {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        let result = sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0)
        guard result == 0 else { return false }
        return (info.kp_proc.p_flag & P_TRACED) != 0
    }

    nonisolated private static func codeSigningContext(for bundleURL: URL) -> CodeSigningContext? {
        var staticCode: SecStaticCode?
        let createStatus = SecStaticCodeCreateWithPath(bundleURL as CFURL, SecCSFlags(), &staticCode)
        guard createStatus == errSecSuccess, let staticCode else { return nil }

        var info: CFDictionary?
        let infoStatus = SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &info
        )
        guard infoStatus == errSecSuccess, let info = info as? [CFString: Any] else { return nil }

        let signingIdentifier = info[kSecCodeInfoIdentifier] as? String
        let teamIdentifier = info[kSecCodeInfoTeamIdentifier] as? String

        let hasCertificates: Bool = {
            guard let certificates = info[kSecCodeInfoCertificates] as? [Any] else { return false }
            return !certificates.isEmpty
        }()

        let isAdHocSigned = teamIdentifier == nil && !hasCertificates

        return CodeSigningContext(
            isAdHocSigned: isAdHocSigned,
            signingIdentifier: signingIdentifier,
            teamIdentifier: teamIdentifier
        )
    }
}
