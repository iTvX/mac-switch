import AppKit
import ApplicationServices
import Foundation
import IOKit.pwr_mgt
import ObjectiveC.runtime
import OSLog
import ServiceManagement
import SwiftUI

private let unsupportedDeviceMessage = "Unavailable on this device"
private let unsupportedSystemMessage = "This control is not available on your current system."

enum DiagnosticRedactor {
    static func redact(_ value: String) -> String {
        let homeCandidates = [
            FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path,
            NSHomeDirectory()
        ]
        .filter { !$0.isEmpty && $0 != "/" }

        var redacted = value
        for home in Set(homeCandidates).sorted(by: { $0.count > $1.count }) {
            redacted = redacted.replacingOccurrences(of: home, with: "~")
        }
        let homeRootPatterns = [
            ["/", "Users", "/"].joined(),
            ["/", "home", "/"].joined()
        ]
        for root in homeRootPatterns {
            let pattern = NSRegularExpression.escapedPattern(for: root) + #"[^/\s]+"#
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(redacted.startIndex..<redacted.endIndex, in: redacted)
            redacted = regex.stringByReplacingMatches(
                in: redacted,
                range: range,
                withTemplate: "~"
            )
        }
        return redacted
    }
}

private func waitForSystemSwitchCondition(
    timeout: TimeInterval = 0.8,
    interval: TimeInterval = 0.05,
    _ condition: () -> Bool
) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    repeat {
        if condition() {
            return true
        }
        _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(interval))
    } while Date() < deadline
    return condition()
}

@discardableResult
func openWorkspaceURL(_ url: URL) -> Bool {
    let open = {
        NSWorkspace.shared.open(url)
    }
    if Thread.isMainThread {
        return open()
    }
    var opened = false
    DispatchQueue.main.sync {
        opened = open()
    }
    return opened
}

@discardableResult
func revealInFinder(_ url: URL) -> Bool {
    let target = url.standardizedFileURL
    guard FileManager.default.fileExists(atPath: target.path) else {
        return false
    }
    let reveal = {
        NSWorkspace.shared.selectFile(target.path, inFileViewerRootedAtPath: "")
    }
    if Thread.isMainThread {
        return reveal()
    }
    var revealed = false
    DispatchQueue.main.sync {
        revealed = reveal()
    }
    return revealed
}

func restartProcessOrReport(_ processName: String, failureMessage: String) -> String? {
    let result = ProcessRunner.run("/usr/bin/killall", [processName], timeout: 2)
    if result.status == 0 || processWasNotRunning(result) {
        return nil
    }
    return ProcessRunner.failureMessage(for: result, fallback: failureMessage)
}

private func processWasNotRunning(_ result: (status: Int32, output: String, error: String)) -> Bool {
    let combined = "\(result.output)\n\(result.error)".lowercased()
    return combined.contains("no matching processes")
}

@discardableResult
func openSystemSettings(primary: String, fallback: String? = nil) -> Bool {
    guard let primaryURL = URL(string: primary) else { return false }
    if openWorkspaceURL(primaryURL) {
        return true
    }
    guard let fallback, let fallbackURL = URL(string: fallback) else { return false }
    return openWorkspaceURL(fallbackURL)
}

enum SystemSettingsLinks {
    @discardableResult
    static func openAccessibility() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            fallback: "x-apple.systempreferences:com.apple.preference.security"
        )
    }

    @discardableResult
    static func openAutomation() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation",
            fallback: "x-apple.systempreferences:com.apple.preference.security"
        )
    }

    @discardableResult
    static func openBluetooth() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.Bluetooth",
            fallback: "x-apple.systempreferences:com.apple.preference.bluetooth"
        )
    }

    @discardableResult
    static func openBluetoothPrivacy() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth",
            fallback: "x-apple.systempreferences:com.apple.Bluetooth"
        )
    }

    @discardableResult
    static func openAirDropHandoff() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.AirDrop-Handoff-Settings.extension",
            fallback: "x-apple.systempreferences:com.apple.preference.general"
        )
    }

    @discardableResult
    static func openFocus() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.Focus-Settings.extension",
            fallback: "x-apple.systempreferences:com.apple.preference.notifications"
        )
    }

    @discardableResult
    static func openDisplays() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.Displays-Settings.extension",
            fallback: "x-apple.systempreferences:com.apple.preference.displays"
        )
    }

    @discardableResult
    static func openSound() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.Sound-Settings.extension",
            fallback: "x-apple.systempreferences:com.apple.preference.sound"
        )
    }

    @discardableResult
    static func openBattery() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.Battery-Settings.extension",
            fallback: "x-apple.systempreferences:com.apple.preference.energysaver"
        )
    }

    @discardableResult
    static func openDesktopDock() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.Desktop-Settings.extension",
            fallback: "x-apple.systempreferences:com.apple.preference.dock"
        )
    }

    @discardableResult
    static func openLockScreen() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension",
            fallback: "x-apple.systempreferences:com.apple.preference.security"
        )
    }

    @discardableResult
    static func openLocationServices() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices",
            fallback: "x-apple.systempreferences:com.apple.preference.security"
        )
    }

    @discardableResult
    static func openLoginItems() -> Bool {
        openSystemSettings(
            primary: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension",
            fallback: "x-apple.systempreferences:com.apple.preference.users"
        )
    }
}

struct SwitchOperationResult: Sendable {
    var snapshot: SwitchSnapshot
    var error: String?
    /// The request was not attempted because the privileged helper has not been allowed yet.
    var needsAuthorization = false
}

enum AccessibilityPermission {
    private static let promptOption = "AXTrustedCheckOptionPrompt"

    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func requestAndOpenSettings() -> Bool {
        let options = [promptOption: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        return openSettings()
    }

    @discardableResult
    static func openSettings() -> Bool {
        SystemSettingsLinks.openAccessibility()
    }
}

enum AutomationPermission {
    static func isDenied(_ result: (status: Int32, output: String, error: String)) -> Bool {
        let combined = "\(result.output)\n\(result.error)".lowercased()
        return combined.contains("-1743")
            || combined.contains("not authorized to send apple events")
            || combined.contains("not authorised to send apple events")
            || combined.contains("not permitted to send apple events")
            || combined.contains("not allowed to send apple events")
            || combined.contains("erraeeventnotpermitted")
    }

    static func deniedMessage(for result: (status: Int32, output: String, error: String), target: String) -> String? {
        guard isDenied(result) else { return nil }
        return permissionMessage(for: target)
    }

    static func permissionMessage(for target: String) -> String {
        "\"\(target)\" requires the automation feature. Grant access to Mac Switch in System Settings > Privacy & Security > Automation."
    }

    @discardableResult
    static func openSettings() -> Bool {
        SystemSettingsLinks.openAutomation()
    }
}

protocol SystemSwitchControlling: AnyObject, Sendable {
    var onExternalChange: (@Sendable (SwitchKind) -> Void)? { get set }
    func snapshot(for kind: SwitchKind, keepAwakeDuration: KeepAwakeDuration) -> SwitchSnapshot
    func snapshotForAction(for kind: SwitchKind, keepAwakeDuration: KeepAwakeDuration) -> SwitchSnapshot
    func set(_ kind: SwitchKind, enabled: Bool, keepAwakeDuration: KeepAwakeDuration) -> SwitchOperationResult
    func setKeepAwake(
        enabled: Bool,
        duration: TimeInterval?,
        defaultDuration: KeepAwakeDuration
    ) -> SwitchOperationResult
    func setKeepAwake(endingAt endDate: Date?, defaultDuration: KeepAwakeDuration) -> SwitchOperationResult
    func performXcodeClean(progress: @escaping @Sendable (Double) -> Void) -> SwitchOperationResult
    func prepareForTermination()
    func captureNightShiftRestorePoint() -> NightShiftRestorePoint?
    func captureDeviceRestorePoint(for kind: SwitchKind) -> DeviceModeRestorePoint?
    func setDevice(_ point: DeviceModeRestorePoint, kind: SwitchKind, enabled: Bool, duration: KeepAwakeDuration) -> SwitchOperationResult
    func restoreDevice(_ point: DeviceModeRestorePoint, kind: SwitchKind, duration: KeepAwakeDuration) -> SwitchOperationResult
    func holdNightShift(_ enabled: Bool, keepAwakeDuration: KeepAwakeDuration) -> SwitchOperationResult
    func restoreNightShift(_ point: NightShiftRestorePoint, keepAwakeDuration: KeepAwakeDuration) -> SwitchOperationResult
    /// A level sets the macOS charge limit; nil releases it.
    func setChargeLimit(_ level: Int?) -> SwitchOperationResult
    /// False on a macOS where Charge Limit can only turn an existing limit off.
    var chargeLimitAcceptsLevels: Bool { get }
    /// Whether the privileged helper used by Charge Limit and lid-closed Keep Awake is installed.
    var isPrivilegedHelperReady: Bool { get }
    /// Installs the helper behind one administrator password prompt. Blocks until answered.
    func installPrivilegedHelper(for feature: HelperFeature, prompt: String) -> HelperInstallResult
    /// Removes the helper from the system behind the administrator password. Blocks until answered.
    func uninstallPrivilegedHelper(prompt: String) -> String?
}

extension SystemSwitchControlling {
    func setChargeLimit(_ level: Int?) -> SwitchOperationResult {
        set(.chargeLimit, enabled: level != nil, keepAwakeDuration: .indefinitely)
    }
    var chargeLimitAcceptsLevels: Bool { true }
    var isPrivilegedHelperReady: Bool { true }
    func installPrivilegedHelper(for feature: HelperFeature, prompt: String) -> HelperInstallResult { .installed }
    func uninstallPrivilegedHelper(prompt: String) -> String? { nil }

    func captureDeviceRestorePoint(for kind: SwitchKind) -> DeviceModeRestorePoint? { nil }
    func setDevice(_ point: DeviceModeRestorePoint, kind: SwitchKind, enabled: Bool, duration: KeepAwakeDuration) -> SwitchOperationResult {
        .init(snapshot: snapshot(for: kind, keepAwakeDuration: duration), error: "Could not verify the original device for this Mode.")
    }
    func restoreDevice(_ point: DeviceModeRestorePoint, kind: SwitchKind, duration: KeepAwakeDuration) -> SwitchOperationResult {
        .init(snapshot: snapshot(for: kind, keepAwakeDuration: duration), error: "Could not verify the original device for this Mode.")
    }
    func captureNightShiftRestorePoint() -> NightShiftRestorePoint? {
        nil
    }

    func holdNightShift(_ enabled: Bool, keepAwakeDuration: KeepAwakeDuration) -> SwitchOperationResult {
        set(.nightShift, enabled: enabled, keepAwakeDuration: keepAwakeDuration)
    }

    func restoreNightShift(_ point: NightShiftRestorePoint, keepAwakeDuration: KeepAwakeDuration) -> SwitchOperationResult {
        set(.nightShift, enabled: point.enabled, keepAwakeDuration: keepAwakeDuration)
    }

    func setKeepAwake(endingAt endDate: Date?, defaultDuration: KeepAwakeDuration) -> SwitchOperationResult {
        let remaining = endDate?.timeIntervalSinceNow
        return setKeepAwake(enabled: remaining.map { $0 > 0 } ?? true, duration: remaining, defaultDuration: defaultDuration)
    }

