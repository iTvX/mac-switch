import CSystemNotify
import Foundation
import SleepHelperCore

enum ChargeLimitSupport {
    /// Offered only where the mechanism has been checked: Apple silicon notebooks on macOS 27.
    static let isOfferedOnThisMac = ChargeLimitPolicy.isSupportedSystem(
        majorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
        isAppleSilicon: ChargeLimitPolicy.isAppleSilicon,
        hasInternalBattery: BatteryPowerSource.hasInternalBattery
    )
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

    static func percent(_ level: Int) -> String { "\(level)%" }

    /// The system's setting is the source of truth: this only describes it.
    static func snapshot(for reading: ChargeLimitReading) -> SwitchSnapshot {
        if reading.isSupported == false {
            return SwitchSnapshot(isOn: false, isAvailable: false, subtitle: nil, warning: unsupportedMessage)
        }
        guard let agent = reading.agent else {
            return SwitchSnapshot(isOn: false, isAvailable: true, subtitle: nil, warning: unavailableMessage)
        }
        guard agent.enabled else { return .off }

        let limit = agent.limit
        let level = percent(limit)
        var snapshot = SwitchSnapshot(isOn: true, isAvailable: true, subtitle: "Limited to \(level)", warning: nil, level: limit)
        guard let battery = reading.battery, battery.isOnExternalPower else { return snapshot }
        if reading.isChargingToFull || (battery.isCharging && battery.percent > limit + 1) {
            snapshot.subtitle = chargingToFull
            return snapshot
        }
        // On battery powerd withdraws the registration, so it is only read on wall power.
        guard let registration = reading.registration else { return snapshot }
        guard registration.confirmedManualLimit == limit else {
            snapshot.subtitle = "Waiting for macOS to apply \(level)"
            return snapshot
        }
        if battery.isCharging {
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
        guard reading.agent?.enabled == true, reading.battery?.isOnExternalPower == true else { return reading }

        var state: UInt64 = 0
        if MSNotifyReadState(Self.chargingToFullNotification, &state) == 0 { reading.isChargingToFull = state != 0 }
        let result = ProcessRunner.run("/usr/bin/pmset", ["-g", "battlimit"], timeout: 2, nullInput: true)
        if result.status == 0 { reading.registration = ChargeLimitRegistration.parse(result.output) }
        return reading
    }
}

final class ChargeLimitSwitch: @unchecked Sendable {
    private let reader: any ChargeLimitStateReading
    private let requester: any ChargeLimitRequesting
    private let isOffered: Bool
    private var tokens: [Int32] = []

    init(
        reader: any ChargeLimitStateReading = SystemChargeLimitStateReader(),
        requester: any ChargeLimitRequesting = SleepHelperClient.shared,
        isOffered: Bool = ChargeLimitSupport.isOfferedOnThisMac
    ) {
        self.reader = reader
        self.requester = requester
        self.isOffered = isOffered
    }

    deinit { tokens.forEach { _ = MSNotifyCancel($0) } }

    func snapshot() -> SwitchSnapshot {
        guard isOffered else {
            return SwitchSnapshot(isOn: false, isAvailable: false, subtitle: nil, warning: ChargeLimitFailure.unsupported.message)
        }
        return ChargeLimitStatus.snapshot(for: reader.read())
    }

    /// A level sets the limit; nil releases it. The helper validates the number again.
    func setLimit(_ level: Int?) -> String? {
        guard isOffered else { return ChargeLimitFailure.unsupported.message }
        switch requester.setChargeLimit(level.map(ChargeLimitPolicy.clamped) ?? ChargeLimitPolicy.released) {
        case .success: return nil
        case .failure(let message): return message
        }
    }

    /// macOS registers and withdraws the limit as power is connected and removed.
    func observeChanges(_ handler: @escaping @Sendable () -> Void) {
        guard isOffered, tokens.isEmpty else { return }
        for name in ["com.apple.system.powersources.source", SystemChargeLimitStateReader.chargingToFullNotification] {
            var token: Int32 = 0
            if MSNotifyRegisterDispatch(name, &token, .global(qos: .utility), { _ in handler() }) == 0 {
                tokens.append(token)
            }
        }
    }
}
