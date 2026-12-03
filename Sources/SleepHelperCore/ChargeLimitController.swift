import Foundation

public struct ChargeAgentState: Equatable, Sendable {
    public var limit: Int
    public var enabled: Bool
    public init(limit: Int, enabled: Bool) {
        self.limit = limit
        self.enabled = enabled
    }
}

/// The macOS agent that owns the charge limit (PowerUIAgent).
public protocol ChargeAgentControlling: Sendable {
    func isSupported() -> Bool
    /// nil when the agent did not answer in time, which is not the same as "unsupported".
    func supportState() -> Bool?
    func limitState() throws -> ChargeAgentState
    func enable() throws
    func disable() throws
}

public extension ChargeAgentControlling {
    func supportState() -> Bool? { isSupported() }
}

public struct ChargePreferenceState: Equatable, Sendable {
    /// nil when the agent has never stored the switch.
    public var featureEnabled: Bool?
    public var limit: Int?
    public init(featureEnabled: Bool?, limit: Int?) {
        self.featureEnabled = featureEnabled
        self.limit = limit
    }
}

/// The agent's own preferences. Only root's copy is read by the agent.
public protocol ChargePreferenceStoring: Sendable {
    func read() throws -> ChargePreferenceState
    /// Switches the feature on with this target and asks the agent to reload.
    func write(limit: Int) throws
    /// Replaces only the stored target. The agent is not asked to reload.
    func writeStoredLimit(_ limit: Int) throws
}

public protocol ChargeRegistrationReading: Sendable {
    func registration() throws -> ChargeLimitRegistration
}

public protocol ChargeLimitControlling: Sendable {
    /// 50...99 sets the limit; 100 releases it.
    func setLimit(_ percent: Int) throws -> ChargeLimitOutcome
}

/// Sets the macOS charge limit to a target the System Settings slider does not offer.
///
/// The slider's 80% floor is checked in the client library. The agent itself reads its
/// target from its preferences, so the target is written there and the agent is asked to
/// reload. Nothing here talks to the SMC, cuts adapter power, or restarts a system daemon.
public final class ChargeLimitController: ChargeLimitControlling, @unchecked Sendable {
    private let agent: any ChargeAgentControlling
    private let preferences: any ChargePreferenceStoring
    private let registration: any ChargeRegistrationReading
    private let isSupportedSystem: @Sendable () -> Bool
    private let canReleaseOnThisSystem: @Sendable () -> Bool
    private let isOnExternalPower: @Sendable () -> Bool
    private let sleep: @Sendable (TimeInterval) -> Void
    private let lock = NSLock()

    /// On wall power the agent registers a reloaded target within milliseconds unless the
    /// battery is charging, so a short wait separates "applied" from "pending".
    static let confirmationChecks = 10
    static let confirmationInterval: TimeInterval = 0.2
    static let agentSettleInterval: TimeInterval = 0.2