    func snapshotForAction(for kind: SwitchKind, keepAwakeDuration: KeepAwakeDuration) -> SwitchSnapshot {
        snapshot(for: kind, keepAwakeDuration: keepAwakeDuration)
    }
}

// Calls are partitioned between serial worker queues and the main thread by SwitchStore.
final class SystemSwitchController: SystemSwitchControlling, @unchecked Sendable {
    var onExternalChange: (@Sendable (SwitchKind) -> Void)?

    private let keepAwake = KeepAwakeManager()
    private let stageManager = StageManagerSwitch()
    private let hideWidgets = HideWidgetsSwitch()
    private let muteMicrophone = MuteMicrophoneSwitch()
    private let hideDesktopIcons = HideDesktopIconsSwitch()
    private let darkMode = DarkModeSwitch()
    private let screenSaver = ScreenSaverSwitch()
    private let bluetoothAudio = BluetoothAudioSwitch()
    private let handoff = HandoffSwitch()
    private let doNotDisturb: DoNotDisturbSwitch
    private let nightShift = NightShiftSwitch.shared
    private let trueTone = TrueToneSwitch()
    private let playMusic = PlayMusicSwitch()
    private let showHiddenFiles = ShowHiddenFilesSwitch()
    private let displaySleep = DisplaySleepSwitch()
    private let screenResolution = ScreenResolutionSwitch()
    private let keyboardLocker = KeyboardLocker()
    private let lockScreen = LockScreenSwitch()
    private let xcodeClean = XcodeCleanSwitch()
    private let emptyTrash = EmptyTrashSwitch()
    private let ejectDisk = EjectDiskSwitch()
    private let emptyPasteboard = EmptyPasteboardSwitch()
    private let hideWindows = HideWindowsSwitch()
    private let hideDock = HideDockSwitch()
    private let lowPowerMode = LowPowerModeSwitch()
    private let energyMode = EnergyModeSwitch()
    private let chargeLimit = ChargeLimitSwitch()
    private lazy var screenCleaner: ScreenCleaner = {
        MainActor.assumeIsolated {
            let cleaner = ScreenCleaner()
            cleaner.onFinished = { [weak self] in
                self?.onExternalChange?(.screenClean)
            }
            return cleaner
        }
    }()

    init(doNotDisturb: DoNotDisturbSwitch = DoNotDisturbSwitch()) {
        self.doNotDisturb = doNotDisturb
        keepAwake.onExpired = { [weak self] in self?.onExternalChange?(.keepAwake) }
        keepAwake.onStateChanged = { [weak self] in self?.onExternalChange?(.keepAwake) }
        guard !CommandLine.arguments.contains("--self-test-safe") else { return }
        nightShift.observeStatusChanges { [weak self] in
            self?.onExternalChange?(.nightShift)
            NotificationCenter.default.post(name: .nightShiftStatusDidChange, object: nil)
        }
        handoff.observeStatusChanges { [weak self] in
            self?.onExternalChange?(.handoff)
        }
        chargeLimit.observeChanges { [weak self] in
            self?.onExternalChange?(.chargeLimit)
        }
    }

    func snapshotForAction(for kind: SwitchKind, keepAwakeDuration: KeepAwakeDuration) -> SwitchSnapshot {
        if kind == .doNotDisturb { return doNotDisturb.snapshotForAction() }
        return snapshot(for: kind, keepAwakeDuration: keepAwakeDuration)
    }

    func snapshot(for kind: SwitchKind, keepAwakeDuration: KeepAwakeDuration) -> SwitchSnapshot {
        switch kind {
        case .keepAwake:
            return SwitchSnapshot(
                isOn: keepAwake.isActive,
                isAvailable: true,
                subtitle: keepAwake.subtitle(defaultDuration: keepAwakeDuration),
                warning: keepAwake.warning
            )
        case .stageManager:
            return stageManager.snapshot()
        case .hideWidgets:
            return hideWidgets.snapshot()
        case .muteMicrophone:
            return muteMicrophone.snapshot()
        case .hideDesktopIcons:
            return hideDesktopIcons.snapshot()
        case .darkMode:
            return darkMode.snapshot()
        case .screenSaver:
            return screenSaver.snapshot()
        case .bluetoothAudio:
            return bluetoothAudio.snapshot()
        case .handoff:
            return handoff.snapshot()
        case .doNotDisturb:
            return doNotDisturb.snapshot()
        case .nightShift:
            return nightShift.snapshot()
        case .trueTone:
            return trueTone.snapshot()
        case .playMusic:
            return playMusic.snapshot()
        case .showHiddenFiles:
            return showHiddenFiles.snapshot()
        case .displaySleep:
            return displaySleep.snapshot()
        case .screenResolution:
            return screenResolution.snapshot()
        case .screenClean:
            return MainActor.assumeIsolated { screenCleaner.snapshot() }
        case .lockKeyboard:
            return keyboardLocker.snapshot()
        case .lockScreen:
            return lockScreen.snapshot()
        case .xcodeClean:
            return xcodeClean.snapshot()
        case .emptyTrash:
            return emptyTrash.snapshot()
        case .ejectDisk:
            return ejectDisk.snapshot()
        case .emptyPasteboard:
            return emptyPasteboard.snapshot()
        case .hideWindows:
            return hideWindows.snapshot()
        case .hideDock:
            return hideDock.snapshot()
        case .lowPowerMode:
            return lowPowerMode.snapshot()
        case .energyMode:
            return energyMode.snapshot()
        case .chargeLimit:
            return chargeLimit.snapshot()
        }
    }

    func set(_ kind: SwitchKind, enabled: Bool, keepAwakeDuration: KeepAwakeDuration) -> SwitchOperationResult {
        switch kind {
        case .keepAwake:
            let error = keepAwake.setEnabled(enabled, duration: keepAwakeDuration.seconds)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .stageManager:
            let error = stageManager.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .hideWidgets:
            let error = hideWidgets.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .muteMicrophone:
            let error = muteMicrophone.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .hideDesktopIcons:
            let error = hideDesktopIcons.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .darkMode:
            let error = darkMode.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .screenSaver:
            return screenSaver.perform()
        case .bluetoothAudio:
            let error = bluetoothAudio.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .handoff:
            let error = handoff.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .doNotDisturb:
            return doNotDisturb.set(enabled)
        case .nightShift:
            let error = nightShift.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .trueTone:
            let error = trueTone.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .playMusic:
            let error = playMusic.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .showHiddenFiles:
            let error = showHiddenFiles.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .displaySleep:
            return displaySleep.perform()
        case .screenResolution:
            let error = screenResolution.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .screenClean:
            return MainActor.assumeIsolated {
                let error = screenCleaner.setEnabled(enabled)
                return SwitchOperationResult(
                    snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration),
                    error: error
                )
            }
        case .lockKeyboard:
            let error = keyboardLocker.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .lockScreen:
            return lockScreen.perform()
        case .xcodeClean:
            return xcodeClean.perform()
        case .emptyTrash:
            return emptyTrash.perform()
        case .ejectDisk:
            return ejectDisk.perform()
        case .emptyPasteboard:
            return emptyPasteboard.perform()
        case .hideWindows:
            return hideWindows.perform()
        case .hideDock:
            let error = hideDock.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .lowPowerMode:
            let error = lowPowerMode.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .energyMode:
            let error = energyMode.setEnabled(enabled)
            return SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: error)
        case .chargeLimit:
            return setChargeLimit(enabled ? ChargeLimitPreferences.storedLevel() : nil)
        }
    }

    func setChargeLimit(_ level: Int?) -> SwitchOperationResult {
        let error = chargeLimit.setLimit(level)
        return SwitchOperationResult(
            snapshot: chargeLimit.snapshot(),
            error: error,
            needsAuthorization: error == SleepHelperClient.chargeLimitApprovalMessage
        )
    }

    var chargeLimitAcceptsLevels: Bool { chargeLimit.acceptsLevels }
    var isPrivilegedHelperReady: Bool { SleepHelperClient.shared.isReady }

    func installPrivilegedHelper(for feature: HelperFeature, prompt: String) -> HelperInstallResult {
        SleepHelperClient.shared.install(for: feature, prompt: prompt)
    }

    func uninstallPrivilegedHelper(prompt: String) -> String? {
        SleepHelperClient.shared.uninstall(prompt: prompt)
    }

    func setKeepAwake(enabled: Bool, duration: TimeInterval?, defaultDuration: KeepAwakeDuration) -> SwitchOperationResult {
        let error = keepAwake.setEnabled(enabled, duration: duration)
        return SwitchOperationResult(
            snapshot: snapshot(for: .keepAwake, keepAwakeDuration: defaultDuration),
            error: error
        )
    }

    func setKeepAwake(endingAt endDate: Date?, defaultDuration: KeepAwakeDuration) -> SwitchOperationResult {
        let error = keepAwake.setEnabled(true, duration: nil, endingAt: endDate)
        return SwitchOperationResult(snapshot: snapshot(for: .keepAwake, keepAwakeDuration: defaultDuration), error: error)
    }

    func performXcodeClean(progress: @escaping @Sendable (Double) -> Void) -> SwitchOperationResult {
        xcodeClean.perform(progress: progress)
    }

    func captureDeviceRestorePoint(for kind: SwitchKind) -> DeviceModeRestorePoint? {
        switch kind {
        case .muteMicrophone: return muteMicrophone.captureRestorePoint().map(DeviceModeRestorePoint.microphone)
        case .screenResolution: return screenResolution.captureRestorePoint().map(DeviceModeRestorePoint.display)
        default: return nil
        }
    }
    func setDevice(_ point: DeviceModeRestorePoint, kind: SwitchKind, enabled: Bool, duration: KeepAwakeDuration) -> SwitchOperationResult {
        let error: String?
        switch (kind, point) {
        case (.muteMicrophone, .microphone(let saved)): error = muteMicrophone.setEnabled(enabled, boundTo: saved)
        case (.screenResolution, .display(let saved)): error = screenResolution.setEnabled(enabled, boundTo: saved)
        default: error = "Could not verify the original device for this Mode."
        }
        return .init(snapshot: snapshot(for: kind, keepAwakeDuration: duration), error: error)
    }
    func restoreDevice(_ point: DeviceModeRestorePoint, kind: SwitchKind, duration: KeepAwakeDuration) -> SwitchOperationResult {
        let error: String?
        switch (kind, point) {
        case (.muteMicrophone, .microphone(let saved)): error = muteMicrophone.restore(saved)
        case (.screenResolution, .display(let saved)): error = screenResolution.restore(saved)
        default: error = "Could not verify the original device for this Mode."
        }
        return .init(snapshot: snapshot(for: kind, keepAwakeDuration: duration), error: error)
    }

    func captureNightShiftRestorePoint() -> NightShiftRestorePoint? {
        nightShift.captureRestorePoint()
    }

    func holdNightShift(_ enabled: Bool, keepAwakeDuration: KeepAwakeDuration) -> SwitchOperationResult {
        let error = nightShift.hold(enabled)
        return SwitchOperationResult(snapshot: snapshot(for: .nightShift, keepAwakeDuration: keepAwakeDuration), error: error)
    }

    func restoreNightShift(_ point: NightShiftRestorePoint, keepAwakeDuration: KeepAwakeDuration) -> SwitchOperationResult {
        let error = nightShift.restore(point)
        return SwitchOperationResult(snapshot: snapshot(for: .nightShift, keepAwakeDuration: keepAwakeDuration), error: error)
    }

    func prepareForTermination() {
        _ = keepAwake.setEnabled(false, duration: nil)
        _ = keyboardLocker.setEnabled(false)
        MainActor.assumeIsolated {
            _ = screenCleaner.setEnabled(false)
        }
    }
}

