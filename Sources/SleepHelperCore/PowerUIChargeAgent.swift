import CPowerUI
import Foundation

/// PowerUIAgent, reached through the same client System Settings uses.
/// Calls are synchronous XPC and can stall right after boot, so each one runs on a
/// private queue and is abandoned after a timeout instead of blocking the caller.
public final class PowerUIChargeAgent: ChargeAgentControlling, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.maxyu.macswitch.powerui")
    private let lock = NSLock()
    private let clientName: String
    private let timeout: TimeInterval
    private var client: MSChargeLimitClient?
    private var outstanding = 0

    public init(clientName: String = "MacSwitch", timeout: TimeInterval = 5) {
        self.clientName = clientName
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

    private func ask<T: Sendable>(_ body: @escaping @Sendable (MSChargeLimitClient) -> T) -> Answer<T> {
        let result = AgentResult<Answer<T>>()
        lock.withLock { outstanding += 1 }
        queue.async { [self] in
            defer { lock.withLock { outstanding -= 1 } }
            // The caller already gave up on this call, which was still waiting behind a stalled
            // one. Running it now would change the limit after the request was reported failed.
            guard !result.isAbandoned else { return }
            // Created once and kept: the client owns the XPC connection to the agent.
            if client == nil { client = MSChargeLimitClient(named: clientName) }
            let answer: Answer<T> = client.map { .value(body($0)) } ?? .noClient
            result.finish(answer)
        }
        return result.wait(timeout: timeout) ?? .timedOut
    }

    private func perform<T: Sendable>(_ body: @escaping @Sendable (MSChargeLimitClient) -> T) -> T? {
        if case .value(let value) = ask(body) { return value }
        return nil
    }

    public func isSupported() -> Bool {
        supportState() ?? false
    }

    /// nil when macOS did not answer in time, which is not the same as "unsupported".
    public func supportState() -> Bool? {
        switch ask({ $0.isChargeLimitSupported() }) {
        case .value(let supported): return supported
        case .noClient: return false
        case .timedOut: return nil
        }
    }

    public func limitState() throws -> ChargeAgentState {
        let state = perform { client -> ChargeAgentState? in
            var limit = 0
            var enabled = ObjCBool(false)
            guard (try? client.readLimit(&limit, enabled: &enabled)) != nil else { return nil }
            return ChargeAgentState(limit: limit, enabled: enabled.boolValue)
        }
        guard let state, let state else { throw ChargeLimitFailure.unreadable }
        return state
    }

    public func enable() throws {
        guard perform({ (try? $0.enableLimit()) != nil }) == true else { throw ChargeLimitFailure.notEnabled }
    }

    public func disable() throws {
        guard perform({ (try? $0.disableLimit()) != nil }) == true else { throw ChargeLimitFailure.notDisabled }
    }

    /// true when Optimized Battery Charging is on, nil when macOS does not say.
    public func isOptimizedChargingEnabled() -> Bool? {
        switch perform({ $0.optimizedChargingState() }) {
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
