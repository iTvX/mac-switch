import Darwin
import Foundation

/// The root-side work behind updating the installed helper. Fixed paths only; the one value
/// a client supplies is the location of the bundled helper to copy from.
public protocol HelperMaintaining: Sendable {
    /// Copies the bundled helper, checks the copy, and installs it when it is ours and newer.
    /// Returns false when the installed helper is already that build.
    func replace(withBundledExecutable path: String) throws -> Bool
}

public final class SleepHelperServer: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "com.maxyu.macswitch.sleep-helper")
    // A charge limit request waits on macOS for a moment, so it never shares the sleep queue.
    let chargeQueue = DispatchQueue(label: "com.maxyu.macswitch.sleep-helper.charge-limit")
    // Copying a file the client points at must never hold up lease expiry or SIGTERM handling.
    let maintenanceQueue = DispatchQueue(label: "com.maxyu.macswitch.sleep-helper.maintenance")
    let coordinator: SleepLeaseCoordinator
    let chargeLimit: (any ChargeLimitControlling)?
    let requirement: String
    let maintenance: (any HelperMaintaining)?
    private var timer: DispatchSourceTimer?
    private var signals: [DispatchSourceSignal] = []
    private let maintenanceLock = NSLock()
    private var maintenanceUnderway = false
    /// Exits the process; replaced in tests.
    let terminate: @Sendable (Int32) -> Void
    public init(
        coordinator: SleepLeaseCoordinator,
        requirement: String,
        chargeLimit: (any ChargeLimitControlling)? = nil,
        maintenance: (any HelperMaintaining)? = nil,
        terminate: @escaping @Sendable (Int32) -> Void = { exit($0) }
    ) {
        self.coordinator = coordinator
        self.chargeLimit = chargeLimit
        self.requirement = requirement
        self.maintenance = maintenance
        self.terminate = terminate
    }

    public func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        // Foundation validates every message against the peer's code identity (not a racy PID check).
        connection.setCodeSigningRequirement(requirement)
        let owner = UUID()
        connection.exportedInterface = NSXPCInterface(with: SleepHelperProtocol.self)
        connection.exportedObject = ClientSession(server: self, owner: owner)
        connection.invalidationHandler = { [weak self] in
            self?.queue.async { [weak self] in
                guard let self else { return }
                try? self.coordinator.disconnect(owner)
                self.scheduleRecoveryOrExpiration()
            }
        }
        connection.resume()
        return true
    }

    public func start(installSignalHandlers: Bool = true) {
        queue.async {
            try? self.coordinator.expire()
            self.scheduleRecoveryOrExpiration()
        }
        guard installSignalHandlers else { return }
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
            source.setEventHandler { [self] in
                do { try coordinator.shutdown(); terminate(0) }
                catch { terminate(1) } // The recovery journal survives termination.
            }
            source.resume()
            signals.append(source)
        }
    }

    /// Called when the executable is replaced or deleted. While the helper is updating itself
    /// it decides when to exit, so the call is ignored.
    public func stopForUpdate() {
        guard !maintenanceLock.withLock({ maintenanceUnderway }) else { return }
        queue.async {
            do { try self.coordinator.shutdown(); self.terminate(0) }
            catch { self.terminate(1) }
        }
    }

    func beginMaintenance() { maintenanceLock.withLock { maintenanceUnderway = true } }
    func endMaintenance() { maintenanceLock.withLock { maintenanceUnderway = false } }

    /// Runs on `maintenanceQueue`. Replaces the executable and restarts into it via launchd's KeepAlive.
    func update(fromBundledExecutable path: String) -> (replaced: Bool, error: String?) {
        guard let maintenance else { return (false, HelperMaintenanceFailure.unsupported.message) }
        beginMaintenance()
        do {
            guard try maintenance.replace(withBundledExecutable: path) else {
                endMaintenance()
                return (false, nil)
            }
            // Give the reply time to leave before the process ends.
            queue.asyncAfter(deadline: .now() + 0.5) {
                do { try self.coordinator.shutdown(); self.terminate(0) }
                catch { self.terminate(1) }
            }
            return (true, nil)
        } catch {
            endMaintenance()
            return (false, error.localizedDescription)
        }
    }

    func scheduleRecoveryOrExpiration() {
        timer?.cancel()
        timer = nil
        let retryDate = coordinator.needsRestoreRetry ? Date().addingTimeInterval(5) : nil
        guard let date = [coordinator.nextDeadline, retryDate].compactMap({ $0 }).min() else { return }
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + min(86_400, max(0, date.timeIntervalSinceNow)))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            try? self.coordinator.expire()
            self.scheduleRecoveryOrExpiration()
        }
        source.resume()
        timer = source
    }
}