protocol KeepAwakeAsserting: Sendable {
    func create() -> (ids: [IOPMAssertionID], error: String?)
    func release(_ ids: [IOPMAssertionID])
}

struct SystemKeepAwakeAssertions: KeepAwakeAsserting {
    func create() -> (ids: [IOPMAssertionID], error: String?) {
        var ids: [IOPMAssertionID] = []
        for type in [kIOPMAssertionTypePreventUserIdleSystemSleep, kIOPMAssertionTypeNoDisplaySleep] {
            var id = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Mac Switch Keep Awake" as CFString, &id)
            guard result == kIOReturnSuccess else {
                release(ids)
                return ([], "Could not create the system or display sleep assertion.")
            }
            ids.append(id)
        }
        return (ids, nil)
    }
    func release(_ ids: [IOPMAssertionID]) { ids.forEach { IOPMAssertionRelease($0) } }
}

final class KeepAwakeManager: @unchecked Sendable {
    private let stateLock = NSLock()
    private let operationLock = NSRecursiveLock()
    private let assertions: any KeepAwakeAsserting
    private let lidController: any LidSleepControlling
    private let lidPreference: @Sendable () -> Bool
    private let didRestoreLegacy: @Sendable () -> Void
    private var legacyRecoveryPending: Bool
    private var assertionIDs: [IOPMAssertionID] = []
    private var expirationWorkItem: DispatchWorkItem?
    private var endDate: Date?
    private var ownsLidLease = false
    private var leaseEpoch = 0
    private var leaseObserver: UUID?
    private var recoveringLease = false
    private let recoveryQueue = DispatchQueue(label: "com.maxyu.macswitch.lid-recovery", qos: .utility)
    var onExpired: (() -> Void)?
    var onStateChanged: (@Sendable () -> Void)?

    var warning: String? {
        guard lidPreference() else { return nil }
        return stateLock.withLock {
            !assertionIDs.isEmpty && !ownsLidLease
                ? "Keep Awake is active, but lid-closed protection is unavailable. Retry Keep Awake setup."
                : nil
        }
    }

    init(
        assertions: any KeepAwakeAsserting = SystemKeepAwakeAssertions(),
        lidController: any LidSleepControlling = SleepHelperClient.shared,
        lidPreference: @escaping @Sendable () -> Bool = { KeepAwakePreferences.keepAwakeWhenLidClosed },
        legacyRecoveryPending: Bool = KeepAwakePreferences.managedDisableSleep,
        didRestoreLegacy: @escaping @Sendable () -> Void = { KeepAwakePreferences.managedDisableSleep = false }
    ) {
        self.assertions = assertions
        self.lidController = lidController
        self.lidPreference = lidPreference
        self.legacyRecoveryPending = legacyRecoveryPending && !CommandLine.arguments.contains("--self-test-safe")
        self.didRestoreLegacy = didRestoreLegacy
        if !CommandLine.arguments.contains("--self-test-safe") {
            leaseObserver = lidController.observeLeaseLoss { [weak self] in self?.leaseWasLost() }
        }
    }

    deinit {
        if let leaseObserver { lidController.removeLeaseObserver(leaseObserver) }
        // Safe diagnostics only read state; they must not restore another process's session.
        if !CommandLine.arguments.contains("--self-test-safe") { _ = disable() }
    }

    var isActive: Bool { stateLock.withLock { !assertionIDs.isEmpty } }

    func subtitle(defaultDuration: KeepAwakeDuration) -> String {
        stateLock.withLock {
            guard !assertionIDs.isEmpty else { return defaultDuration.dashboardSubtitle }
            if ownsLidLease { return "Disable Sleep Enabled" }
            guard let endDate else { return "Active indefinitely" }
            let components = Calendar.current.dateComponents([.hour, .minute], from: endDate)
            return "Active until \(TimeOfDay(hour: components.hour ?? 0, minute: components.minute ?? 0).display)"
        }
    }

    func setEnabled(_ enabled: Bool, duration: TimeInterval?, endingAt deadline: Date? = nil) -> String? {
        operationLock.lock()
        defer { operationLock.unlock() }
        guard enabled else { return disable() }
        let expirationDate = deadline ?? duration.map { Date().addingTimeInterval($0) }
        if let expirationDate, expirationDate <= Date() { return disable() }
        clearExpiration()
        // A timer change must not tear down assertions or release/reacquire privileged access.
        if !isActive {
            let result = assertions.create()
            guard result.error == nil else { return result.error }
            stateLock.withLock { assertionIDs = result.ids }
        }
        var error: String?
        if legacyRecoveryPending {
            error = lidController.restoreLegacySetting()
            if error == nil { legacyRecoveryPending = false; didRestoreLegacy() }
        }
        let wantsLid = lidPreference()
        if error == nil, wantsLid || stateLock.withLock({ ownsLidLease }) {
            let epoch = stateLock.withLock { leaseEpoch }
            error = lidController.setDisabled(wantsLid, until: expirationDate)
            stateLock.withLock {
                if error == nil, epoch == leaseEpoch { ownsLidLease = wantsLid }
                else { ownsLidLease = false }
            }
            if error == nil, epoch != stateLock.withLock({ leaseEpoch }) { error = "Keep Awake helper disconnected. Retry the operation." }
        }
        if let expirationDate {
            guard expirationDate > Date() else { return disable() ?? error }
            scheduleExpiration(at: expirationDate)
        }
        if let error { return "Keep Awake is active, but lid-closed mode could not be updated: \(error)" }
        return nil
    }

    @discardableResult
    private func disable() -> String? {
        operationLock.lock()
        defer { operationLock.unlock() }
        clearExpiration()
        let ids = stateLock.withLock { let ids = assertionIDs; assertionIDs.removeAll(); return ids }
        assertions.release(ids)
        if stateLock.withLock({ ownsLidLease }) {
            if let error = lidController.setDisabled(false, until: nil) { return error }
            stateLock.withLock { ownsLidLease = false }
        }
        if legacyRecoveryPending {
            if let error = lidController.restoreLegacySetting() { return error }
            legacyRecoveryPending = false
            didRestoreLegacy()
        }
        return nil
    }

    private func leaseWasLost() {
        let scheduleRecovery = stateLock.withLock { () -> Bool in
            leaseEpoch += 1
            ownsLidLease = false
            guard !assertionIDs.isEmpty, !recoveringLease else { return false }
            recoveringLease = true
            return true
        }
        onStateChanged?()
        if scheduleRecovery { recoverLease(attempt: 0) }
    }

    private func recoverLease(attempt: Int) {
        let delays: [Double] = [0.2, 1, 3]
        recoveryQueue.asyncAfter(deadline: .now() + delays[attempt]) { [weak self] in
            guard let self else { return }
            self.operationLock.lock()
            let active = self.isActive && self.lidPreference()
            let deadline = self.stateLock.withLock { self.endDate }
            let expired = deadline.map { $0 <= Date() } ?? false
            var recovered = false
            if active && !expired {
                let epoch = self.stateLock.withLock { self.leaseEpoch }
                let error = self.lidController.setDisabled(true, until: deadline)
                recovered = self.stateLock.withLock {
                    let valid = error == nil && self.leaseEpoch == epoch
                    self.ownsLidLease = valid
                    return valid
                }
            }
            let retry = active && !expired && !recovered && attempt + 1 < delays.count
            if !retry { self.stateLock.withLock { self.recoveringLease = false } }
            self.operationLock.unlock()
            self.onStateChanged?()
            if retry { self.recoverLease(attempt: attempt + 1) }
        }
    }

    private func scheduleExpiration(at deadline: Date) {
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.operationLock.lock()
            defer { self.operationLock.unlock() }
            guard self.stateLock.withLock({ self.endDate == deadline }) else { return }
            _ = self.disable()
            self.onExpired?()
        }
        stateLock.withLock {
            expirationWorkItem?.cancel()
            expirationWorkItem = workItem
            endDate = deadline
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + max(0, deadline.timeIntervalSinceNow), execute: workItem)
    }

    private func clearExpiration() {
        stateLock.withLock {
            expirationWorkItem?.cancel()
            expirationWorkItem = nil
            endDate = nil
        }
    }
}

enum KeepAwakePreferences {
    static let keepAwakeWhenLidClosedKey = "switch.keepAwake.keepAwakeWhenLidClosed"
    private static let managedDisableSleepKey = "switch.keepAwake.managedDisableSleep"

    static var keepAwakeWhenLidClosed: Bool {
        get { UserDefaults.standard.bool(forKey: keepAwakeWhenLidClosedKey) }
        set { UserDefaults.standard.set(newValue, forKey: keepAwakeWhenLidClosedKey) }
    }

    static var managedDisableSleep: Bool {
        get { UserDefaults.standard.bool(forKey: managedDisableSleepKey) }
        set { UserDefaults.standard.set(newValue, forKey: managedDisableSleepKey) }
    }

    static var sleepDisabled: Bool {
        let result = ProcessRunner.run("/usr/bin/pmset", ["-g", "live"], timeout: 2)
        guard result.status == 0 else { return false }
        for line in result.output.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.first == "SleepDisabled",
               let value = parts.dropFirst().first {
                return value == "1"
            }
        }
        return false
    }


}

private struct StageManagerSwitch {
    func snapshot() -> SwitchSnapshot {
        if #unavailable(macOS 13) {
            return SwitchSnapshot(isOn: false, isAvailable: false, subtitle: nil, warning: unsupportedSystemMessage)
        }
        return SwitchSnapshot(isOn: isEnabled, isAvailable: true, subtitle: nil, warning: nil)
    }

    var isEnabled: Bool {
        readEnabled() ?? false
    }

    private func readEnabled() -> Bool? {
        let result = ProcessRunner.run("/usr/bin/defaults", ["read", "com.apple.WindowManager", "GloballyEnabled"], timeout: 2)
        guard result.status == 0 else { return nil }
        let value = result.output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value == "1" || value == "true" || value == "yes"
    }

    func setEnabled(_ enabled: Bool) -> String? {
        if #unavailable(macOS 13) {
            return unsupportedSystemMessage
        }
        let write = ProcessRunner.run("/usr/bin/defaults", [
            "write", "com.apple.WindowManager", "GloballyEnabled", "-bool", enabled ? "true" : "false"
        ], timeout: 2)
        if write.status != 0 {
            return ProcessRunner.failureMessage(for: write, fallback: "Could not update Stage Manager.")
        }
        guard waitForSystemSwitchCondition({ readEnabled() == enabled }) else {
            return "macOS accepted the request, but Stage Manager did not change."
        }
        return restartProcessOrReport(
            "Dock",
            failureMessage: "Stage Manager changed, but Dock could not restart to apply it."
        )
    }
}

