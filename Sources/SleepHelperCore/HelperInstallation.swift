import Darwin
import Foundation
import Security

/// Checks on a helper executable before it is installed or replaces the running one.
public enum HelperCodeCheck {
    /// The code-signing requirement every installed helper must meet: our Developer ID team and
    /// the helper's identifier. Nil when the team is not a valid team identifier.
    public static func requirement(team: String) -> String? {
        SleepHelperIdentity.requirement(identifier: SleepHelperIdentity.serviceIdentifier, team: team)
    }

    /// Validates the whole file (every architecture, strict) against the requirement.
    public static func satisfies(_ url: URL, requirement text: String) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    /// The secure timestamp Apple's timestamp server put on the signature. Release builds are
    /// signed with `--timestamp`, so a later build always carries a later date.
    public static func signingTimestamp(_ url: URL) -> Date? {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dictionary = info as? [String: Any] else { return nil }
        return dictionary[kSecCodeInfoTimestamp as String] as? Date
    }
}

/// Whether a verified candidate may replace the installed helper.
public enum HelperUpdateDecision: Equatable, Sendable {
    case replace
    case upToDate
    case refuse

    /// Only a newer signature replaces the installed helper, so an old app cannot put an older
    /// helper back. Without both timestamps nothing is replaced.
    public init(installed: Date?, candidate: Date?) {
        guard let installed, let candidate else { self = .refuse; return }
        if candidate > installed { self = .replace }
        else if candidate == installed { self = .upToDate }
        else { self = .refuse }
    }
}

public enum HelperSourcePath {
    /// The app may only point at the helper inside an app bundle. The file is copied before it
    /// is checked, so this only keeps obviously wrong requests out.
    public static func isAcceptable(_ path: String) -> Bool {
        guard path.hasPrefix("/"), !path.contains("/../"), !path.contains("/./"),
              path.hasSuffix(".app/" + SleepHelperIdentity.bundledExecutableRelativePath),
              path.utf8.count < 1024, !path.utf8.contains(0) else { return false }
        return true
    }
}
