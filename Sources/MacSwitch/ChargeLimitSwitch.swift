import CSystemNotify
import Foundation
import SleepHelperCore

enum ChargeLimitSupport {
    enum Mode: Equatable, Sendable {
        /// Any level can be set: Apple silicon notebooks on macOS 27, where the mechanism was checked.
        case full
        /// A later macOS. A limit that is on can be turned off; none can be set.
        case releaseOnly
        case unavailable
    }

    static func mode(majorVersion: Int, isAppleSilicon: Bool, hasInternalBattery: Bool, hasBeenUsed: Bool) -> Mode {
        if ChargeLimitPolicy.isSupportedSystem(majorVersion: majorVersion, isAppleSilicon: isAppleSilicon, hasInternalBattery: hasInternalBattery) {
            return .full
        }
        // Kept for someone who chose a level before upgrading macOS, so that limit can still be
        // removed here. Anyone who never used Charge Limit does not see the row at all.
        if hasBeenUsed, ChargeLimitPolicy.canRelease(majorVersion: majorVersion, isAppleSilicon: isAppleSilicon, hasInternalBattery: hasInternalBattery) {
            return .releaseOnly
        }
        return .unavailable
    }

    static let modeOnThisMac = mode(
        majorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        isAppleSilicon: ChargeLimitPolicy.isAppleSilicon,
        hasInternalBattery: BatteryPowerSource.hasInternalBattery,
        hasBeenUsed: UserDefaults.standard.object(forKey: ChargeLimitPreferences.levelKey) != nil
    )

    static var isOfferedOnThisMac: Bool { modeOnThisMac != .unavailable }
}

enum ChargeLimitPreferences {
    static let levelKey = "switch.chargeLimit.level"

    /// The level the switch applies when it is turned on.
    static func storedLevel(in defaults: UserDefaults = .standard) -> Int {
        guard defaults.object(forKey: levelKey) != nil else { return ChargeLimitPolicy.defaultLimit }
        return ChargeLimitPolicy.clamped(defaults.integer(forKey: levelKey))
    }

    static func store(_ level: Int, in defaults: UserDefaults = .standard) {
        defaults.set(ChargeLimitPolicy.clamped(level), forKey: levelKey)
    }
}

/// What macOS reports about the charge limit, all of it readable without privileges.
struct ChargeLimitReading: Equatable, Sendable {
    /// nil when macOS did not answer in time.
    var isSupported: Bool?
    var agent: ChargeAgentState?
    var battery: BatteryPowerSource?
    /// What powerd enforces. nil when it was not read or not recognized.
    var registration: ChargeLimitRegistration?
    /// macOS is overriding every limit to charge to full, as it does to calibrate the gauge.
    var isChargingToFull = false
}

enum ChargeLimitStatus {
    static let unsupportedMessage = "macOS did not report charge limit support for this Mac."
    static let unavailableMessage = "Charge limit status is unavailable"
    static let chargingToFull = "macOS is charging to full"
    static let optimizedChargingPause = "Paused by Optimized Battery Charging"
    /// The agent says the limit is off, yet powerd still enforces one.
    static let leftoverWarning = "Still enforced by macOS"
    /// The limit is on, yet powerd has not been enforcing it for longer than adoption ever takes.
    static let notAppliedWarning = "macOS is not applying this limit"
    /// macOS registers a target within seconds, or a couple of minutes while charging.
    static let notAppliedDelay: TimeInterval = 600
    static let uncheckedSystemWarning = "Not checked on this macOS"
    static let releaseOnlyExplanation = "Mac Switch has not been checked with this macOS version, so it can only turn the limit off. To set a limit, use System Settings > Battery > Charging."

    static func percent(_ level: Int) -> String { "\(level)%" }

    /// Whether powerd enforces the limit the agent reports, as far as this reading can tell.
    enum Confirmation: Equatable, Sendable {
        /// On wall power with the limit on, and powerd does not enforce that target.
        case waiting(limit: Int)
        /// Enforced, or a state where no enforcement is expected: off, on battery, calibrating.
        case settled
        /// Something could not be read; this says nothing either way.
        case unknown
    }

    static func confirmation(of reading: ChargeLimitReading) -> Confirmation {
        if reading.isSupported == false { return .settled }
        // Known to be on battery: powerd enforces nothing there, whatever else could be read.
        if let battery = reading.battery, !battery.isOnExternalPower { return .settled }
        guard let agent = reading.agent, reading.battery != nil else { return .unknown }
        guard agent.enabled, !reading.isChargingToFull else { return .settled }
        guard let registration = reading.registration else { return .unknown }
        return registration.confirmedManualLimit == agent.limit ? .settled : .waiting(limit: agent.limit)
    }