private struct DarkModeSwitch {
    func snapshot() -> SwitchSnapshot {
        SwitchSnapshot(isOn: isEnabled, isAvailable: true, subtitle: nil, warning: nil)
    }

    var isEnabled: Bool {
        let result = ProcessRunner.run("/usr/bin/defaults", ["read", "-g", "AppleInterfaceStyle"], timeout: 2)
        return result.output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "dark"
    }

    func setEnabled(_ enabled: Bool) -> String? {
        let script = """
        tell application "System Events"
            tell appearance preferences
                set dark mode to \(enabled ? "true" : "false")
            end tell
        end tell
        """
        let result = ProcessRunner.run("/usr/bin/osascript", ["-e", script], timeout: 15)
        if result.status != 0 {
            if let automationError = AutomationPermission.deniedMessage(for: result, target: "System Events") {
                return automationError
            }
            return ProcessRunner.failureMessage(for: result, fallback: "Could not toggle Dark Mode.")
        }
        guard waitForSystemSwitchCondition(timeout: 1.5, { isEnabled == enabled }) else {
            return "macOS accepted the request, but Dark Mode did not change."
        }
        return nil
    }
}

private let nightShiftLogger = Logger(subsystem: "com.maxyu.macswitch", category: "NightShift")

enum NightShiftScheduleMode: Int32, CaseIterable, Identifiable, Sendable {
    case off = 0
    case sunsetToSunrise = 1
    case custom = 2

    var id: Int32 { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .sunsetToSunrise: return "Sunset to Sunrise"
        case .custom: return "Custom"
        }
    }
}

struct NightShiftScheduleState: Codable, Equatable, Sendable {
    var start: TimeOfDay
    var end: TimeOfDay

    static let defaultSchedule = NightShiftScheduleState(
        start: TimeOfDay(hour: 22, minute: 0),
        end: TimeOfDay(hour: 7, minute: 0)
    )
}

struct NightShiftState: Equatable, Sendable {
    var active: Bool
    var enabled: Bool
    var sunSchedulePermitted: Bool
    var scheduleMode: NightShiftScheduleMode?
    var schedule: NightShiftScheduleState
    var disableFlags: UInt64
    var available: Bool
    var supported: Bool
    var strength: Float?
    var correlatedColorTemperature: Float?
    var override: NightShiftOverride? = nil
    var sunTimes: NightShiftSunTimes? = nil

    var isAvailable: Bool {
        available && supported
    }

    var logDescription: String {
        let overrideValue = override.map { String($0.rawValue) } ?? "?"
        return "enabled=\(enabled) active=\(active) mode=\(scheduleMode?.rawValue ?? -1) " +
            "schedule=\(schedule.start.display)-\(schedule.end.display) override=\(overrideValue) " +
            "available=\(isAvailable) sunPermitted=\(sunSchedulePermitted) flags=\(disableFlags)"
    }
}

enum NightShiftMutation: Equatable, Sendable {
    case setActive(Bool)
    case setEnabled(Bool)
}

enum NightShiftStatePolicy {
    static func mutations(toReach target: Bool, from state: NightShiftState) -> [NightShiftMutation] {
        if target {
            var mutations: [NightShiftMutation] = []
            if !state.active {
                mutations.append(.setActive(true))
            }
            if !state.enabled || !state.active {
                mutations.append(.setEnabled(true))
            }
            return mutations
        }

        return state.enabled ? [.setEnabled(false)] : []
    }

    static func reached(_ target: Bool, state: NightShiftState) -> Bool {
        state.isAvailable && state.enabled == target && (!target || state.active)
    }
}

protocol NightShiftClientProtocol: AnyObject, Sendable {
    var onStatusChange: (@Sendable () -> Void)? { get set }
    func readState() -> NightShiftState?
    func setActive(_ active: Bool) -> Bool
    func setEnabled(_ enabled: Bool) -> Bool
    func setEnabledForSession(_ enabled: Bool) -> Bool
    func setScheduleMode(_ mode: NightShiftScheduleMode) -> Bool
    func setSchedule(_ schedule: NightShiftScheduleState) -> Bool
}

private struct BlueLightTimePair {
    var hour: Int32 = 0
    var minute: Int32 = 0
}

private struct BlueLightSchedule {
    var start = BlueLightTimePair()
    var end = BlueLightTimePair()
}

private final class CoreBrightnessClient: @unchecked Sendable {
    static let shared = CoreBrightnessClient()

    private let handle: UnsafeMutableRawPointer?

    private init() {
        handle = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
    }

    func makeClient(named name: String) -> NSObject? {
        guard handle != nil,
              let cls = NSClassFromString(name) as? NSObject.Type
        else { return nil }
        return cls.init()
    }
}

private final class NightShiftCoreBrightnessClient: NightShiftClientProtocol, @unchecked Sendable {
    static let shared = NightShiftCoreBrightnessClient()

    private typealias StatusNotificationBlock = @convention(block) (UnsafeMutableRawPointer?) -> Void
    private typealias GetStatusFunction = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> ObjCBool
    private typealias GetFloatFunction = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<Float>) -> ObjCBool
    private typealias GetBoolFunction = @convention(c) (AnyObject, Selector) -> ObjCBool
    private typealias SetBoolFunction = @convention(c) (AnyObject, Selector, ObjCBool) -> ObjCBool
    private typealias SetEnabledWithOptionFunction = @convention(c) (AnyObject, Selector, ObjCBool, Int32) -> ObjCBool
    private typealias SetModeFunction = @convention(c) (AnyObject, Selector, Int32) -> ObjCBool
    private typealias SetScheduleFunction = @convention(c) (AnyObject, Selector, UnsafeRawPointer) -> ObjCBool
    private typealias SetStatusBlockFunction = @convention(c) (AnyObject, Selector, StatusNotificationBlock?) -> Void
    private typealias VoidFunction = @convention(c) (AnyObject, Selector) -> Void
    private typealias CopyPropertyFunction = @convention(c) (AnyObject, Selector, NSString) -> Unmanaged<AnyObject>?

    // CoreBrightness writes a 40-byte private C struct. A larger raw buffer avoids
    // depending on Swift's trailing-padding rules while keeping field offsets explicit.
    private enum StatusOffset {
        static let active = 0
        static let enabled = 1
        static let sunSchedulePermitted = 2
        static let mode = 4
        static let startHour = 8
        static let startMinute = 12
        static let endHour = 16
        static let endMinute = 20
        static let disableFlags = 24
        static let available = 32
    }

    private let statusBufferSize = 64
    private let callLock = NSLock()
    private let callbackLock = NSLock()
    private let client: NSObject?
    private var statusNotificationBlock: StatusNotificationBlock?
    private var statusChangeHandler: (@Sendable () -> Void)?
    private var statusNotificationPending = false

    var onStatusChange: (@Sendable () -> Void)? {
        get {
            callbackLock.lock()
            defer { callbackLock.unlock() }
            return statusChangeHandler
        }
        set {
            callbackLock.lock()
            statusChangeHandler = newValue
            callbackLock.unlock()
        }
    }

    private init() {
        client = CoreBrightnessClient.shared.makeClient(named: "CBBlueLightClient")
        installStatusNotifications()
    }

    deinit {
        removeStatusNotifications()
    }

    func readState() -> NightShiftState? {
        callLock.lock()
        defer { callLock.unlock() }
        guard let client,
              let function = method(client, "getBlueLightStatus:", as: GetStatusFunction.self)
        else { return nil }

        let buffer = UnsafeMutableRawPointer.allocate(byteCount: statusBufferSize, alignment: 8)
        defer { buffer.deallocate() }
        buffer.initializeMemory(as: UInt8.self, repeating: 0, count: statusBufferSize)
        guard function(client, NSSelectorFromString("getBlueLightStatus:"), buffer).boolValue else {
            return nil
        }

        let rawMode = buffer.load(fromByteOffset: StatusOffset.mode, as: Int32.self)
        let schedule = NightShiftScheduleState(
            start: readTime(
                from: buffer,
                hourOffset: StatusOffset.startHour,
                minuteOffset: StatusOffset.startMinute
            ) ?? NightShiftScheduleState.defaultSchedule.start,
            end: readTime(
                from: buffer,
                hourOffset: StatusOffset.endHour,
                minuteOffset: StatusOffset.endMinute
            ) ?? NightShiftScheduleState.defaultSchedule.end
        )

        let status = copySystemProperty(client, key: "CBBlueReductionStatus") as? [String: Any]
        let sunSchedule = copySystemProperty(client, key: "BlueLightSunSchedule") as? [String: Any]

        return NightShiftState(
            active: readBoolean(from: buffer, offset: StatusOffset.active),
            enabled: readBoolean(from: buffer, offset: StatusOffset.enabled),
            sunSchedulePermitted: readBoolean(from: buffer, offset: StatusOffset.sunSchedulePermitted),
            scheduleMode: NightShiftScheduleMode(rawValue: rawMode),
            schedule: schedule,
            disableFlags: buffer.load(fromByteOffset: StatusOffset.disableFlags, as: UInt64.self),
            available: readBoolean(from: buffer, offset: StatusOffset.available),
            supported: readSupported(client),
            strength: readFloat(client, selectorName: "getStrength:"),
            correlatedColorTemperature: readFloat(client, selectorName: "getCCT:"),
            override: (status?["BlueLightReductionAlgoOverride"] as? NSNumber)
                .flatMap { NightShiftOverride(rawValue: $0.intValue) },
            sunTimes: sunSchedule.flatMap(NightShiftSunTimes.init(dictionary:))
        )
    }

    // The override and sun times are not part of the status struct; the client's
    // BrightnessSystemClient returns the daemon's status dictionary read-only.
    private func copySystemProperty(_ client: NSObject, key: String) -> Any? {
        guard let ivar = class_getInstanceVariable(type(of: client), "bsc"),
              let systemClient = object_getIvar(client, ivar) as? NSObject,
              let function = method(systemClient, "copyPropertyForKey:", as: CopyPropertyFunction.self)
        else { return nil }
        return function(systemClient, NSSelectorFromString("copyPropertyForKey:"), key as NSString)?
            .takeRetainedValue()
    }

    func setActive(_ active: Bool) -> Bool {
        callBooleanMethod("setActive:", value: active)
    }

    func setEnabled(_ enabled: Bool) -> Bool {
        callBooleanMethod("setEnabled:", value: enabled)
    }

    // Option 1 is a session override: corebrightnessd schedules no transitions while it is set
    // and clears it after 30 minutes of display sleep.
    func setEnabledForSession(_ enabled: Bool) -> Bool {
        callLock.lock()
        defer { callLock.unlock() }
        guard let client,
              let function = method(client, "setEnabled:withOption:", as: SetEnabledWithOptionFunction.self)
        else { return false }
        return function(client, NSSelectorFromString("setEnabled:withOption:"), ObjCBool(enabled), 1).boolValue
    }

    func setScheduleMode(_ mode: NightShiftScheduleMode) -> Bool {
        callLock.lock()
        defer { callLock.unlock() }
        guard let client,
              let function = method(client, "setMode:", as: SetModeFunction.self)
        else { return false }
        return function(client, NSSelectorFromString("setMode:"), mode.rawValue).boolValue
    }

    func setSchedule(_ schedule: NightShiftScheduleState) -> Bool {
        callLock.lock()
        defer { callLock.unlock() }
        guard let client,
              let function = method(client, "setSchedule:", as: SetScheduleFunction.self)
        else { return false }
        var rawSchedule = BlueLightSchedule(
            start: BlueLightTimePair(hour: Int32(schedule.start.hour), minute: Int32(schedule.start.minute)),
            end: BlueLightTimePair(hour: Int32(schedule.end.hour), minute: Int32(schedule.end.minute))
        )
        return withUnsafePointer(to: &rawSchedule) { pointer in
            function(client, NSSelectorFromString("setSchedule:"), UnsafeRawPointer(pointer)).boolValue
        }
    }

    private func callBooleanMethod(_ selectorName: String, value: Bool) -> Bool {
        callLock.lock()
        defer { callLock.unlock() }
        guard let client,
              let function = method(client, selectorName, as: SetBoolFunction.self)
        else { return false }
        return function(client, NSSelectorFromString(selectorName), ObjCBool(value)).boolValue
    }

    private func readSupported(_ client: NSObject) -> Bool {
        guard let function = method(client, "supported", as: GetBoolFunction.self) else {
            return false
        }
        return function(client, NSSelectorFromString("supported")).boolValue
    }

    private func readFloat(_ client: NSObject, selectorName: String) -> Float? {
        guard let function = method(client, selectorName, as: GetFloatFunction.self) else {
            return nil
        }
        var value: Float = 0
        return function(client, NSSelectorFromString(selectorName), &value).boolValue ? value : nil
    }

    private func method<T>(_ client: NSObject, _ selectorName: String, as type: T.Type) -> T? {
        let selector = NSSelectorFromString(selectorName)
        guard client.responds(to: selector), let implementation = client.method(for: selector) else {
            return nil
        }
        return unsafeBitCast(implementation, to: type)
    }

    private func readBoolean(from buffer: UnsafeMutableRawPointer, offset: Int) -> Bool {
        buffer.load(fromByteOffset: offset, as: UInt8.self) != 0
    }

    private func readTime(
        from buffer: UnsafeMutableRawPointer,
        hourOffset: Int,
        minuteOffset: Int
    ) -> TimeOfDay? {
        let hour = Int(buffer.load(fromByteOffset: hourOffset, as: Int32.self))
        let minute = Int(buffer.load(fromByteOffset: minuteOffset, as: Int32.self))
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return TimeOfDay(hour: hour, minute: minute)
    }

    private func installStatusNotifications() {
        guard let client else { return }
        let block: StatusNotificationBlock = { [weak self] _ in
            self?.publishStatusChange()
        }
        statusNotificationBlock = block

        if let setBlock = method(client, "setStatusNotificationBlock:", as: SetStatusBlockFunction.self) {
            setBlock(client, NSSelectorFromString("setStatusNotificationBlock:"), block)
        }
        if let enable = method(client, "enableNotifications", as: VoidFunction.self) {
            enable(client, NSSelectorFromString("enableNotifications"))
        }
    }

    private func removeStatusNotifications() {
        guard let client else { return }
        if let setBlock = method(client, "setStatusNotificationBlock:", as: SetStatusBlockFunction.self) {
            setBlock(client, NSSelectorFromString("setStatusNotificationBlock:"), nil)
        }
        statusNotificationBlock = nil
    }

    private func publishStatusChange() {
        callbackLock.lock()
        guard !statusNotificationPending else {
            callbackLock.unlock()
            return
        }
        statusNotificationPending = true
        callbackLock.unlock()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            self.callbackLock.lock()
            self.statusNotificationPending = false
            let handler = self.statusChangeHandler
            self.callbackLock.unlock()
            handler?()
        }
    }
}

