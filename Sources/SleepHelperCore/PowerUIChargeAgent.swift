import CPowerUI
import Foundation

/// The calls made on the private client, so the wrapper below can be exercised without it.
protocol ChargeLimitClientCalling {
    func isChargeLimitSupported() -> Bool
    func readLimit(_ limit: UnsafeMutablePointer<Int>, enabled: UnsafeMutablePointer<ObjCBool>) throws
    func enableLimit() throws
    func disableLimit() throws
    func optimizedChargingState() -> Int
}

extension MSChargeLimitClient: ChargeLimitClientCalling {}

/// PowerUIAgent, reached through the same client System Settings uses.
/// Calls are synchronous XPC and can stall right after boot, so each one runs on a
/// private queue and is abandoned after a timeout instead of blocking the caller.
public final class PowerUIChargeAgent: ChargeAgentControlling, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.maxyu.macswitch.powerui")
    private let lock = NSLock()
    private let makeClient: @Sendable () -> (any ChargeLimitClientCalling)?
    private let timeout: TimeInterval
    private var client: (any ChargeLimitClientCalling)?
    private var outstanding = 0

    public convenience init(clientName: String = "MacSwitch", timeout: TimeInterval = 5) {
        self.init(timeout: timeout) { MSChargeLimitClient(named: clientName) }
    }

    init(timeout: TimeInterval, makeClient: @escaping @Sendable () -> (any ChargeLimitClientCalling)?) {
        self.makeClient = makeClient
        self.timeout = timeout
    }

    /// A call is still waiting on the agent. Readers use this to skip a refresh
    /// rather than queue behind a stalled one.
    public var isBusy: Bool { lock.withLock { outstanding > 0 } }

    private enum Answer<T: Sendable>: Sendable {
        case value(T)
        /// The private client is missing or no longer has the checked interface.
        case noClient
        case timedOut
    }

    /// `failed` marks an answer that came from a call the agent rejected or did not take. The
    /// client is then dropped, so the next call opens a fresh connection instead of reusing one
    /// that may have died with a restarted agent.
    private func ask<T: Sendable>(
        failed: @escaping @Sendable (T) -> Bool = { _ in false },
        _ body: @escaping @Sendable (any ChargeLimitClientCalling) -> T
    ) -> Answer<T> {
        let result = AgentResult<Answer<T>>()
        lock.withLock { outstanding += 1 }
        queue.async { [self] in
            defer { lock.withLock { outstanding -= 1 } }
            // The caller already gave up on this call, which was still waiting behind a stalled
            // one. Running it now would change the limit after the request was reported failed.
            guard !result.isAbandoned else { return }
            // Created once and kept while it works: the client owns the XPC connection to the agent.
            if client == nil { client = makeClient() }
            guard let client else {
                result.finish(.noClient)
                return
            }
            let value = body(client)
            if failed(value) { self.client = nil }
            result.finish(.value(value))
        }
        return result.wait(timeout: timeout) ?? .timedOut
    }

    private func perform<T: Sendable>(
        failed: @escaping @Sendable (T) -> Bool,
        _ body: @escaping @Sendable (any ChargeLimitClientCalling) -> T
    ) -> T? {
        if case .value(let value) = ask(failed: failed, body) { return value }
        return nil
    }

    public func isSupported() -> Bool {
        supportState() ?? false
    }

    /// nil when macOS did not answer in time, which is not the same as "unsupported".
    public func supportState() -> Bool? {
        // The call has no way to report an error, so a dead connection also answers "no".
        // A fresh client next time lets a real "yes" come back after the agent restarts.
        switch ask(failed: { !$0 }, { $0.isChargeLimitSupported() }) {
        case .value(let supported): return supported
        case .noClient: return false
        case .timedOut: return nil
        }
    }

    public func limitState() throws -> ChargeAgentState {
        let state = perform(failed: { $0 == nil }) { client -> ChargeAgentState? in
            var limit = 0
            var enabled = ObjCBool(false)
            guard (try? client.readLimit(&limit, enabled: &enabled)) != nil else { return nil }
            return ChargeAgentState(limit: limit, enabled: enabled.boolValue)
        }
        guard let state, let state else { throw ChargeLimitFailure.unreadable }
        return state
    }

    public func enable() throws {
        guard perform(failed: { !$0 }, { (try? $0.enableLimit()) != nil }) == true else { throw ChargeLimitFailure.notEnabled }
    }

    public func disable() throws {
        guard perform(failed: { !$0 }, { (try? $0.disableLimit()) != nil }) == true else { throw ChargeLimitFailure.notDisabled }
    }

    /// true when Optimized Battery Charging is on, nil when macOS does not say.
    public func isOptimizedChargingEnabled() -> Bool? {
        switch perform(failed: { _ in false }, { $0.optimizedChargingState() }) {
        case 1: return true
        case 0: return false
        default: return nil
        }
    }
}

private final class AgentResult<T: Sendable>: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var value: T?
    private var abandoned = false

    var isAbandoned: Bool { lock.withLock { abandoned } }

    func finish(_ value: T?) {
        lock.withLock { self.value = value }
        semaphore.signal()
    }

    func wait(timeout: TimeInterval) -> T? {
        guard semaphore.wait(timeout: .now() + timeout) == .success else {
            lock.withLock { abandoned = true }
            return nil
        }
        return lock.withLock { value }
    }
}