    /// The system's setting is the source of truth: this only describes it. `unconfirmedFor`
    /// is how long powerd has gone without enforcing the limit that is switched on.
    static func snapshot(for reading: ChargeLimitReading, unconfirmedFor waited: TimeInterval = 0) -> SwitchSnapshot {
        if reading.isSupported == false {
            return SwitchSnapshot(isOn: false, isAvailable: false, subtitle: nil, warning: unsupportedMessage)
        }
        guard let agent = reading.agent else {
            return SwitchSnapshot(isOn: false, isAvailable: true, subtitle: nil, warning: unavailableMessage)
        }
        guard agent.enabled else {
            // powerd can go on enforcing a target after the agent reports the limit off. Shown as
            // on, so it stays visible and turning it off sends the release that withdraws it.
            if reading.battery?.isOnExternalPower == true, let held = reading.registration?.manualLimits.min() {
                return SwitchSnapshot(isOn: true, isAvailable: true, subtitle: "Limited to \(percent(held))", warning: leftoverWarning, level: held)
            }
            return .off
        }

        let limit = agent.limit
        let level = percent(limit)
        var snapshot = SwitchSnapshot(isOn: true, isAvailable: true, subtitle: "Limited to \(level)", warning: nil, level: limit)
        guard let battery = reading.battery, battery.isOnExternalPower else { return snapshot }
        // powerd's own signal that it is overriding every limit, as it does to calibrate the gauge.
        if reading.isChargingToFull {
            snapshot.subtitle = chargingToFull
            return snapshot
        }
        // On battery powerd withdraws the registration, so it is only read on wall power.
        guard let registration = reading.registration else { return snapshot }
        guard registration.confirmedManualLimit == limit else {
            // Checked before anything is said about charging: a battery charging past a limit
            // powerd does not enforce is not calibrating, it is simply not limited.
            snapshot.subtitle = "Waiting for macOS to apply \(level)"
            if waited >= notAppliedDelay { snapshot.warning = notAppliedWarning }
            return snapshot
        }
        if battery.isCharging, battery.percent > limit + 1 {
            // Enforced, yet charging past it: macOS is overriding the limit.
            snapshot.subtitle = chargingToFull
        } else if battery.isCharging {
            snapshot.subtitle = "Charging to \(level)"
        } else if battery.percent > limit {
            snapshot.subtitle = "Draining to \(level)"
        } else if let hold = registration.optimizedChargingLimit, hold < limit, battery.percent < limit {
            snapshot.subtitle = optimizedChargingPause
        } else if battery.percent >= limit - 5 {
            snapshot.subtitle = "Holding at \(level)"
        }
        return snapshot
    }
}

extension ChargeLimitStatus {
    /// On a macOS where setting a limit has not been checked: a limit that is on can be turned
    /// off, and nothing else is offered.
    /// Enforcement is not judged here: on a macOS that has not been checked, powerd's output
    /// may no longer mean what it did.
    static func releaseOnlySnapshot(for reading: ChargeLimitReading) -> SwitchSnapshot {
        var snapshot = snapshot(for: reading)
        guard snapshot.isOn else {
            return SwitchSnapshot(isOn: false, isAvailable: false, subtitle: nil, warning: ChargeLimitFailure.unsupported.message)
        }
        if snapshot.warning == nil { snapshot.warning = uncheckedSystemWarning }
        return snapshot
    }
}

protocol ChargeLimitStateReading: Sendable {
    func read() -> ChargeLimitReading
}

struct SystemChargeLimitStateReader: ChargeLimitStateReading {
    static let chargingToFullNotification = "com.apple.system.powersources.chargingtofulloverride"
    // Short: this runs on the shared snapshot queue, and a stalled agent must not hold it up.
    private let agent = PowerUIChargeAgent(clientName: "MacSwitch", timeout: 2)