final class NightShiftSwitch: @unchecked Sendable {
    static let shared = NightShiftSwitch(client: NightShiftCoreBrightnessClient.shared)

    private static let notAvailableMessage = "Night Shift is not available on this device."
    private static let notSupportedMessage = "Night Shift is not supported by the current Mac or display."
    private static let scheduleUpdateFailedMessage = "Could not update Night Shift schedule."
    private static let scheduleUnchangedMessage = "macOS accepted the request, but the Night Shift schedule did not change."

    private let client: any NightShiftClientProtocol
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private let calendar: @Sendable () -> Calendar
    // Panel and dashboard requests arrive on different queues; each is a multi-step transaction.
    private let operationLock = NSRecursiveLock()
    private let observationLock = NSLock()
    private let observationQueue = DispatchQueue(label: "com.maxyu.macswitch.night-shift-observation", qos: .utility)
    private var observedState: NightShiftState?
    private var wakeObserver: NSObjectProtocol?
    private var appliedSessionOverride = false
    private var transactionDepth = 0
    private var localMutationDepth = 0
    private var localMutationGraceEnd: Date?
    private let localMutationGrace: TimeInterval = 3

    init(
        client: any NightShiftClientProtocol,
        defaults: UserDefaults = .standard,
        now: @escaping @Sendable () -> Date = { Date() },
        calendar: @escaping @Sendable () -> Calendar = { Calendar.current }
    ) {
        self.client = client
        self.defaults = defaults
        self.now = now
        self.calendar = calendar
    }

