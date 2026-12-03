import Foundation
import IOKit.ps

/// The built-in battery as IOKit's public power-source list reports it.
public struct BatteryPowerSource: Equatable, Sendable {
    public var percent: Int
    public var isCharging: Bool
    public var isOnExternalPower: Bool

    public init(percent: Int, isCharging: Bool, isOnExternalPower: Bool) {
        self.percent = percent
        self.isCharging = isCharging
        self.isOnExternalPower = isOnExternalPower
    }

    /// nil on a Mac without a built-in battery. A UPS does not count, and neither does the
    /// AppleSmartBattery driver, which desktop Macs also load.
    public static func current() -> BatteryPowerSource? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = description[kIOPSMaxCapacityKey] as? Int ?? 100
            let percent = maximum > 0 ? Int((Double(current) / Double(maximum) * 100).rounded()) : current
            return BatteryPowerSource(
                percent: min(100, max(0, percent)),
                isCharging: description[kIOPSIsChargingKey] as? Bool ?? false,
                isOnExternalPower: description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            )
        }
        return nil
    }

    public static var hasInternalBattery: Bool { current() != nil }
}
