import Foundation

/// The charge limit Mac Switch may ask macOS for. The limit itself is the one
/// System Settings controls; macOS and the battery firmware enforce it.
public enum ChargeLimitPolicy {
    public static let minimum = 50
    public static let maximum = 99
    /// Asking for 100 releases the limit.
    public static let released = 100
    /// The lowest target the System Settings slider can show.
    public static let systemMinimum = 80
    public static let defaultLimit = 80
    /// The preference schema used below 80% has been checked on this macOS generation only.
    public static let supportedMajorVersion = 27

    public static func isValid(_ percent: Int) -> Bool {
        percent == released || (minimum...maximum).contains(percent)
    }

    public static func clamped(_ percent: Int) -> Int {
        min(maximum, max(minimum, percent))
    }

    public static func isSupportedSystem(majorVersion: Int, isAppleSilicon: Bool, hasInternalBattery: Bool) -> Bool {
        majorVersion == supportedMajorVersion && isAppleSilicon && hasInternalBattery
    }

    /// Turning a limit off uses the same calls System Settings makes, not the preference schema,
    /// so it stays possible on a later macOS where setting one has not been checked. Otherwise a
    /// limit set before a macOS upgrade could not be removed from Mac Switch afterwards.
    public static func canRelease(majorVersion: Int, isAppleSilicon: Bool, hasInternalBattery: Bool) -> Bool {
        majorVersion >= supportedMajorVersion && isAppleSilicon && hasInternalBattery
    }

    public static var isAppleSilicon: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }
}

/// What macOS did with a request. `pending` means the target was saved and macOS
/// will enforce it later: it registers a new target only once charging stops or
/// the level changes, and not at all while the Mac runs on battery.
public enum ChargeLimitOutcome: Int, Sendable {
    case applied = 0
    case pending = 1
}

public struct ChargeLimitFailure: LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }

    public static let unsupported = ChargeLimitFailure("Charge Limit is not available on this Mac.")
    public static let invalidLimit = ChargeLimitFailure("Charge Limit accepts 50% to 99%.")
    public static let unreadable = ChargeLimitFailure("macOS could not report the charge limit.")
    public static let notSaved = ChargeLimitFailure("macOS did not save the charge limit.")
    public static let notAdopted = ChargeLimitFailure("macOS did not accept this charge limit.")
    public static let notEnabled = ChargeLimitFailure("macOS could not turn on the charge limit.")
    public static let notDisabled = ChargeLimitFailure("macOS could not turn off the charge limit.")
    public static let notReleased = ChargeLimitFailure("macOS did not release the charge limit.")
}