    func observeStatusChanges(_ handler: @escaping @Sendable () -> Void) {
        observationQueue.async { [weak self] in
            guard let self else { return }
            let initial = self.client.readState()
            self.observationLock.withLock { self.observedState = initial }
            self.reconcileAlwaysOn()
        }
        client.onStatusChange = { [weak self] in
            guard let self else {
                DispatchQueue.main.async(execute: handler)
                return
            }
            self.observationQueue.async {
                self.recordObservedChange()
                self.reconcileAlwaysOn()
                DispatchQueue.main.async(execute: handler)
            }
        }
        // macOS drops the session override after a long display sleep; restore it on wake.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.observationQueue.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.reconcileAlwaysOn()
            }
        }
    }

    var currentState: NightShiftState? {
        client.readState()
    }

    var keepsSwitchState: Bool {
        defaults.bool(forKey: NightShiftPreferenceKey.keepsSwitchState)
    }

    private(set) var scheduleBackup: NightShiftScheduleBackup? {
        get { decoded(NightShiftScheduleBackup.self, forKey: NightShiftPreferenceKey.scheduleBackup) }
        set { encode(newValue, forKey: NightShiftPreferenceKey.scheduleBackup) }
    }

    var lastChange: NightShiftChangeRecord? {
        decoded(NightShiftChangeRecord.self, forKey: NightShiftPreferenceKey.lastChange)
    }

    func subtitle(for state: NightShiftState) -> String? {
        NightShiftSchedulePlanner.subtitle(for: state, now: now(), calendar: calendar())
    }

    func snapshot() -> SwitchSnapshot {
        guard let state = currentState else {
            return SwitchSnapshot(isOn: false, isAvailable: false, subtitle: nil, warning: unsupportedDeviceMessage)
        }
        let warning: String?
        if !state.isAvailable {
            warning = unsupportedDeviceMessage
        } else if defaults.data(forKey: NightShiftPreferenceKey.pendingRecovery) != nil {
            warning = "Night Shift has an unfinished change. Retry your last change to recover its previous settings."
        } else if state.enabled && !state.active {
            warning = "Enabled, but macOS is not applying Night Shift"
        } else {
            warning = nil
        }
        return SwitchSnapshot(
            isOn: state.isAvailable && state.enabled,
            isAvailable: state.isAvailable,
            subtitle: subtitle(for: state),
            warning: warning
        )
    }

    /// The dashboard switch. By default it behaves like Control Center: macOS keeps the change
    /// until the next scheduled time. With "Keep the switch as set", the schedule itself changes.
    func setEnabled(_ enabled: Bool) -> String? {
        transaction {
            guard keepsSwitchState else { return setTemporarilyEnabled(enabled) }
            guard let state = currentState else { return Self.notAvailableMessage }
            guard state.isAvailable else { return Self.notSupportedMessage }
            saveScheduleBackupIfNeeded(from: state)
            return hold(enabled)
        }
    }

    /// Changes Night Shift the way Control Center does; macOS ends the change at the next scheduled time.
    func setTemporarilyEnabled(_ enabled: Bool) -> String? {
        operationLock.withLock {
            guard let initial = currentState else { return Self.notAvailableMessage }
            guard initial.isAvailable else { return Self.notSupportedMessage }

            nightShiftLogger.notice(
                "Request enabled=\(enabled, privacy: .public) from \(initial.logDescription, privacy: .public)"
            )

            return performLocalMutation {
                for mutation in NightShiftStatePolicy.mutations(toReach: enabled, from: initial) {
                    switch mutation {
                    case .setActive(let active):
                        // Versions through 1.1.1 used setActive(false) as the off switch.
                        // Repair that master state only when the user explicitly turns Night Shift on.
                        guard client.setActive(active) else {
                            nightShiftLogger.error("Could not restore Night Shift active state")
                            return "Could not restore Night Shift after an earlier Mac Switch version disabled it."
                        }
                        guard waitForState({ $0.active == active }) else {
                            return "macOS accepted the repair request, but Night Shift did not become available."
                        }
                    case .setEnabled(let target):
                        guard client.setEnabled(target) else {
                            nightShiftLogger.error("setEnabled returned false for target=\(target, privacy: .public)")
                            return "Could not toggle Night Shift."
                        }
                    }
                }

                guard waitForState({ NightShiftStatePolicy.reached(enabled, state: $0) }) else {
                    nightShiftLogger.error("Night Shift did not reach enabled=\(enabled, privacy: .public)")
                    return "macOS accepted the request, but Night Shift did not change."
                }
                if let final = currentState {
                    nightShiftLogger.notice("Reached \(final.logDescription, privacy: .public)")
                }
                return nil
            }
        }
    }

    /// Keeps Night Shift on or off across scheduled times by changing the macOS schedule:
    /// Always On for on, Off for off. Callers own restoring the previous schedule.
    func hold(_ enabled: Bool) -> String? {
        transaction {
            guard let state = currentState else { return Self.notAvailableMessage }
            guard state.isAvailable else { return Self.notSupportedMessage }
            nightShiftLogger.notice("Hold enabled=\(enabled, privacy: .public) from \(state.logDescription, privacy: .public)")
            if enabled {
                return applyAlwaysOn()
            }
            if state.scheduleMode != .off {
                let error = updateSchedule(mode: .off, schedule: nil, from: state)
                if let error { return error }
            }
            return setTemporarilyEnabled(false)
        }
    }

    func applySchedule(_ preset: NightShiftSchedulePreset, customSchedule: NightShiftScheduleState) -> String? {
        transaction {
            guard let state = currentState, state.isAvailable else { return Self.notAvailableMessage }
            nightShiftLogger.notice(
                "Request schedule preset=\(preset.rawValue, privacy: .public) from \(state.logDescription, privacy: .public)"
            )

            if preset == .alwaysOn {
                if !NightShiftAlwaysOn.isActive(state) {
                    saveScheduleBackupIfNeeded(from: state)
                }
                return applyAlwaysOn()
            }

            let mode: NightShiftScheduleMode
            let times: NightShiftScheduleState?
            switch preset {
            case .custom:
                mode = .custom
                times = customSchedule
            case .off, .sunsetToSunrise:
                mode = preset == .off ? .off : .sunsetToSunrise
                // macOS also uses the stored times with the schedule off, so leave Always On completely.
                times = NightShiftAlwaysOn.matches(state.schedule) ? restoredCustomSchedule : nil
            case .alwaysOn:
                return nil
            }
            // An explicit schedule choice replaces the one saved for "Keep the switch as set".
            let error = updateSchedule(mode: mode, schedule: times, from: state)
            if error == nil { scheduleBackup = nil }
            return error
        }
    }

    /// The custom times to show or restore when leaving Always On.
    var restoredCustomSchedule: NightShiftScheduleState {
        guard let saved = scheduleBackup?.schedule, !NightShiftAlwaysOn.matches(saved) else {
            return .defaultSchedule
        }
        return saved
    }

    func setKeepsSwitchState(_ keep: Bool) -> String? {
        transaction {
            defaults.set(keep, forKey: NightShiftPreferenceKey.keepsSwitchState)
            nightShiftLogger.notice("Keep switch state=\(keep, privacy: .public)")
            guard let state = currentState, state.isAvailable else { return nil }
            if keep {
                saveScheduleBackupIfNeeded(from: state)
                return hold(state.enabled)
            }
            return restoreScheduleBackup(from: state)
        }
    }

    func captureRestorePoint() -> NightShiftRestorePoint? {
        guard let state = currentState else { return nil }
        return NightShiftRestorePoint(state: state, now: now(), calendar: calendar())
    }

    /// Restores the schedule a Mode replaced, then the on/off state that schedule implies now.
    func restore(_ point: NightShiftRestorePoint) -> String? {
        transaction {
            guard let state = currentState else { return Self.notAvailableMessage }
            guard state.isAvailable else { return Self.notSupportedMessage }
            guard let mode = point.mode else { return setTemporarilyEnabled(point.enabled) }
            nightShiftLogger.notice(
                "Restore mode=\(point.modeRawValue, privacy: .public) enabled=\(point.enabled, privacy: .public) followsSchedule=\(point.followsSchedule, privacy: .public) from \(state.logDescription, privacy: .public)"
            )

            if state.scheduleMode != mode || state.schedule != point.schedule {
                let error = updateSchedule(mode: mode, schedule: point.schedule, from: state)
                if let error { return error }
            }
            guard let restored = currentState else { return Self.notAvailableMessage }
            let desired = point.desiredState(sunTimes: restored.sunTimes, at: now(), calendar: calendar())
            if !NightShiftStatePolicy.reached(desired, state: restored) {
                let error = setTemporarilyEnabled(desired)
                if let error { return error }
            }
            reconcileAlwaysOn()
            return nil
        }
    }

    /// Always On is a full-day custom schedule, which macOS still wraps around once a day by
    /// fading out for a few minutes. While Always On is on, a session override keeps it on with
    /// no scheduled transitions at all, so there is nothing to notice. Once the schedule is no
    /// longer Always On, the override Mac Switch applied hands control back to the schedule.
    func reconcileAlwaysOn() {
        operationLock.withLock {
            guard transactionDepth > 0 || defaults.data(forKey: NightShiftPreferenceKey.pendingRecovery) == nil else { return }
            guard let state = currentState, state.isAvailable else { return }
            let appliedByMacSwitch = observationLock.withLock { () -> Bool in
                if state.override != .onForSession {
                    appliedSessionOverride = false
                }
                return appliedSessionOverride
            }
            guard NightShiftAlwaysOn.isActive(state) else {
                if appliedByMacSwitch {
                    releaseSessionOverride(from: state)
                }
                return
            }
            guard NightShiftStatePolicy.reached(true, state: state),
                  state.override == NightShiftOverride.none || state.override == .onUntilNextTransition
            else { return }
            let applied = performLocalMutation { client.setEnabledForSession(true) }
            observationLock.withLock { appliedSessionOverride = applied }
            nightShiftLogger.notice("Always On session override applied=\(applied, privacy: .public)")
        }
    }

    // A transition-bound change to the state the schedule implies ends exactly like the schedule.
    private func releaseSessionOverride(from state: NightShiftState) {
        guard state.override?.isSessionBound == true,
              let scheduled = NightShiftSchedulePlanner.scheduledState(
                  mode: state.scheduleMode,
                  schedule: state.schedule,
                  sunTimes: state.sunTimes,
                  at: now(),
                  calendar: calendar()
              )
        else { return }
        let released = performLocalMutation {
            client.setEnabled(scheduled) && waitForState { $0.override?.isSessionBound != true }
        }
        observationLock.withLock { appliedSessionOverride = false }
        nightShiftLogger.notice("Session override released=\(released, privacy: .public) enabled=\(scheduled, privacy: .public)")
    }

    private func applyAlwaysOn() -> String? {
        guard let state = currentState, state.isAvailable else { return Self.notAvailableMessage }
        // Keep an existing full-day schedule; the wrap-around time is an implementation detail.
        if !NightShiftAlwaysOn.isActive(state) {
            let target = NightShiftAlwaysOn.schedule(resumingAt: NightShiftAlwaysOn.defaultResumeTime)
            let error = updateSchedule(mode: .custom, schedule: target, from: state)
            if let error { return error }
        }
        guard let updated = currentState else { return Self.notAvailableMessage }
        if !NightShiftStatePolicy.reached(true, state: updated) {
            let error = setTemporarilyEnabled(true)
            if let error { return error }
        }
        reconcileAlwaysOn()
        return nil
    }

    private func updateSchedule(
        mode: NightShiftScheduleMode,
        schedule: NightShiftScheduleState?,
        from state: NightShiftState
    ) -> String? {
        performLocalMutation {
            if let schedule, schedule != state.schedule, !client.setSchedule(schedule) {
                return Self.scheduleUpdateFailedMessage
            }
            // Changing the mode also clears any temporary override in corebrightnessd.
            if state.scheduleMode != mode, !client.setScheduleMode(mode) {
                return Self.scheduleUpdateFailedMessage
            }
            let reached = waitForState {
                $0.scheduleMode == mode && (schedule == nil || $0.schedule == schedule)
            }
            // A mode change clears overrides in corebrightnessd; a new schedule in the same mode does not.
            if reached, let updated = currentState, !NightShiftAlwaysOn.isActive(updated) {
                releaseSessionOverride(from: updated)
            }
            if let final = currentState {
                nightShiftLogger.notice("Schedule now \(final.logDescription, privacy: .public)")
            }
            return reached ? nil : Self.scheduleUnchangedMessage
        }
    }

    private func saveScheduleBackupIfNeeded(from state: NightShiftState) {
        guard scheduleBackup == nil, let mode = state.scheduleMode else { return }
        scheduleBackup = NightShiftScheduleBackup(mode: mode, schedule: state.schedule)
    }

    private func restoreScheduleBackup(from state: NightShiftState) -> String? {
        guard let backup = scheduleBackup else { return nil }
        // Only undo schedules Mac Switch applied; a schedule changed elsewhere is the user's newer choice.
        guard NightShiftAlwaysOn.isActive(state) || state.scheduleMode == .off else {
            nightShiftLogger.notice("Kept schedule changed outside Mac Switch: \(state.logDescription, privacy: .public)")
            scheduleBackup = nil
            return nil
        }
        let error = updateSchedule(mode: backup.mode, schedule: backup.schedule, from: state)
        if error == nil { scheduleBackup = nil }
        return error
    }

    /// Persist before the first system write, and retain recovery data if rollback also fails.
    /// Only explicit user/Mode operations enter this transaction; passive refresh never changes it.
    private func transaction(_ operation: () -> String?) -> String? {
        operationLock.withLock {
            if transactionDepth > 0 { return operation() }
            if let pending = decoded(NightShiftTransactionRecovery.self, forKey: NightShiftPreferenceKey.pendingRecovery) {
                guard restoreTransaction(pending) else {
                    return "Night Shift has an unfinished change. Restore failed; retry when the display is available."
                }
                encode(Optional<NightShiftTransactionRecovery>.none, forKey: NightShiftPreferenceKey.pendingRecovery)
            }
            guard let initial = currentState, initial.isAvailable,
                  let point = NightShiftRestorePoint(state: initial, now: now(), calendar: calendar())
            else { return Self.notAvailableMessage }
            let recovery = NightShiftTransactionRecovery(point: point, active: initial.active, override: initial.override,
                                                         backup: scheduleBackup, keepsSwitchState: keepsSwitchState)
            encode(recovery, forKey: NightShiftPreferenceKey.pendingRecovery)
            guard defaults.synchronize() else { return "Could not save Night Shift recovery data. Retry the operation." }
            transactionDepth += 1
            defer { transactionDepth -= 1 }
            let error = operation()
            if error == nil || restoreTransaction(recovery) {
                encode(Optional<NightShiftTransactionRecovery>.none, forKey: NightShiftPreferenceKey.pendingRecovery)
                defaults.synchronize()
                return error
            }
            return "Night Shift could not restore its previous settings. Retry to recover them."
        }
    }

    private func restoreTransaction(_ recovery: NightShiftTransactionRecovery) -> Bool {
        scheduleBackup = recovery.backup
        defaults.set(recovery.keepsSwitchState, forKey: NightShiftPreferenceKey.keepsSwitchState)
        guard let state = currentState, state.isAvailable, let mode = recovery.point.mode else { return false }
        return performLocalMutation {
            if state.schedule != recovery.point.schedule, !client.setSchedule(recovery.point.schedule) { return false }
            if state.scheduleMode != mode, !client.setScheduleMode(mode) { return false }
            if state.active != recovery.active, !client.setActive(recovery.active) { return false }
            guard let restored = currentState else { return false }
            let target = recovery.point.desiredState(sunTimes: restored.sunTimes, at: now(), calendar: calendar())
            if recovery.override?.isSessionBound == true {
                if restored.enabled != target || restored.override != recovery.override {
                    guard client.setEnabledForSession(target) else { return false }
                }
            } else if restored.enabled != target || restored.override?.isSessionBound == true {
                guard client.setEnabled(target) else { return false }
            }
            return waitForState { $0.scheduleMode == mode && $0.schedule == recovery.point.schedule
                && $0.active == recovery.active && $0.enabled == target }
        }
    }

    private func recordObservedChange() {
        guard let latest = client.readState() else { return }
        let (previous, initiatedByMacSwitch) = observationLock.withLock {
            let local = localMutationDepth > 0 || localMutationGraceEnd.map { $0 >= now() } == true
            return (observedState, local)
        }
        guard let previous else {
            observationLock.withLock { observedState = latest }
            return
        }
        // Temporary overrides end before the effect finishes fading, so keep the earlier
        // state until a visible change arrives in order to attribute it correctly.
        guard let cause = NightShiftChangeClassifier.cause(
            from: previous,
            to: latest,
            initiatedByMacSwitch: initiatedByMacSwitch
        ) else { return }
        observationLock.withLock { observedState = latest }
        let record = NightShiftChangeRecord(
            date: now(),
            cause: cause,
            enabled: latest.enabled,
            modeRawValue: latest.scheduleMode?.rawValue
        )
        encode(record, forKey: NightShiftPreferenceKey.lastChange)
        nightShiftLogger.notice(
            "Changed cause=\(cause.rawValue, privacy: .public) from \(previous.logDescription, privacy: .public) to \(latest.logDescription, privacy: .public)"
        )
    }

    private func performLocalMutation<T>(_ body: () -> T) -> T {
        observationLock.withLock { localMutationDepth += 1 }
        defer {
            observationLock.withLock {
                localMutationDepth -= 1
                if localMutationDepth == 0 {
                    localMutationGraceEnd = now().addingTimeInterval(localMutationGrace)
                }
            }
        }
        return body()
    }

    private func waitForState(_ condition: (NightShiftState) -> Bool) -> Bool {
        waitForSystemSwitchCondition(timeout: 2.0) {
            guard let state = currentState else { return false }
            return condition(state)
        }
    }

    private func decoded<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private func encode<T: Encodable>(_ value: T?, forKey key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

enum NightShiftPreferences {
    static var state: NightShiftState? {
        NightShiftSwitch.shared.currentState
    }

    static var keepsSwitchState: Bool {
        NightShiftSwitch.shared.keepsSwitchState
    }

    static var restoredCustomSchedule: NightShiftScheduleState {
        NightShiftSwitch.shared.restoredCustomSchedule
    }

    static var lastChange: NightShiftChangeRecord? {
        NightShiftSwitch.shared.lastChange
    }

    static func subtitle(for state: NightShiftState) -> String? {
        NightShiftSwitch.shared.subtitle(for: state)
    }

    static func applySchedule(_ preset: NightShiftSchedulePreset, customSchedule: NightShiftScheduleState) -> String? {
        NightShiftSwitch.shared.applySchedule(preset, customSchedule: customSchedule)
    }

    static func setKeepsSwitchState(_ keep: Bool) -> String? {
        NightShiftSwitch.shared.setKeepsSwitchState(keep)
    }
}

private struct TrueToneSwitch {
    func snapshot() -> SwitchSnapshot {
        guard let client else {
            return SwitchSnapshot(isOn: false, isAvailable: false, subtitle: nil, warning: unsupportedDeviceMessage)
        }
        let supported = bool(client, "supported")
        let available = bool(client, "available")
        let enabled = bool(client, "enabled")
        let canUse = supported && available
        return SwitchSnapshot(
            isOn: canUse && enabled,
            isAvailable: canUse,
            subtitle: nil,
            warning: canUse ? nil : unsupportedDeviceMessage
        )
    }

    private var client: NSObject? {
        CoreBrightnessClient.shared.makeClient(named: "CBTrueToneClient")
    }

    func setEnabled(_ enabled: Bool) -> String? {
        guard let client else { return "True Tone is not available on this device." }
        guard bool(client, "supported"), bool(client, "available") else {
            return "True Tone is not supported by the current display."
        }
        let selector = NSSelectorFromString("setEnabled:")
        guard client.responds(to: selector), let method = client.method(for: selector) else {
            return "Could not toggle True Tone."
        }
        typealias Function = @convention(c) (AnyObject, Selector, Bool) -> Bool
        let function = unsafeBitCast(method, to: Function.self)
        guard function(client, selector, enabled) else {
            return "Could not toggle True Tone."
        }
        return waitForSystemSwitchCondition { bool(client, "enabled") == enabled }
            ? nil
            : "macOS accepted the request, but True Tone did not change."
    }

    private func bool(_ object: NSObject, _ selectorName: String) -> Bool {
        let selector = NSSelectorFromString(selectorName)
        guard object.responds(to: selector), let method = object.method(for: selector) else { return false }
        typealias Function = @convention(c) (AnyObject, Selector) -> Bool
        let function = unsafeBitCast(method, to: Function.self)
        return function(object, selector)
    }
}

private final class KeyboardLocker {
    private let eventTap = EventBlocker(mode: .keyboardOnly)

    deinit {
        eventTap.stop()
    }

    func snapshot() -> SwitchSnapshot {
        guard eventTap.isActive || AccessibilityPermission.isTrusted else {
            return SwitchSnapshot(
                isOn: false,
                isAvailable: true,
                subtitle: "Accessibility permission required",
                warning: "Open System Settings"
            )
        }
        return SwitchSnapshot(
            isOn: eventTap.isActive,
            isAvailable: true,
            subtitle: eventTap.isActive ? "Keyboard is locked - click the switch to unlock" : nil,
            warning: nil
        )
    }

    func setEnabled(_ enabled: Bool) -> String? {
        if enabled {
            return eventTap.start()
        }
        eventTap.stop()
        return eventTap.isActive ? "Could not stop the keyboard lock event tap." : nil
    }
}

@MainActor
private final class ScreenCleaner {
    var onFinished: (() -> Void)?

    private let maximumSessionDuration: TimeInterval = 10 * 60
    private let eventTap = EventBlocker(mode: .screenClean)
    private var windows: [NSWindow] = []
    private var failSafeExitWorkItem: DispatchWorkItem?

    deinit {
        MainActor.assumeIsolated {
            finish()
        }
    }

    var isActive: Bool { !windows.isEmpty || eventTap.isActive }

    func snapshot() -> SwitchSnapshot {
        guard isActive || AccessibilityPermission.isTrusted else {
            return SwitchSnapshot(
                isOn: false,
                isAvailable: true,
                subtitle: "Accessibility permission required",
                warning: "Open System Settings"
            )
        }
        return SwitchSnapshot(isOn: isActive, isAvailable: true, subtitle: isActive ? "Use the on-screen Exit button" : nil, warning: nil)
    }

    func setEnabled(_ enabled: Bool) -> String? {
        if enabled {
            if isActive { return nil }
            if let error = eventTap.start(onInvalidated: { [weak self] in self?.finish() }) {
                return error
            }
            guard startOverlay() else {
                eventTap.stop()
                return "No display is available for cleaning mode."
            }
            scheduleFailSafeExit()
            guard windows.allSatisfy({ $0.isVisible }), eventTap.isActive else {
                finish()
                return "Could not present screen cleaning mode on every display."
            }
            return nil
        }
        finish()
        return isActive ? "Could not exit screen cleaning mode." : nil
    }

    @discardableResult
    private func startOverlay() -> Bool {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return false }

        windows = screens.map { screen in
            let window = ScreenCleanWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.isOpaque = true
            window.backgroundColor = .black
            window.acceptsMouseMovedEvents = true
            window.contentView = ScreenCleanHostingView(
                rootView: ScreenCleanOverlayView { [weak self] in
                    self?.finish()
                }
            )
            window.makeKeyAndOrderFront(nil)
            return window
        }
        if windows.isEmpty || !windows.allSatisfy({ $0.isVisible }) {
            windows.forEach { $0.orderOut(nil) }
            windows.removeAll()
            return false
        }
        return true
    }

    private func finish() {
        let wasActive = isActive
        cancelFailSafeExit()
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        eventTap.stop()
        if wasActive {
            onFinished?()
        }
    }

    private func scheduleFailSafeExit() {
        cancelFailSafeExit()
        let workItem = DispatchWorkItem { [weak self] in
            self?.finish()
        }
        failSafeExitWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + maximumSessionDuration, execute: workItem)
    }

    private func cancelFailSafeExit() {
        failSafeExitWorkItem?.cancel()
        failSafeExitWorkItem = nil
    }
}

