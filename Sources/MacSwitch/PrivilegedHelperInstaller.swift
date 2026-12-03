import Foundation
import ServiceManagement
import SleepHelperCore

enum HelperInstallResult: Equatable, Sendable {
    case installed
    /// The user closed the password dialog.
    case canceled
    case failed(String)
}

enum HelperInstallState: Equatable, Sendable {
    case installed
    /// Installed, but switched off under Login Items & Extensions; only the user can turn it back on.
    case disabledInSettings
    case notInstalled
}

/// Installs and removes the helper with the administrator password: the helper is copied into
/// /Library/PrivilegedHelperTools, checked there, and loaded as a launchd daemon. Later versions
/// of the helper replace themselves without asking again.
enum PrivilegedHelperInstaller {
    static let promptKey = "Mac Switch needs your password once to install its helper. Charge Limit and lid-closed Keep Awake use it, and later changes and updates do not ask again."
    static let removalPromptKey = "Mac Switch needs your password to remove its helper."
    /// Names no feature, so the error's Fix button opens Login Items rather than a feature's settings.
    static let disabledInSettingsMessage = "The Mac Switch helper is turned off in Login Items & Extensions. Turn Mac Switch on there, then try again."

    static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptLiteral(_ value: String) -> String {
        "\"" + value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static var commonVariables: [String] {
        [
            "set -eu",
            "umask 022",
            "L=\(shellQuoted(SleepHelperIdentity.launchLabel))",
            "DIR=\(shellQuoted(SleepHelperIdentity.installDirectory))",
            "DEST=\"$DIR/$L\"",
            "PLIST=\(shellQuoted(SleepHelperIdentity.launchDaemonPlistPath))"
        ]
    }

    /// Waits for a booted-out job to go away before it can be loaded again.
    private static let waitForUnload = "for i in $(/usr/bin/jot 40); do /bin/launchctl print \"system/$L\" >/dev/null 2>&1 || break; /bin/sleep 0.25; done"

    /// One line of /bin/sh run as root. The only values from outside are the bundled helper's
    /// path and the signing requirement, both quoted. The helper is checked after it is copied
    /// into a root-only file, so swapping the source cannot change what gets installed.
    static func script(source: String, requirement: String) -> String {
        let plist = [
            "'<?xml version=\"1.0\" encoding=\"UTF-8\"?>'",
            "'<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">'",
            "'<plist version=\"1.0\"><dict>'",
            "\"<key>Label</key><string>$L</string>\"",
            "\"<key>Program</key><string>$DEST</string>\"",
            "\"<key>MachServices</key><dict><key>$L</key><true/></dict>\"",
            // Shown as Mac Switch, with its icon, under Login Items & Extensions.
            "'<key>AssociatedBundleIdentifiers</key><array><string>\(SleepHelperIdentity.appIdentifier)</string></array>'",
            "'<key>KeepAlive</key><true/>'",
            "'<key>ProcessType</key><string>Background</string>'",
            "'</dict></plist>'"
        ].joined(separator: " ")
        return (commonVariables + [
            "SRC=\(shellQuoted(source))",
            "REQ=\(shellQuoted(requirement))",
            "/usr/bin/install -d -o root -g wheel -m 755 \"$DIR\"",
            "TMP=$(/usr/bin/mktemp \"$DIR/.$L.XXXXXXXX\")",
            "trap '/bin/rm -f \"$TMP\" \"$PLIST.new\"' EXIT",
            "/usr/bin/install -o root -g wheel -m 700 \"$SRC\" \"$TMP\"",
            "/usr/bin/codesign --verify --strict -R \"=$REQ\" \"$TMP\"",
            "/bin/launchctl bootout \"system/$L\" >/dev/null 2>&1 || true",
            waitForUnload,
            "/bin/chmod 755 \"$TMP\"",
            "/bin/mv -f \"$TMP\" \"$DEST\"",
            "/usr/bin/printf '%s\\n' \(plist) > \"$PLIST.new\"",
            "/usr/sbin/chown root:wheel \"$PLIST.new\"",
            "/bin/chmod 644 \"$PLIST.new\"",
            "/bin/mv -f \"$PLIST.new\" \"$PLIST\"",
            // If launchd will not load it, take it out again rather than leave a helper that looks installed.
            "/bin/launchctl bootstrap system \"$PLIST\" || { /bin/rm -f \"$PLIST\" \"$DEST\"; exit 1; }"
        ]).joined(separator: "; ")
    }

    /// Stops the helper (it gives lid sleep back to macOS on SIGTERM) and deletes it.
    static var removalScript: String {
        (commonVariables + [
            "/bin/launchctl bootout \"system/$L\" >/dev/null 2>&1 || true",
            waitForUnload,
            "/bin/rm -f \"$PLIST\" \"$DEST\""
        ]).joined(separator: "; ")
    }

    static func appleScript(shellScript: String, prompt: String) -> String {
        "do shell script \(appleScriptLiteral(shellScript)) with prompt \(appleScriptLiteral(prompt)) with administrator privileges"
    }

    static var state: HelperInstallState {
        guard FileManager.default.isExecutableFile(atPath: SleepHelperIdentity.installedExecutablePath),
              FileManager.default.fileExists(atPath: SleepHelperIdentity.launchDaemonPlistPath) else { return .notInstalled }
        let plist = URL(fileURLWithPath: SleepHelperIdentity.launchDaemonPlistPath)
        return SMAppService.statusForLegacyPlist(at: plist) == .requiresApproval ? .disabledInSettings : .installed
    }

    static var isInstalled: Bool { state == .installed }

    /// Shows the system password dialog and waits for it. Runs in a separate process, so the
    /// app stays responsive while the dialog is open.
    static func install(bundledHelper: URL, team: String, prompt: String) -> HelperInstallResult {
        if state == .disabledInSettings { return .failed(disabledInSettingsMessage) }
        guard let requirement = HelperCodeCheck.requirement(team: team) else {
            return .failed("The Mac Switch signature could not be read.")
        }
        guard HelperCodeCheck.satisfies(bundledHelper, requirement: requirement) else {
            return .failed("The helper inside Mac Switch is missing or not signed. Reinstall Mac Switch.")
        }
        let result = runWithAdministratorPrivileges(script(source: bundledHelper.path, requirement: requirement), prompt: prompt)
        guard result == .installed else { return result }
        switch state {
        case .installed: return .installed
        case .disabledInSettings: return .failed(disabledInSettingsMessage)
        case .notInstalled: return .failed("macOS did not keep the helper installed.")
        }
    }

    /// Nil when the helper was removed or the dialog was closed.
    static func uninstall(prompt: String) -> String? {
        switch runWithAdministratorPrivileges(removalScript, prompt: prompt) {
        case .installed, .canceled: return nil
        case .failed(let message): return message
        }
    }

    private static func runWithAdministratorPrivileges(_ shellScript: String, prompt: String) -> HelperInstallResult {
        let result = ProcessRunner.run("/usr/bin/osascript", ["-e", appleScript(shellScript: shellScript, prompt: prompt)], timeout: 600)
        if result.status == 0 { return .installed }
        let message = ProcessRunner.failureMessage(for: result, fallback: "The installer failed.")
        if message.contains("(-128)") { return .canceled }
        return .failed(message)
    }
}
