import Foundation
import ServiceManagement
import SleepHelperCore

protocol LidSleepControlling: Sendable {
    func setDisabled(_ disabled: Bool, until deadline: Date?) -> String?
    func restoreLegacySetting() -> String?
    func observeLeaseLoss(_ handler: @escaping @Sendable () -> Void) -> UUID?
    func removeLeaseObserver(_ id: UUID)
}

extension LidSleepControlling {
    func observeLeaseLoss(_ handler: @escaping @Sendable () -> Void) -> UUID? { nil }
    func removeLeaseObserver(_ id: UUID) {}
}

protocol ChargeLimitRequesting: Sendable {
    /// 50...99 sets the macOS charge limit; 100 releases it.
    func setChargeLimit(_ percent: Int) -> ChargeLimitRequestResult
}

enum ChargeLimitRequestResult: Equatable, Sendable {
    case success(ChargeLimitOutcome)
    case failure(String)
}

enum HelperUpdateOutcome: Equatable, Sendable {
    /// The installed helper already matches this app, or is newer than it.
    case notNeeded
    case updated
    case failed(String)
}

/// The one privileged helper serves both features; only the wording differs.
enum HelperFeature: Sendable {
    case keepAwake
    case chargeLimit

    var approvalMessage: String {
        switch self {
        case .keepAwake: return SleepHelperClient.approvalMessage
        case .chargeLimit: return SleepHelperClient.chargeLimitApprovalMessage
        }
    }
    var unsignedMessage: String {
        switch self {
        case .keepAwake: return "Keep Awake authorization requires the signed Mac Switch app. Install the latest release in Applications."
        case .chargeLimit: return "Charge Limit requires the signed Mac Switch app. Install the latest release in Applications."
        }
    }
    func installFailure(_ detail: String) -> String {
        switch self {
        case .keepAwake: return "Could not set up Keep Awake access: \(detail)"
        case .chargeLimit: return "Could not set up Charge Limit access: \(detail)"
        }
    }
    var identityMessage: String {
        switch self {
        case .keepAwake: return "Could not verify the Keep Awake helper identity."
        case .chargeLimit: return "Could not verify the Charge Limit helper identity."
        }
    }
    var unavailableMessage: String {
        switch self {
        case .keepAwake: return "Keep Awake helper is unavailable."
        case .chargeLimit: return "Charge Limit helper is unavailable."
        }
    }
    func requestFailure(_ detail: String) -> String {
        switch self {
        case .keepAwake: return "Keep Awake helper could not complete the request: \(detail)"
        case .chargeLimit: return "Charge Limit helper could not complete the request: \(detail)"
        }
    }
    var timeoutMessage: String {
        switch self {
        case .keepAwake: return "Keep Awake helper timed out. Retry the operation."
        case .chargeLimit: return "Charge Limit helper timed out. Retry the operation."
        }
    }
    /// A charge limit request waits on macOS, which can be slow right after boot.
    var timeout: TimeInterval { self == .chargeLimit ? 25 : 15 }
}

final class SleepHelperClient: LidSleepControlling, ChargeLimitRequesting, @unchecked Sendable {
    static let shared = SleepHelperClient()
    static let approvalMessage = "Keep Awake needs one-time authorization. Open Keep Awake settings and choose Authorize."
    static let chargeLimitApprovalMessage = "Charge Limit needs one-time authorization. Open Charge Limit settings and choose Authorize."
    private let queue = DispatchQueue(label: "com.maxyu.macswitch.sleep-client")
    private var connection: NSXPCConnection?
    private var connectionGeneration: UUID?
    private let stateLock = NSLock()
    private var liveGeneration: UUID?
    private var observers: [UUID: @Sendable () -> Void] = [:]
    private let connectionFactory: (@Sendable () -> NSXPCConnection)?
    private let serviceValidation: (@Sendable () -> String?)?

    init(connectionFactory: (@Sendable () -> NSXPCConnection)? = nil, serviceValidation: (@Sendable () -> String?)? = nil) {
        self.connectionFactory = connectionFactory
        self.serviceValidation = serviceValidation
    }

    func observeLeaseLoss(_ handler: @escaping @Sendable () -> Void) -> UUID? {
        let id = UUID()
        stateLock.withLock { observers[id] = handler }
        return id
    }
    func removeLeaseObserver(_ id: UUID) { _ = stateLock.withLock { observers.removeValue(forKey: id) } }