private final class ScreenCleanWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class ScreenCleanHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

private enum EventBlockMode {
    case keyboardOnly
    case screenClean
}

enum ScreenCleanExitPolicy {
    static func requiresFailSafeExit(type: CGEventType) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            return true
        default:
            return false
        }
    }
}

// The event tap is installed on the main run loop and all mutation is routed there.
private final class EventBlocker: @unchecked Sendable {
    private let mode: EventBlockMode
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var onInvalidated: (() -> Void)?

    var isActive: Bool { eventTap != nil }

    init(mode: EventBlockMode) {
        self.mode = mode
    }

    deinit {
        stop()
    }

    func start(onInvalidated: (() -> Void)? = nil) -> String? {
        if isActive { return nil }
        self.onInvalidated = onInvalidated

        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            return "Accessibility permission is required."
        }

        let mask = mode == .keyboardOnly ? keyboardMask : cleaningMask
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: eventTapCallback,
            userInfo: refcon
        ) else {
            return "Could not create the input event tap."
        }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        guard let runLoopSource else {
            CFMachPortInvalidate(tap)
            eventTap = nil
            self.onInvalidated = nil
            return "Could not attach the input event tap."
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        guard CGEvent.tapIsEnabled(tap: tap) else {
            stop()
            return "Could not enable the input event tap."
        }
        return nil
    }

    func stop() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        runLoopSource = nil
        eventTap = nil
        onInvalidated = nil
    }

    fileprivate func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if mode == .screenClean, ScreenCleanExitPolicy.requiresFailSafeExit(type: type) {
                DispatchQueue.main.async { [weak self] in self?.onInvalidated?() }
            }
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        return nil
    }

    private var keyboardMask: CGEventMask {
        (1 << CGEventType.keyDown.rawValue) |
        (1 << CGEventType.keyUp.rawValue) |
        (1 << CGEventType.flagsChanged.rawValue)
    }

    private var cleaningMask: CGEventMask {
        keyboardMask
    }

}

private let eventTapCallback: CGEventTapCallBack = { proxy, type, event, refcon in
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let blocker = Unmanaged<EventBlocker>.fromOpaque(refcon).takeUnretainedValue()
    return blocker.handle(proxy: proxy, type: type, event: event)
}

private final class ProcessOutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func replace(with newData: Data) {
        lock.lock()
        data = newData
        lock.unlock()
    }

    func string() -> String {
        lock.lock()
        let value = data
        lock.unlock()
        return String(data: value, encoding: .utf8) ?? ""
    }
}

enum ProcessRunner {
    static func run(
        _ executable: String,
        _ arguments: [String],
        timeout: TimeInterval? = nil,
        nullInput: Bool = false
    ) -> (status: Int32, output: String, error: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if nullInput { process.standardInput = FileHandle.nullDevice }

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        let terminationSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            terminationSemaphore.signal()
        }

        do {
            try process.run()
        } catch {
            return (1, "", error.localizedDescription)
        }