    func read() -> ChargeLimitReading {
        var reading = ChargeLimitReading(battery: BatteryPowerSource.current())
        // An earlier call is still waiting on the agent; do not queue another behind it.
        guard !agent.isBusy else { return reading }
        reading.isSupported = agent.supportState()
        guard reading.isSupported == true else { return reading }
        reading.agent = try? agent.limitState()
        // On battery powerd withdraws its registration, so there is nothing to read there.
        guard let agentState = reading.agent, reading.battery?.isOnExternalPower == true else { return reading }

        if agentState.enabled {
            var state: UInt64 = 0
            if MSNotifyReadState(Self.chargingToFullNotification, &state) == 0 { reading.isChargingToFull = state != 0 }
        }
        // Read with the limit off as well: a registration left behind is still a limit.
        let result = ProcessRunner.run("/usr/bin/pmset", ["-g", "battlimit"], timeout: 2, nullInput: true)
        if result.status == 0 { reading.registration = ChargeLimitRegistration.parse(result.output) }
        return reading
    }
}

final class ChargeLimitSwitch: @unchecked Sendable {
    private let reader: any ChargeLimitStateReading
    private let requester: any ChargeLimitRequesting
    private let mode: ChargeLimitSupport.Mode
    private let now: @Sendable () -> TimeInterval
    private var tokens: [Int32] = []
    private let confirmationLock = NSLock()
    /// The limit powerd is not enforcing, and since when that has been seen.
    private var unconfirmed: (limit: Int, since: TimeInterval)?

    init(
        reader: any ChargeLimitStateReading = SystemChargeLimitStateReader(),
        requester: any ChargeLimitRequesting = SleepHelperClient.shared,
        mode: ChargeLimitSupport.Mode = ChargeLimitSupport.modeOnThisMac,
        // Time awake, not wall-clock time: hours asleep are not hours of macOS failing to act.
        now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.reader = reader
        self.requester = requester
        self.mode = mode
        self.now = now
    }

    /// How long this limit has gone unenforced, in time awake. The clock restarts when the limit
    /// changes or power is connected or removed, and stops when powerd enforces the limit or
    /// enforcement is not expected. An unreadable state leaves it running, so one failed read
    /// does not hide a limit that is not in force.
    private func unconfirmedDuration(for reading: ChargeLimitReading) -> TimeInterval {
        confirmationLock.withLock {
            switch ChargeLimitStatus.confirmation(of: reading) {
            case .waiting(let limit):
                let current = now()
                if unconfirmed?.limit != limit { unconfirmed = (limit, current) }
                return max(0, current - (unconfirmed?.since ?? current))
            case .settled:
                unconfirmed = nil
                return 0
            case .unknown:
                return 0
            }
        }
    }

    deinit { tokens.forEach { _ = MSNotifyCancel($0) } }

    /// Whether a level can be set here, as opposed to only turning a limit off.
    var acceptsLevels: Bool { mode == .full }

    func snapshot() -> SwitchSnapshot {
        guard mode != .unavailable else {
            return SwitchSnapshot(isOn: false, isAvailable: false, subtitle: nil, warning: ChargeLimitFailure.unsupported.message)
        }
        let reading = reader.read()
        guard mode == .full else { return ChargeLimitStatus.releaseOnlySnapshot(for: reading) }
        return ChargeLimitStatus.snapshot(for: reading, unconfirmedFor: unconfirmedDuration(for: reading))
    }

    /// A level sets the limit; nil releases it. The helper validates the number again.
    func setLimit(_ level: Int?) -> String? {
        switch mode {
        case .unavailable: return ChargeLimitFailure.unsupported.message
        case .releaseOnly where level != nil: return ChargeLimitStatus.releaseOnlyExplanation
        case .full, .releaseOnly: break
        }
        switch requester.setChargeLimit(level.map(ChargeLimitPolicy.clamped) ?? ChargeLimitPolicy.released) {
        case .success: return nil
        case .failure(let message): return message
        }
    }

    /// macOS registers and withdraws the limit as power is connected and removed.
    func observeChanges(_ handler: @escaping @Sendable () -> Void) {
        guard mode != .unavailable, tokens.isEmpty else { return }
        let powerSource = "com.apple.system.powersources.source"
        for name in [powerSource, SystemChargeLimitStateReader.chargingToFullNotification] {
            var token: Int32 = 0
            let restartsClock = name == powerSource
            if MSNotifyRegisterDispatch(name, &token, .global(qos: .utility), { [weak self] _ in
                if restartsClock { self?.powerSourceChanged() }
                handler()
            }) == 0 {
                tokens.append(token)
            }
        }
    }

    /// Power was connected or removed. macOS registers the limit afresh after that, so the wait
    /// is counted from here rather than from something seen before the change.
    func powerSourceChanged() {
        confirmationLock.withLock { unconfirmed = nil }
    }
}
