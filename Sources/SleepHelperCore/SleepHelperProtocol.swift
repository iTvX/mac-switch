import Foundation
import Security

@objc public protocol SleepHelperProtocol {
    func setLidSleepDisabled(_ disabled: Bool, until deadline: Date?, reply: @escaping (String?) -> Void)
    func restoreLegacySleepSetting(reply: @escaping (String?) -> Void)
    /// 50...99 sets the macOS charge limit; 100 releases it. The reply carries a
    /// `ChargeLimitOutcome` raw value, or a message when the request failed.
    func setChargeLimit(_ percent: Int, reply: @escaping (Int, String?) -> Void)
    /// Replaces the installed helper with the copy bundled in the calling app, when that copy
    /// is ours and newer. The helper restarts afterwards; the reply says whether it was replaced.
    func updateHelper(fromBundledExecutable path: String, reply: @escaping (Bool, String?) -> Void)
}

public enum SleepHelperIdentity {
    public static let appIdentifier = "com.maxyu.macswitch"
    /// Code-signing identifier of the helper executable.
    public static let serviceIdentifier = "com.maxyu.macswitch.sleep-helper"
    /// launchd label and Mach service of the helper installed with the administrator password.
    public static let launchLabel = "com.maxyu.macswitch.helper"
    public static let machServiceName = launchLabel
    public static let installDirectory = "/Library/PrivilegedHelperTools"
    public static let installedExecutablePath = installDirectory + "/" + launchLabel
    public static let launchDaemonPlistPath = "/Library/LaunchDaemons/" + launchLabel + ".plist"
    /// Where the release build puts the helper inside Mac Switch.app.
    public static let bundledExecutableRelativePath = "Contents/Helpers/MacSwitchSleepHelper"
    /// Versions 1.1.21 to 1.1.25 registered the helper through SMAppService under this plist.
    /// It stays in the app bundle only so that registration can be removed.
    public static let legacyPlistName = serviceIdentifier + ".plist"

    public static func requirement(identifier: String, team: String) -> String? {
        guard [appIdentifier, serviceIdentifier].contains(identifier),
              team.count == 10, team.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) }) else { return nil }
        return "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and ! entitlement[\"com.apple.security.get-task-allow\"] exists"
    }

    public static func ownTeam() -> String? {
        var code: SecCode?
        var info: CFDictionary?
        var staticCode: SecStaticCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dictionary = info as? [String: Any] else { return nil }
        return dictionary[kSecCodeInfoTeamIdentifier as String] as? String
    }
}