    private func connectionLost(_ id: UUID) {
        let callbacks = stateLock.withLock { () -> [@Sendable () -> Void] in
            guard liveGeneration == id else { return [] }
            liveGeneration = nil
            return Array(observers.values)
        }
        callbacks.forEach { $0() }
        queue.async { [weak self] in
            guard let self, self.connectionGeneration == id else { return }
            self.connection?.invalidate()
            self.connection = nil
            self.connectionGeneration = nil
        }
    }
    private func discardConnection() {
        if let id = connectionGeneration { connectionLost(id) }
        connection?.invalidate()
        connection = nil
        connectionGeneration = nil
    }
    /// Whether the helper is installed in the system. Cheap: two file checks, no connection.
    var isReady: Bool { PrivilegedHelperInstaller.isInstalled }

    private var bundledHelper: URL {
        Bundle.main.bundleURL.appendingPathComponent(SleepHelperIdentity.bundledExecutableRelativePath)
    }

    /// Returns the team only for the signed release app, the one build the helper accepts.
    private var signedTeam: String? {
        guard Bundle.main.bundleIdentifier == SleepHelperIdentity.appIdentifier else { return nil }
        return SleepHelperIdentity.ownTeam()
    }

    /// Installs the helper behind one administrator password prompt. Blocks until the user
    /// answers; must not be called while holding up the main thread.
    func install(for feature: HelperFeature, prompt: String) -> HelperInstallResult {
        if let serviceValidation {
            return serviceValidation().map { .failed($0) } ?? .installed
        }
        guard let team = signedTeam else { return .failed(feature.unsignedMessage) }
        let result = PrivilegedHelperInstaller.install(bundledHelper: bundledHelper, team: team, prompt: prompt)
        queue.sync { discardConnection() }
        if case .failed(let detail) = result, detail != PrivilegedHelperInstaller.disabledInSettingsMessage {
            return .failed(feature.installFailure(detail))
        }
        return result
    }

    private func prepare(feature: HelperFeature = .keepAwake) -> String? {
        if let serviceValidation { return serviceValidation() }
        guard signedTeam != nil else { return feature.unsignedMessage }
        guard isReady else { return feature.approvalMessage }
        return nil
    }

    func setDisabled(_ disabled: Bool, until deadline: Date?) -> String? {
        queue.sync {
            if let error = prepare() { discardConnection(); return error }
            return request { $0.setLidSleepDisabled(disabled, until: deadline, reply: $1) }
        }
    }

    func restoreLegacySetting() -> String? {
        queue.sync {
            if let error = prepare() { discardConnection(); return error }
            return request { $0.restoreLegacySleepSetting(reply: $1) }
        }
    }

    /// Removes the helper from the system, behind the administrator password: it is a system
    /// component, so another account on the Mac must not be able to take it away. The macOS
    /// charge limit itself is left as it is. Nil when removed or when the dialog was closed.
    func uninstall(prompt: String) -> String? {
        if let serviceValidation { return serviceValidation() }
        queue.sync { discardConnection() }
        return PrivilegedHelperInstaller.uninstall(prompt: prompt)
    }

    /// After an app update, hands the bundled helper to the installed one, which checks it and
    /// replaces itself. No password: the installed helper already runs as root. A failure is
    /// returned so the app can offer the password install instead of keeping a stale helper.
    @discardableResult
    func updateInstalledHelperIfNeeded() -> HelperUpdateOutcome {
        guard serviceValidation == nil, signedTeam != nil, isReady,
              let installed = FileManager.default.contents(atPath: SleepHelperIdentity.installedExecutablePath),
              let bundled = FileManager.default.contents(atPath: bundledHelper.path),
              installed != bundled else { return .notNeeded }
        let path = bundledHelper.path
        let reply: (transport: String?, error: String?, replaced: Bool) = queue.sync {
            let result = SleepHelperReply()
            let transport = send(.keepAwake, result: result) { proxy in
                proxy.updateHelper(fromBundledExecutable: path) { replaced, error in
                    result.finish(error, status: replaced ? 1 : 0)
                }
            }
            // The helper restarts into the new build; the next request connects to it.
            discardConnection()
            return (transport, result.error, result.status == 1)
        }
        return Self.updateOutcome(
            transportError: reply.transport,
            helperError: reply.error,
            replaced: reply.replaced,
            installedMatchesBundled: FileManager.default.contents(atPath: SleepHelperIdentity.installedExecutablePath) == bundled
        )
    }