final class Reply: @unchecked Sendable {
    let block: (String?) -> Void
    init(_ block: @escaping (String?) -> Void) { self.block = block }
}

public enum HelperMaintenanceFailure: Error, LocalizedError, Sendable {
    case unsupported
    case invalidSource
    case copyFailed
    case notOurs
    case older

    public var message: String {
        switch self {
        case .unsupported: return "This helper cannot update itself."
        case .invalidSource: return "The bundled helper location is not valid."
        case .copyFailed: return "Could not copy the bundled helper."
        case .notOurs: return "The bundled helper is not signed by Mac Switch."
        case .older: return "The bundled helper is older than the installed one."
        }
    }
    public var errorDescription: String? { message }
}

final class ClientSession: NSObject, SleepHelperProtocol, @unchecked Sendable {
    let server: SleepHelperServer
    let owner: UUID
    init(server: SleepHelperServer, owner: UUID) { self.server = server; self.owner = owner }

    func setLidSleepDisabled(_ disabled: Bool, until deadline: Date?, reply: @escaping (String?) -> Void) {
        let reply = Reply(reply)
        server.queue.async { [self] in
            do {
                guard deadline?.timeIntervalSince1970.isFinite ?? true else { throw NSError(domain: SleepHelperIdentity.serviceIdentifier, code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid session deadline."]) }
                try server.coordinator.set(disabled, owner: owner, deadline: deadline)
                reply.block(nil)
            } catch { reply.block(error.localizedDescription) }
            server.scheduleRecoveryOrExpiration()
        }
    }
    func restoreLegacySleepSetting(reply: @escaping (String?) -> Void) {
        let reply = Reply(reply)
        server.queue.async { [self] in
            do { try server.coordinator.restoreLegacySetting(); reply.block(nil) }
            catch { reply.block(error.localizedDescription) }
            server.scheduleRecoveryOrExpiration()
        }
    }
    // The limit is the system's own setting and outlives this connection by design:
    // unlike a sleep lease, it is not withdrawn when the app disconnects.
    func setChargeLimit(_ percent: Int, reply: @escaping (Int, String?) -> Void) {
        let reply = ChargeReply(reply)
        server.chargeQueue.async { [self] in
            guard let controller = server.chargeLimit else {
                reply.block(ChargeLimitOutcome.pending.rawValue, ChargeLimitFailure.unsupported.message)
                return
            }
            do { reply.block(try controller.setLimit(percent).rawValue, nil) }
            catch { reply.block(ChargeLimitOutcome.pending.rawValue, error.localizedDescription) }
        }
    }

    func updateHelper(fromBundledExecutable path: String, reply: @escaping (Bool, String?) -> Void) {
        let reply = UpdateReply(reply)
        server.maintenanceQueue.async { [self] in
            let result = server.update(fromBundledExecutable: path)
            reply.block(result.replaced, result.error)
        }
    }
}

final class UpdateReply: @unchecked Sendable {
    let block: (Bool, String?) -> Void
    init(_ block: @escaping (Bool, String?) -> Void) { self.block = block }
}

final class ChargeReply: @unchecked Sendable {
    let block: (Int, String?) -> Void
    init(_ block: @escaping (Int, String?) -> Void) { self.block = block }
}