    public init(
        agent: any ChargeAgentControlling,
        preferences: any ChargePreferenceStoring,
        registration: any ChargeRegistrationReading,
        isSupportedSystem: @escaping @Sendable () -> Bool,
        canReleaseOnThisSystem: (@Sendable () -> Bool)? = nil,
        isOnExternalPower: @escaping @Sendable () -> Bool = { BatteryPowerSource.current()?.isOnExternalPower ?? false },
        sleep: @escaping @Sendable (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    ) {
        self.agent = agent
        self.preferences = preferences
        self.registration = registration
        self.isSupportedSystem = isSupportedSystem
        self.canReleaseOnThisSystem = canReleaseOnThisSystem ?? isSupportedSystem
        self.isOnExternalPower = isOnExternalPower
        self.sleep = sleep
    }

    public func setLimit(_ percent: Int) throws -> ChargeLimitOutcome {
        try lock.withLock {
            // Validate before touching anything: the caller's number is never trusted.
            guard ChargeLimitPolicy.isValid(percent) else { throw ChargeLimitFailure.invalidLimit }
            if percent == ChargeLimitPolicy.released {
                // Allowed on a later macOS too, so a limit set before an upgrade can be removed.
                guard canReleaseOnThisSystem() else { throw ChargeLimitFailure.unsupported }
                return try release()
            }
            guard isSupportedSystem() else { throw ChargeLimitFailure.unsupported }
            switch agent.supportState() {
            case true?: break
            case false?: throw ChargeLimitFailure.unsupported
            case nil: throw ChargeLimitFailure.unreadable
            }
            return try apply(percent)
        }
    }

    private func agentState() throws -> ChargeAgentState {
        do { return try agent.limitState() }
        catch { throw ChargeLimitFailure.unreadable }
    }

    private func apply(_ limit: Int) throws -> ChargeLimitOutcome {
        let state = try agentState()
        do {
            // The target goes in first. Enabling the agent on its own makes it register its
            // 80% default for a moment, which drains a battery that sits above 80%.
            try preferences.write(limit: limit)
            if !state.enabled {
                do { try agent.enable() }
                catch { throw ChargeLimitFailure.notEnabled }
                sleep(Self.agentSettleInterval)
                try preferences.write(limit: limit)
            }
            let saved = try preferences.read()
            guard saved.featureEnabled == true, saved.limit == limit else { throw ChargeLimitFailure.notSaved }
            // The saved number only records the request. The agent must report the target
            // itself: a macOS that stopped reading this preference would otherwise leave its
            // own default in force while this call reported success. Checked on wall power,
            // where the agent has been seen to take a new target within milliseconds.
            if isOnExternalPower(), agentReports(limit) == false { throw ChargeLimitFailure.notAdopted }
        } catch {
            undoFailedApply(previous: state)
            throw error
        }
        return isRegistered(limit) ? .applied : .pending
    }

    /// Whether the agent says the limit is on at this target. nil when the agent cannot be read,
    /// which is not evidence either way.
    private func agentReports(_ limit: Int) -> Bool? {
        for attempt in 0..<Self.confirmationChecks {
            if attempt > 0 { sleep(Self.confirmationInterval) }
            // A read that fails has already waited out its own timeout; do not stack more.
            guard let state = try? agent.limitState() else { return nil }
            if state.enabled, state.limit == limit { return true }
        }
        return false
    }

    /// Puts the limit back as it was before a request that macOS did not take.
    private func undoFailedApply(previous: ChargeAgentState) {
        if previous.enabled {
            // The earlier target, so the saved number and the agent agree again.
            if (ChargeLimitPolicy.minimum...ChargeLimitPolicy.maximum).contains(previous.limit) {
                try? preferences.write(limit: previous.limit)
            }
            return
        }
        // The limit was off. Do not leave one on that the user did not get to choose.
        if (try? agent.limitState())?.enabled == true { try? agent.disable() }
        // Whether or not the agent could be reached, the saved target must not stay below what
        // System Settings can show, in case the limit comes on later.
        if let stored = try? preferences.read().limit, stored < ChargeLimitPolicy.systemMinimum {
            try? preferences.writeStoredLimit(ChargeLimitPolicy.systemMinimum)
        }
    }

    /// powerd's registration is the only evidence that a target is enforced.
    private func isRegistered(_ limit: Int) -> Bool {
        for attempt in 0..<Self.confirmationChecks {
            if attempt > 0 { sleep(Self.confirmationInterval) }
            // An unreadable registration has already waited out its own timeout.
            guard let current = try? registration.registration() else { return false }
            if current.confirmedManualLimit == limit { return true }
        }
        return false
    }

    private func release() throws -> ChargeLimitOutcome {
        let state = try agentState()
        let saved = try preferences.read()
        // An unreadable registration is not taken as one to withdraw: the agent and its saved
        // switch both saying "off" is enough, and enabling just to disable would make the
        // agent register its stored target for a moment.
        let registered = (try? registration.registration())?.hasManualEntry ?? false
        if state.enabled || saved.featureEnabled == true || registered {
            if !state.enabled {
                // The agent withdraws its registration only while it believes it is enabled.
                do { try agent.enable() }
                catch { throw ChargeLimitFailure.notEnabled }
                sleep(Self.agentSettleInterval)
            }
            do { try agent.disable() }
            catch { throw ChargeLimitFailure.notDisabled }
        }

        var outcome = ChargeLimitOutcome.pending
        for attempt in 0..<Self.confirmationChecks {
            if attempt > 0 { sleep(Self.confirmationInterval) }
            guard try !agentState().enabled else { continue }
            if let current = try? registration.registration(), current.manualLimits.isEmpty {
                outcome = .applied
                break
            }
        }
        guard try !agentState().enabled else { throw ChargeLimitFailure.notReleased }

        // A stored target below 80% is one System Settings cannot show. With the feature
        // off the stored number is inert, so put back one the slider can display.
        if let stored = try? preferences.read().limit, stored < ChargeLimitPolicy.systemMinimum {
            try? preferences.writeStoredLimit(ChargeLimitPolicy.systemMinimum)
        }
        return outcome
    }
}