    static func updateOutcome(transportError: String?, helperError: String?, replaced: Bool, installedMatchesBundled: Bool) -> HelperUpdateOutcome {
        // The installed file is the evidence. The helper restarts right after replying, so a
        // reply that got lost on the way does not mean the update failed.
        if installedMatchesBundled { return .updated }
        if let transportError { return .failed(transportError) }
        if let helperError {
            // An app older than the installed helper is not a fault: the newer helper stays.
            return helperError == HelperMaintenanceFailure.older.message ? .notNeeded : .failed(helperError)
        }
        return replaced ? .failed("The helper was not replaced.") : .notNeeded
    }

    /// 1.1.21 to 1.1.25 registered the helper through SMAppService, which needed approval in
    /// System Settings. That registration is removed now that the helper is installed directly.
    func removeLegacyRegistration() {
        guard serviceValidation == nil, signedTeam != nil else { return }
        let legacy = SMAppService.daemon(plistName: SleepHelperIdentity.legacyPlistName)
        switch legacy.status {
        case .enabled, .requiresApproval: try? legacy.unregister()
        default: break
        }
    }

    func setChargeLimit(_ percent: Int) -> ChargeLimitRequestResult {
        queue.sync {
            // Checked here as well as in the helper, so an out-of-range number never leaves the app.
            guard ChargeLimitPolicy.isValid(percent) else { return .failure(ChargeLimitFailure.invalidLimit.message) }
            if let error = prepare(feature: .chargeLimit) { return .failure(error) }
            let result = SleepHelperReply()
            if let error = send(.chargeLimit, result: result, { proxy in
                proxy.setChargeLimit(percent) { status, error in result.finish(error, status: status) }
            }) {
                return .failure(error)
            }
            if let error = result.error { return .failure(error) }
            return .success(result.status.flatMap(ChargeLimitOutcome.init(rawValue:)) ?? .pending)
        }
    }

    private func request(_ operation: (any SleepHelperProtocol, @escaping (String?) -> Void) -> Void) -> String? {
        let result = SleepHelperReply()
        let transportError = send(.keepAwake, result: result) { proxy in
            operation(proxy) { error in result.finish(error) }
        }
        let error = transportError ?? result.error
        if error != nil {
            // Releasing a connection also releases its lease, even after an uncertain reply.
            discardConnection()
        }
        return error
    }

    /// Returns a message only when the request did not reach the helper or was not answered.
    private func send(_ feature: HelperFeature, result: SleepHelperReply, _ operation: (any SleepHelperProtocol) -> Void) -> String? {
        if connectionGeneration != stateLock.withLock({ liveGeneration }) { discardConnection() }
        if connection == nil {
            let newConnection: NSXPCConnection
            if let connectionFactory {
                newConnection = connectionFactory()
            } else {
                guard let team = SleepHelperIdentity.ownTeam(),
                      let requirement = SleepHelperIdentity.requirement(identifier: SleepHelperIdentity.serviceIdentifier, team: team) else {
                    return feature.identityMessage
                }
                newConnection = NSXPCConnection(machServiceName: SleepHelperIdentity.machServiceName, options: .privileged)
                newConnection.setCodeSigningRequirement(requirement)
            }
            let generation = UUID()
            connectionGeneration = generation
            stateLock.withLock { liveGeneration = generation }
            newConnection.remoteObjectInterface = NSXPCInterface(with: SleepHelperProtocol.self)
            newConnection.interruptionHandler = { [weak self] in self?.connectionLost(generation) }
            newConnection.invalidationHandler = { [weak self] in self?.connectionLost(generation) }
            newConnection.resume()
            connection = newConnection
        }
        guard let connection else { return feature.unavailableMessage }
        let transport = SleepHelperReply()
        guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
            transport.finish(feature.requestFailure(error.localizedDescription))
            result.finish(nil)
        }) as? any SleepHelperProtocol else { return feature.unavailableMessage }
        operation(proxy)
        if result.semaphore.wait(timeout: .now() + feature.timeout) != .success {
            return feature.timeoutMessage
        }
        return transport.error
    }
}

private final class SleepHelperReply: @unchecked Sendable {
    let semaphore = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var finished = false
    private var storedError: String?
    private var storedStatus: Int?
    var error: String? { lock.withLock { storedError } }
    var status: Int? { lock.withLock { storedStatus } }
    func finish(_ error: String?, status: Int? = nil) {
        lock.withLock {
            guard !finished else { return }
            storedError = error
            storedStatus = status
            finished = true
            semaphore.signal()
        }
    }
}