        let readGroup = DispatchGroup()
        let outputBuffer = ProcessOutputBuffer()
        let errorBuffer = ProcessOutputBuffer()

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            outputBuffer.replace(with: outputPipe.fileHandleForReading.readDataToEndOfFile())
            readGroup.leave()
        }

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            errorBuffer.replace(with: errorPipe.fileHandleForReading.readDataToEndOfFile())
            readGroup.leave()
        }

        let didTimeOut: Bool
        if let timeout {
            didTimeOut = terminationSemaphore.wait(timeout: .now() + timeout) != .success
            if didTimeOut {
                process.terminate()
                if terminationSemaphore.wait(timeout: .now() + 0.75) != .success {
                    Darwin.kill(process.processIdentifier, SIGKILL)
                    _ = terminationSemaphore.wait(timeout: .now() + 0.75)
                }
            }
        } else {
            process.waitUntilExit()
            didTimeOut = false
        }

        _ = readGroup.wait(timeout: .now() + 2)
        let output = outputBuffer.string()
        let error = errorBuffer.string()
        if didTimeOut {
            let seconds = timeout.map { String(format: "%.1f", $0) } ?? ""
            let timeoutError = "Command timed out after \(seconds) seconds: \(executable) \(arguments.joined(separator: " "))"
            return (124, output, [error, timeoutError].filter { !$0.isEmpty }.joined(separator: "\n"))
        }
        return (process.terminationStatus, output, error)
    }

    static func failureMessage(
        for result: (status: Int32, output: String, error: String),
        fallback: String
    ) -> String {
        let text = [result.error, result.output]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return text.isEmpty ? fallback : text
    }
}

enum LoginItemManager {
    static let label = "com.maxyu.macswitch.login"

    static var initialIsEnabled: Bool {
        if usesServiceManagement {
            if serviceManagementStatusIsEnabled {
                return true
            }
            return configuredProgramArguments != nil
        }
        return configuredProgramArguments != nil
    }

    static var isEnabled: Bool {
        if usesServiceManagement {
            if serviceManagementStatusIsEnabled {
                return true
            }
            return configuredProgramArguments != nil || launchAgentServiceLoaded
        }
        return configuredProgramArguments != nil || launchAgentServiceLoaded
    }

    static var isConfiguredForCurrentApp: Bool {
        if usesServiceManagement {
            return serviceManagementStatusIsEnabled && !legacyRegistrationIsPresent
        }
        return configuredProgramArguments == expectedProgramArguments && launchAgentPlistIsCurrent
    }

    static var isServiceLoaded: Bool {
        if usesServiceManagement {
            return serviceManagementStatusIsEnabled || launchAgentServiceLoaded
        }
        return launchAgentServiceLoaded
    }

    static var needsRepair: Bool {
        if usesServiceManagement {
            guard !serviceManagementStatusRequiresApproval else { return false }
            return legacyRegistrationIsPresent
        }
        guard configuredProgramArguments != nil || launchAgentServiceLoaded else { return false }
        return !isConfiguredForCurrentApp || !isServiceLoaded
    }

    static var needsUserApproval: Bool {
        usesServiceManagement && serviceManagementStatusRequiresApproval
    }

    static func setEnabled(_ enabled: Bool) throws {
        if usesServiceManagement {
            try setServiceManagementEnabled(enabled)
            return
        }
        try setLaunchAgentEnabled(enabled)
    }

    static func migrateLegacyRegistrationIfNeeded() throws {
        guard usesServiceManagement, legacyRegistrationIsPresent else { return }
        try setServiceManagementEnabled(true)
    }

    static var diagnosticSummary: String {
        let configured = DiagnosticRedactor.redact(configuredProgramArguments?.joined(separator: " ") ?? "none")
        let expected = DiagnosticRedactor.redact(expectedProgramArguments.joined(separator: " "))
        let loaded = isServiceLoaded ? "loaded" : "not loaded"
        let current = isConfiguredForCurrentApp ? "yes" : "no"
        let backend = usesServiceManagement ? "serviceManagement" : "launchAgent"
        let serviceStatus = Bundle.main.bundleURL.pathExtension == "app" ? serviceManagementStatusText : "unavailable"
        let schema = launchAgentPlistIsCurrent ? "current" : "stale"
        let launchAgentPath = DiagnosticRedactor.redact(launchAgentURL.path)
        return "backend=\(backend), status=\(serviceStatus), plist=\(FileManager.default.fileExists(atPath: launchAgentURL.path) ? "present" : "missing"), schema=\(schema), service=\(loaded), current=\(current), configured=\(configured), expected=\(expected), path=\(launchAgentPath)"
    }

    private static var usesServiceManagement: Bool {
        Bundle.main.bundleURL.pathExtension.caseInsensitiveCompare("app") == .orderedSame
    }

    private static var serviceManagementStatusIsEnabled: Bool {
        switch SMAppService.mainApp.status {
        case .enabled:
            return true
        default:
            return false
        }
    }

    private static var serviceManagementStatusRequiresApproval: Bool {
        switch SMAppService.mainApp.status {
        case .requiresApproval:
            return true
        default:
            return false
        }
    }

    private static var legacyRegistrationIsPresent: Bool {
        configuredProgramArguments != nil || launchAgentServiceLoaded
    }

    private static var serviceManagementStatusText: String {
        switch SMAppService.mainApp.status {
        case .notRegistered:
            return "notRegistered"
        case .enabled:
            return "enabled"
        case .requiresApproval:
            return "requiresApproval"
        case .notFound:
            return "notFound"
        @unknown default:
            return "unknown"
        }
    }

    private static func setServiceManagementEnabled(_ enabled: Bool) throws {
        if enabled {
            switch SMAppService.mainApp.status {
            case .notRegistered, .notFound:
                try SMAppService.mainApp.register()
            case .enabled, .requiresApproval:
                break
            @unknown default:
                try SMAppService.mainApp.register()
            }

            switch SMAppService.mainApp.status {
            case .enabled:
                try removeLegacyLaunchAgentIfPresent()
            case .requiresApproval:
                // Keep a working legacy registration until the user approves the
                // modern login item, otherwise migration can disable login startup.
                break
            case .notRegistered, .notFound:
                throw NSError(domain: "MacSwitchLoginItem", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "macOS did not register Mac Switch as a login item."
                ])
            @unknown default:
                throw NSError(domain: "MacSwitchLoginItem", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "macOS returned an unknown login item status."
                ])
            }
            return
        }

        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval:
            try SMAppService.mainApp.unregister()
        default:
            break
        }
        try removeLegacyLaunchAgentIfPresent()
    }

    private static func setLaunchAgentEnabled(_ enabled: Bool) throws {
        if enabled {
            guard !expectedProgramArguments.isEmpty else {
                throw NSError(domain: "MacSwitchLoginItem", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Could not determine the Mac Switch executable path."
                ])
            }
            try FileManager.default.createDirectory(at: launchAgentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try makePlistData().write(to: launchAgentURL, options: .atomic)
            _ = bootout()

            let result = bootstrapWithLoadedServiceRecovery()
            if result.status != 0 {
                try? removeLaunchAgentIfPresent()
                throw NSError(domain: "MacSwitchLoginItem", code: Int(result.status), userInfo: [
                    NSLocalizedDescriptionKey: combinedOutput(result).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "Could not enable Start at Login."
                        : combinedOutput(result).trimmingCharacters(in: .whitespacesAndNewlines)
                ])
            }

            guard isConfiguredForCurrentApp, isServiceLoaded else {
                try? removeLaunchAgentIfPresent()
                throw NSError(domain: "MacSwitchLoginItem", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Could not verify the Start at Login launch agent."
                ])
            }
        } else {
            _ = bootout()
            try removeLaunchAgentIfPresent()
            guard configuredProgramArguments == nil else {
                throw NSError(domain: "MacSwitchLoginItem", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Could not remove the Start at Login launch agent."
                ])
            }
            guard !launchAgentServiceLoaded else {
                throw NSError(domain: "MacSwitchLoginItem", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Could not unload the Start at Login launch service."
                ])
            }
        }
    }

    private static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    private static var launchctlDomain: String {
        "gui/\(getuid())"
    }

    private static var launchAgentServiceLoaded: Bool {
        launchctlPrint().status == 0
    }

    private static var expectedProgramArguments: [String] {
        if Bundle.main.bundleURL.pathExtension == "app" {
            return ["/usr/bin/open", Bundle.main.bundleURL.path]
        }
        if let executable = Bundle.main.executablePath, !executable.isEmpty {
            return [executable]
        }
        return []
    }

    private static var configuredProgramArguments: [String]? {
        guard let plist = launchAgentPlist,
              let arguments = plist["ProgramArguments"] as? [String],
              !arguments.isEmpty
        else { return nil }
        return arguments
    }

    private static var launchAgentPlist: [String: Any]? {
        guard let data = try? Data(contentsOf: launchAgentURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["Label"] as? String == label
        else { return nil }
        return plist
    }

    private static var launchAgentPlistIsCurrent: Bool {
        guard let plist = launchAgentPlist else { return false }
        return plist["ProgramArguments"] as? [String] == expectedProgramArguments
            && plist["RunAtLoad"] as? Bool == true
            && plist["KeepAlive"] as? Bool == false
            && plist["LimitLoadToSessionType"] as? String == "Aqua"
    }

    private static func makePlistData() throws -> Data {
        let dict: [String: Any] = [
            "Label": label,
            "ProgramArguments": expectedProgramArguments,
            "LimitLoadToSessionType": "Aqua",
            "RunAtLoad": true,
            "KeepAlive": false
        ]
        return try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    private static func launchctlPrint() -> (status: Int32, output: String, error: String) {
        ProcessRunner.run("/bin/launchctl", ["print", "\(launchctlDomain)/\(label)"], timeout: 5)
    }

    private static func bootstrap() -> (status: Int32, output: String, error: String) {
        ProcessRunner.run("/bin/launchctl", ["bootstrap", launchctlDomain, launchAgentURL.path], timeout: 5)
    }

    private static func bootstrapWithLoadedServiceRecovery() -> (status: Int32, output: String, error: String) {
        var result = bootstrap()
        if result.status != 0 && isAlreadyLoaded(result) {
            _ = bootout()
            result = bootstrap()
        }
        return result
    }

    private static func isAlreadyLoaded(_ result: (status: Int32, output: String, error: String)) -> Bool {
        combinedOutput(result).localizedCaseInsensitiveContains("service already loaded")
            || combinedOutput(result).localizedCaseInsensitiveContains("already bootstrapped")
    }

    private static func combinedOutput(_ result: (status: Int32, output: String, error: String)) -> String {
        "\(result.output)\n\(result.error)"
    }

    @discardableResult
    private static func bootout() -> (status: Int32, output: String, error: String) {
        let serviceResult = ProcessRunner.run("/bin/launchctl", ["bootout", "\(launchctlDomain)/\(label)"], timeout: 5)
        if serviceResult.status == 0 {
            return serviceResult
        }
        return ProcessRunner.run("/bin/launchctl", ["bootout", launchctlDomain, launchAgentURL.path], timeout: 5)
    }

    private static func removeLaunchAgentIfPresent() throws {
        if FileManager.default.fileExists(atPath: launchAgentURL.path) {
            try FileManager.default.removeItem(at: launchAgentURL)
        }
    }

    private static func removeLegacyLaunchAgentIfPresent() throws {
        guard FileManager.default.fileExists(atPath: launchAgentURL.path) || launchAgentServiceLoaded else {
            return
        }
        _ = bootout()
        try removeLaunchAgentIfPresent()
        guard !launchAgentServiceLoaded else {
            throw NSError(domain: "MacSwitchLoginItem", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Could not unload the legacy Start at Login launch service."
            ])
        }
    }
}
