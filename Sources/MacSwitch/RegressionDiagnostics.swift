import AppKit
import Carbon
import CoreGraphics
import CoreLocation
import Foundation
import IOBluetooth

enum RegressionDiagnostics {
    static func runSafe() -> Int32 {
        var reporter = SelfTestReporter()

        reporter.section("Bundle")
        checkBundleMetadata(&reporter)
        checkAppIcon(&reporter)

        reporter.section("System dependencies")
        checkExecutableDependencies(&reporter)
        checkLockScreenSupport(&reporter)
        checkDisplays(&reporter)

        reporter.section("Runtime safeguards")
        checkProcessTimeout(&reporter)
        checkLargeProcessOutput(&reporter)
        checkScreenCleanExitEvents(&reporter)
        checkDashboardReorderGeometry(&reporter)
        checkNightShiftStatePolicy(&reporter)
        checkHandoffStatePolicy(&reporter)
        checkSystemSettingsURLs(&reporter)
        checkBluetoothAudioSelection(&reporter)
        checkMicrophoneVolumeRestoreIsolation(&reporter)
        checkSunScheduleDateAlignment(&reporter)
        checkShortcutValidation(&reporter)
        checkDoNotDisturbShortcutStatus(&reporter)
        checkActionSafetyPreferences(&reporter)
        checkEjectDiskExclusions(&reporter)
        checkModeSafety(&reporter)

        reporter.section("Default layout")
        checkDefaultVisibility(&reporter)

        reporter.section("Login item")
        checkLoginItem(&reporter)

        reporter.section("Switch snapshots")
        checkSnapshots(&reporter)

        reporter.finish()
        return reporter.hasFailures ? 1 : 0
    }

    private static func checkBundleMetadata(_ reporter: inout SelfTestReporter) {
        let info = bundledInfoDictionary()
        let requiredInfoKeys = [
            "CFBundleIdentifier",
            "CFBundleIconFile",
            "CFBundleName",
            "NSAppleEventsUsageDescription",
            "NSBluetoothAlwaysUsageDescription",
            "NSInputMonitoringUsageDescription",
            "NSLocationWhenInUseUsageDescription"
        ]

        for key in requiredInfoKeys {
            let value = info[key] as? String
            reporter.check(value?.isEmpty == false, "\(key) present")
        }

        reporter.check(info["CFBundleExecutable"] as? String == "MacSwitch", "CFBundleExecutable matches binary name")
        reporter.check(info["CFBundlePackageType"] as? String == "APPL", "CFBundlePackageType is APPL")
        reporter.check(info["LSApplicationCategoryType"] as? String == "public.app-category.utilities", "app category is Utilities")
        reporter.check(info["LSMinimumSystemVersion"] as? String == "14.0", "minimum macOS version is explicit")
        reporter.check(info["LSUIElement"] as? Bool == true, "app is configured as a menu bar accessory")
    }

    private static func checkAppIcon(_ reporter: inout SelfTestReporter) {
        let info = bundledInfoDictionary()
        guard let rawName = info["CFBundleIconFile"] as? String,
              !rawName.isEmpty
        else {
            reporter.fail("app icon declared")
            return
        }

        let iconFileName = rawName.hasSuffix(".icns") ? rawName : "\(rawName).icns"
        let fileManager = FileManager.default
        let cwd = URL(fileURLWithPath: fileManager.currentDirectoryPath)
        let candidateDirectories = [
            Bundle.main.resourceURL,
            cwd.appendingPathComponent("Resources", isDirectory: true),
            cwd.appendingPathComponent("Build/Mac Switch.app/Contents/Resources", isDirectory: true)
        ].compactMap { $0 }

        let exists = candidateDirectories.contains {
            fileManager.fileExists(atPath: $0.appendingPathComponent(iconFileName).path)
        }
        reporter.check(exists, "\(iconFileName) bundled")
    }

    private static func checkLoginItem(_ reporter: inout SelfTestReporter) {
        let summary = LoginItemManager.diagnosticSummary
        reporter.check(summary.contains("backend="), "Start at Login diagnostic includes backend")
        reporter.check(summary.contains("status="), "Start at Login diagnostic includes registration status")
        reporter.check(summary.contains("schema="), "Start at Login diagnostic includes launch agent schema")
        reporter.check(summary.contains("service="), "Start at Login diagnostic includes service load state")
        reporter.check(summary.contains("current="), "Start at Login diagnostic includes current app match")
        if LoginItemManager.needsUserApproval {
            reporter.pass("Start at Login pending approval: \(summary)")
        } else if LoginItemManager.isEnabled {
            let state = LoginItemManager.needsRepair ? "enabled, needs repair" : "enabled"
            reporter.pass("Start at Login \(state): \(summary)")
        } else {
            reporter.pass("Start at Login disabled: \(summary)")
        }
    }

    private static func bundledInfoDictionary() -> [String: Any] {
        if let info = Bundle.main.infoDictionary, info["CFBundleIdentifier"] != nil {
            return info
        }

        let fileManager = FileManager.default
        let candidates = [
            URL(fileURLWithPath: fileManager.currentDirectoryPath)
                .appendingPathComponent("Resources/Info.plist"),
            URL(fileURLWithPath: fileManager.currentDirectoryPath)
                .appendingPathComponent("Build/Mac Switch.app/Contents/Info.plist")
        ]

        for url in candidates where fileManager.fileExists(atPath: url.path) {
            if let data = try? Data(contentsOf: url),
               let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                return plist
            }
        }

        return Bundle.main.infoDictionary ?? [:]
    }

    private static func checkExecutableDependencies(_ reporter: inout SelfTestReporter) {
        let paths = [
            "/usr/bin/defaults",
            "/usr/bin/killall",
            "/usr/bin/osascript",
            "/usr/bin/pgrep",
            "/usr/bin/pmset",
            "/usr/bin/shortcuts",
            "/bin/sh",
            "/bin/sleep",
            "/bin/launchctl"
        ]

        for path in paths {
            reporter.check(FileManager.default.isExecutableFile(atPath: path), "\(path) executable")
        }
    }

    private static func checkLockScreenSupport(_ reporter: inout SelfTestReporter) {
        let path = "/System/Library/PrivateFrameworks/login.framework/login"
        let symbolAvailable: Bool
        if let handle = dlopen(path, RTLD_LAZY) {
            symbolAvailable = dlsym(handle, "SACLockScreenImmediate") != nil
        } else {
            symbolAvailable = false
        }
        if symbolAvailable {
            reporter.pass("lock screen immediate framework available")
        } else {
            reporter.pass("lock screen will use System Events fallback")
        }
    }

    private static func checkDisplays(_ reporter: inout SelfTestReporter) {
        var count: UInt32 = 0
        let countResult = CGGetOnlineDisplayList(0, nil, &count)
        reporter.check(countResult == .success && count > 0, "online display list available")
        guard countResult == .success && count > 0 else { return }

        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let listResult = CGGetOnlineDisplayList(count, &ids, &count)
        reporter.check(listResult == .success, "online displays enumerated")

        let displays = ids.prefix(Int(count))
        reporter.check(displays.contains { CGDisplayIsMain($0) != 0 }, "main display detected")

        for displayID in displays {
            let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
            let modes = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode]
            reporter.check(modes?.isEmpty == false, "display \(displayID) modes available")
        }
    }

    private static func checkProcessTimeout(_ reporter: inout SelfTestReporter) {
        let started = Date()
        let result = ProcessRunner.run("/bin/sleep", ["2"], timeout: 0.1)
        let elapsed = Date().timeIntervalSince(started)
        reporter.check(result.status == 124 && elapsed < 1.5, "external command timeout terminates stalled commands")
    }

    private static func checkLargeProcessOutput(_ reporter: inout SelfTestReporter) {
        let script = """
        i=0
        while [ "$i" -lt 3000 ]; do
            printf '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789\\n'
            i=$((i + 1))
        done
        """
        let started = Date()
        let result = ProcessRunner.run("/bin/sh", ["-c", script], timeout: 3)
        let elapsed = Date().timeIntervalSince(started)
        reporter.check(
            result.status == 0 && result.output.count > 150_000 && elapsed < 3,
            "external command output is drained while running"
        )
    }

    private static func checkScreenCleanExitEvents(_ reporter: inout SelfTestReporter) {
        let esc = InputLockPolicy.escapeKeyCode
        reporter.check(
            !ScreenCleanExitPolicy.requiresFailSafeExit(type: .leftMouseDown)
                && !ScreenCleanExitPolicy.requiresFailSafeExit(type: .leftMouseUp),
            "Screen Cleaning does not exit on mouse down"
        )
        var tap = EscapeHoldTracker()
        _ = tap.keyDown(esc, isRepeat: false, at: 0)
        tap.keyUp(esc)
        reporter.check(!tap.isComplete(at: 5), "Screen Cleaning does not exit on a short Esc press")
        var hold = EscapeHoldTracker()
        _ = hold.keyDown(esc, isRepeat: false, at: 0)
        _ = hold.keyDown(esc, isRepeat: true, at: 1)
        reporter.check(
            hold.isComplete(at: InputLockPolicy.escapeHoldDuration),
            "Screen Cleaning exits when Esc is held for 3 seconds"
        )
        var wipe = EscapeHoldTracker()
        _ = wipe.keyDown(esc, isRepeat: false, at: 0)
        _ = wipe.keyDown(0, isRepeat: false, at: 1)
        reporter.check(!wipe.isComplete(at: 5), "Screen Cleaning ignores Esc held with other keys")
        reporter.check(
            InputLockMode.screenClean.endsOnSpaceChange && !InputLockMode.keyboardOnly.endsOnSpaceChange,
            "only Screen Cleaning is set to end on a desktop switch"
        )
        reporter.check(
            InputLockPolicy.blocksSystemKey(subtype: 8, data1: 0)
                && !InputLockPolicy.blocksSystemKey(subtype: 8, data1: 6 << 16),
            "media keys are blocked and the power key is not"
        )
        reporter.check(
            ScreenCleanExitPolicy.requiresFailSafeExit(type: .tapDisabledByTimeout),
            "Screen Cleaning exits if the event tap is disabled"
        )
        reporter.check(
            ScreenCleanExitPolicy.requiresFailSafeExit(type: .tapDisabledByUserInput),
            "Screen Cleaning exits if input disables the event tap"
        )
        reporter.check(
            !ScreenCleanExitPolicy.requiresFailSafeExit(type: .mouseMoved),
            "Screen Cleaning ignores pointer movement"
        )
        reporter.check(
            InputLockPolicy.stallAction(silence: InputLockPolicy.stallReleaseAfter, showsOverlay: false) == .release
                && InputLockPolicy.stallAction(silence: InputLockPolicy.stallReleaseAfter, showsOverlay: true) == .none
                && InputLockPolicy.stallAction(silence: InputLockPolicy.stallTerminateAfter, showsOverlay: true) == .terminate,
            "stall policy releases Lock Keyboard and quits under the black screen"
        )
    }

    private static func checkDashboardReorderGeometry(_ reporter: inout SelfTestReporter) {
        let order: [SwitchKind] = [.keepAwake, .nightShift, .stageManager]
        let anchorFrame = CGRect(x: 7, y: 49, width: 312, height: 49)
        let completedFrames = DashboardReorderGeometry.completedFrames(
            orderedKinds: order,
            measuredFrames: [.nightShift: anchorFrame],
            rowHeights: [.keepAwake: 49, .nightShift: 49, .stageManager: 43],
            anchorKind: .nightShift
        )
        reporter.check(
            completedFrames.count == order.count,
            "dashboard reorder fills temporarily missing row geometry"
        )

        let dragState = DashboardDragState(
            kind: .keepAwake,
            initialOrder: order,
            frozenFrames: completedFrames,
            initialFrame: completedFrames[.keepAwake] ?? .zero,
            translationY: 100,
            targetIndex: 0
        )
        let targetIndex = DashboardReorderGeometry.insertionIndex(
            using: dragState,
            hysteresis: DashboardLayout.reorderHysteresis
        )
        let reordered = DashboardReorderGeometry.reorderedKinds(
            using: dragState.withTargetIndex(targetIndex)
        )
        reporter.check(
            reordered.count == order.count && Set(reordered) == Set(order) && reordered.last == .keepAwake,
            "dashboard reorder preserves every visible item"
        )
    }

    private static func checkNightShiftStatePolicy(_ reporter: inout SelfTestReporter) {
        func state(active: Bool, enabled: Bool) -> NightShiftState {
            NightShiftState(
                active: active,
                enabled: enabled,
                sunSchedulePermitted: true,
                scheduleMode: .off,
                schedule: .defaultSchedule,
                disableFlags: 0,
                available: true,
                supported: true,
                strength: 0.5,
                correlatedColorTemperature: 4_100
            )
        }

        reporter.check(
            NightShiftStatePolicy.mutations(toReach: true, from: state(active: true, enabled: false)) == [.setEnabled(true)],
            "Night Shift enables the current effect instead of toggling the master state"
        )
        reporter.check(
            NightShiftStatePolicy.mutations(toReach: true, from: state(active: false, enabled: false)) == [.setActive(true), .setEnabled(true)],
            "Night Shift repairs legacy inactive state before enabling"
        )
        reporter.check(
            NightShiftStatePolicy.mutations(toReach: false, from: state(active: true, enabled: true)) == [.setEnabled(false)],
            "Night Shift disables the effect without disabling future schedules"
        )

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let evening = calendar.date(from: DateComponents(year: 2026, month: 9, day: 27, hour: 23)) ?? Date()
        var scheduled = state(active: true, enabled: true)
        scheduled.scheduleMode = .custom
        reporter.check(
            NightShiftSchedulePlanner.subtitle(for: scheduled, now: evening, calendar: calendar) == "On until tomorrow 07:00",
            "Night Shift shows when macOS will end the current state"
        )
        scheduled.schedule = NightShiftAlwaysOn.schedule(resumingAt: NightShiftAlwaysOn.defaultResumeTime)
        reporter.check(
            NightShiftSchedulePreset.current(mode: .custom, schedule: scheduled.schedule) == .alwaysOn &&
                NightShiftSchedulePlanner.subtitle(for: scheduled, now: evening, calendar: calendar) == "Always on",
            "Night Shift recognizes the native Always On schedule"
        )
        let morning = calendar.date(byAdding: .hour, value: 10, to: evening) ?? evening
        let restorePoint = NightShiftRestorePoint(
            enabled: true,
            mode: .custom,
            schedule: .defaultSchedule,
            followsSchedule: true,
            overrideExpiry: nil
        )
        reporter.check(
            !restorePoint.desiredState(sunTimes: nil, at: morning, calendar: calendar),
            "Night Shift Mode restore follows the schedule instead of a stale state"
        )
    }

    private static func checkHandoffStatePolicy(_ reporter: inout SelfTestReporter) {
        reporter.check(
            HandoffStatePolicy.isEnabled(advertising: nil, receiving: nil),
            "Handoff treats missing preferences as the macOS default"
        )
        reporter.check(
            HandoffStatePolicy.isEnabled(advertising: true, receiving: true),
            "Handoff requires both advertising and receiving"
        )
        reporter.check(
            !HandoffStatePolicy.isEnabled(advertising: true, receiving: false),
            "Handoff reports a partial preference state as off"
        )
        if HandoffRuntimeCompatibility.verifiedMajorVersions.contains(
            ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        ) {
            reporter.check(
                HandoffRuntimeCompatibility.supportsCurrentSystem,
                "Handoff recognizes the current macOS preference and notification contract"
            )
        } else {
            reporter.check(
                !HandoffRuntimeCompatibility.supportsCurrentSystem,
                "Handoff stays disabled on unverified macOS versions"
            )
        }
    }

    private static func checkShortcutValidation(_ reporter: inout SelfTestReporter) {
        reporter.check(
            HotKeyShortcut.isValidGlobalShortcut(keyCode: 40, modifiers: UInt32(cmdKey | optionKey)),
            "shortcut validation accepts Command-Option shortcuts"
        )
        reporter.check(
            !HotKeyShortcut.isValidGlobalShortcut(keyCode: 40, modifiers: UInt32(cmdKey)),
            "shortcut validation rejects single-modifier shortcuts"
        )
        reporter.check(
            !HotKeyShortcut.isValidGlobalShortcut(keyCode: 0, modifiers: UInt32(cmdKey)),
            "shortcut validation rejects Command-A"
        )
        reporter.check(
            !HotKeyShortcut.isValidGlobalShortcut(keyCode: 1, modifiers: UInt32(shiftKey)),
            "shortcut validation rejects Shift-only shortcuts"
        )
        reporter.check(
            !HotKeyShortcut.isValidGlobalShortcut(keyCode: 53, modifiers: UInt32(cmdKey | optionKey)),
            "shortcut validation rejects reserved keys"
        )
    }

    private static func checkDoNotDisturbShortcutStatus(_ reporter: inout SelfTestReporter) {
        let installation = DoNotDisturbShortcuts.shared.installation()
        if let error = installation.error {
            reporter.pass("Shortcuts list failure is captured: \(error)")
        } else {
            reporter.pass("Shortcuts list status available")
        }
    }

    private static func checkActionSafetyPreferences(_ reporter: inout SelfTestReporter) {
        let defaults = InMemoryUserDefaults()

        for kind in ActionSafetyPreferences.protectedKinds.sorted(by: { $0.title < $1.title }) {
            reporter.check(
                ActionSafetyPreferences.confirmationRequired(for: kind, defaults: defaults),
                "\(kind.title) asks for confirmation by default"
            )
            ActionSafetyPreferences.setConfirmationRequired(false, for: kind, defaults: defaults)
            reporter.check(
                !ActionSafetyPreferences.confirmationRequired(for: kind, defaults: defaults),
                "\(kind.title) confirmation preference can be disabled"
            )
        }
    }

    private static func checkEjectDiskExclusions(_ reporter: inout SelfTestReporter) {
        let path = "/Volumes/MacSwitchSelfTest"
        let url = URL(fileURLWithPath: path)
        reporter.check(
            EjectDiskPreferences.isExcluded(url, excludedPaths: [path]),
            "Eject Disk exclusion matching works without writing preferences"
        )
        let simulatorRuntimeURL = URL(fileURLWithPath: "/Library/Developer/CoreSimulator/Volumes/iOS_SelfTest")
        reporter.check(
            EjectDiskPreferences.isExcluded(simulatorRuntimeURL, excludedPaths: []),
            "Eject Disk protects CoreSimulator runtime volumes by default"
        )
    }

    private static func checkModeSafety(_ reporter: inout SelfTestReporter) {
        reporter.check(
            !SwitchKind.screenClean.isModeEligible
                && !SwitchKind.lockKeyboard.isModeEligible
                && !SwitchKind.lowPowerMode.isModeEligible
                && !SwitchKind.energyMode.isModeEligible,
            "modes exclude blocking and lossy switches"
        )

        let now = Date()
        let futureEndDate = now.addingTimeInterval(300)
        let timedSession = ActiveSwitchModeSession(
            modeID: SwitchModeID(rawValue: "custom.self-test"),
            originalStates: [.keepAwake: true, .doNotDisturb: true],
            originalKeepAwakeEndDate: futureEndDate,
            originalDoNotDisturbEndDate: futureEndDate
        )
        reporter.check(
            timedSession.restorationState(for: .keepAwake, at: now) == true
                && timedSession.restorationState(for: .doNotDisturb, at: now) == true,
            "mode restoration preserves unexpired timed states"
        )
        reporter.check(
            timedSession.restorationState(for: .keepAwake, at: futureEndDate.addingTimeInterval(1)) == false
                && timedSession.restorationState(for: .doNotDisturb, at: futureEndDate.addingTimeInterval(1)) == false,
            "mode restoration does not revive expired timed states"
        )

        let retiredPresetIDs = ["presentation", "focus", "meeting", "cleanDesktop"]
            .map(SwitchModeID.init(rawValue:))
        reporter.check(
            retiredPresetIDs.allSatisfy { !$0.isCustom },
            "retired preset identifiers cannot enter the custom mode library"
        )
    }

    private static func checkSystemSettingsURLs(_ reporter: inout SelfTestReporter) {
        let urls = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth",
            "x-apple.systempreferences:com.apple.Bluetooth",
            "x-apple.systempreferences:com.apple.AirDrop-Handoff-Settings.extension",
            "x-apple.systempreferences:com.apple.Displays-Settings.extension",
            "x-apple.systempreferences:com.apple.Sound-Settings.extension",
            "x-apple.systempreferences:com.apple.Battery-Settings.extension",
            "x-apple.systempreferences:com.apple.Desktop-Settings.extension",
            "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices",
            "x-apple.systempreferences:com.apple.Focus-Settings.extension",
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        ]

        for url in urls {
            reporter.check(URL(string: url) != nil, "system settings URL is valid: \(url)")
        }
    }

    private static func checkBluetoothAudioSelection(_ reporter: inout SelfTestReporter) {
        let first = BluetoothAudioDeviceOption(
            address: "00-11-22-33-44-55",
            name: "Desk Headphones",
            isConnected: false,
            isAudioReady: false,
            isDefaultOutput: false
        )
        let second = BluetoothAudioDeviceOption(
            address: "AA-BB-CC-DD-EE-FF",
            name: "Travel Headphones",
            isConnected: false,
            isAudioReady: false,
            isDefaultOutput: false
        )
        let connected = BluetoothAudioDeviceOption(
            address: first.address,
            name: first.name,
            isConnected: true,
            isAudioReady: true,
            isDefaultOutput: true
        )

        reporter.check(
            BluetoothAudioPreferences.addressesMatch(first.address, "00:11:22:33:44:55"),
            "Bluetooth addresses match across separator formats"
        )
        reporter.check(
            BluetoothAudioPreferences.automaticTargetAddress(
                in: [first, second],
                lastAddress: second.address
            ) == second.address,
            "Bluetooth Automatic reuses the last successful device"
        )
        reporter.check(
            BluetoothAudioPreferences.automaticTargetAddress(
                in: [connected, second],
                lastAddress: second.address
            ) == connected.address,
            "Bluetooth Automatic prioritizes a connected audio output"
        )
        reporter.check(
            BluetoothAudioPreferences.automaticTargetAddress(
                in: [first, second],
                lastAddress: ""
            ) == nil,
            "Bluetooth Automatic rejects an ambiguous uninitialized target"
        )
        reporter.check(
            BluetoothAudioPreferences.automaticTargetAddress(in: [first], lastAddress: "") == first.address,
            "Bluetooth Automatic accepts a single paired output"
        )
        reporter.check(
            BluetoothAudioPreferences.isSupportedAudioOutput(
                major: Int(kBluetoothDeviceClassMajorAudio),
                minor: Int(kBluetoothDeviceClassMinorAudioHeadphones),
                name: "Headphones"
            ),
            "Bluetooth device filtering accepts headphones"
        )
        reporter.check(
            !BluetoothAudioPreferences.isSupportedAudioOutput(
                major: Int(kBluetoothDeviceClassMajorAudio),
                minor: Int(kBluetoothDeviceClassMinorAudioMicrophone),
                name: "Bluetooth Microphone"
            ),
            "Bluetooth device filtering rejects input-only devices"
        )
        reporter.check(
            !BluetoothAudioPreferences.isSupportedAudioOutput(
                major: Int(kBluetoothDeviceClassMajorAudio),
                minor: Int(kBluetoothDeviceClassMinorAudioHeadphones),
                name: "AirPods Pro - Find My"
            ),
            "Bluetooth device filtering rejects Find My companion records"
        )
    }

    private static func checkMicrophoneVolumeRestoreIsolation(_ reporter: inout SelfTestReporter) {
        let defaults = InMemoryUserDefaults()

        MicrophoneVolumeRestoreStore.save(0.35, for: "uid:desk", defaults: defaults)
        MicrophoneVolumeRestoreStore.save(0.8, for: "uid:travel", defaults: defaults)
        reporter.check(
            MicrophoneVolumeRestoreStore.volume(for: "uid:desk", defaults: defaults) == 0.35
                && MicrophoneVolumeRestoreStore.volume(for: "uid:travel", defaults: defaults) == 0.8,
            "microphone restore volumes stay isolated by input device"
        )

        MicrophoneVolumeRestoreStore.clear(for: "uid:desk", defaults: defaults)
        reporter.check(
            MicrophoneVolumeRestoreStore.volume(for: "uid:desk", defaults: defaults) == nil
                && MicrophoneVolumeRestoreStore.volume(for: "uid:travel", defaults: defaults) == 0.8,
            "clearing one microphone restore volume preserves other devices"
        )
    }

    private static func checkSunScheduleDateAlignment(_ reporter: inout SelfTestReporter) {
        var losAngeles = Calendar(identifier: .gregorian)
        losAngeles.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current

        let cases: [(String, Calendar, CLLocationCoordinate2D)] = [
            ("Los Angeles", losAngeles, CLLocationCoordinate2D(latitude: 34.0522, longitude: -118.2437)),
            ("Tokyo", tokyo, CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503))
        ]

        for testCase in cases {
            guard let date = testCase.1.date(from: DateComponents(year: 2026, month: 6, day: 21)),
                  let window = SolarCalculator.sunWindow(on: date, coordinate: testCase.2, calendar: testCase.1)
            else {
                reporter.fail("sun schedule calculates for \(testCase.0)")
                continue
            }
            let targetDay = testCase.1.startOfDay(for: date)
            reporter.check(
                testCase.1.startOfDay(for: window.sunrise) == targetDay
                    && testCase.1.startOfDay(for: window.sunset) == targetDay,
                "sun schedule aligns events to the requested local day for \(testCase.0)"
            )
        }

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let current = utc.date(from: DateComponents(year: 2026, month: 6, day: 21, hour: 23))
        let expected = utc.date(from: DateComponents(year: 2026, month: 6, day: 22, hour: 7))
        let next = current.flatMap {
            DarkModeSchedulePlanner.nextTransition(
                mode: .custom,
                start: .defaultDarkStart,
                end: .defaultDarkEnd,
                after: $0,
                calendar: utc
            )
        }
        reporter.check(next == expected, "dark mode schedule uses the next exact boundary across midnight")
        reporter.check(
            current.flatMap {
                DarkModeSchedulePlanner.nextTransition(
                    mode: .manual,
                    start: .defaultDarkStart,
                    end: .defaultDarkEnd,
                    after: $0,
                    calendar: utc
                )
            } == nil,
            "manual dark mode scheduling creates no background deadline"
        )
    }

    private static func checkDefaultVisibility(_ reporter: inout SelfTestReporter) {
        let defaults = Set(SwitchKind.allCases.filter(\.defaultEnabled))
        reporter.check(defaults.contains(.keepAwake), "default layout includes Keep Awake")
        reporter.check(defaults.contains(.stageManager), "default layout includes Stage Manager")
        reporter.check(defaults.contains(.darkMode), "default layout includes Dark Mode")
        reporter.check(!defaults.contains(.bluetoothAudio), "default layout hides Bluetooth Audio until configured")
        reporter.check(!defaults.contains(.doNotDisturb), "default layout hides Do Not Disturb until shortcuts are configured")
        reporter.check(!defaults.contains(.trueTone), "default layout hides device-dependent True Tone")
        reporter.check(!defaults.contains(.handoff), "default layout hides Handoff until selected")
    }

    private static func checkSnapshots(_ reporter: inout SelfTestReporter) {
        let controller = SystemSwitchController()
        for kind in SwitchKind.allCases {
            if kind == .bluetoothAudio {
                reporter.pass("Bluetooth Audio: skipped in safe self-test to avoid blocking system IPC")
                continue
            }
            if kind == .playMusic {
                reporter.pass("Play Music: skipped in safe self-test to avoid Automation prompts")
                continue
            }
            if kind == .chargeLimit {
                reporter.pass("Charge Limit: skipped in safe self-test to avoid blocking system IPC")
                continue
            }
            let snapshot = controller.snapshot(for: kind, keepAwakeDuration: .indefinitely)
            let state = snapshot.isAvailable ? "available" : "unavailable"
            let enabled = snapshot.isOn ? "on" : "off"
            var details = "\(kind.title): \(state), \(enabled)"
            if let subtitle = snapshot.subtitle, !subtitle.isEmpty {
                details += ", subtitle=present"
            }
            if let warning = snapshot.warning, !warning.isEmpty {
                details += ", warning=present"
            }
            reporter.pass(details)
        }
    }
}

private struct SelfTestReporter {
    private(set) var hasFailures = false

    mutating func section(_ title: String) {
        print("\n## \(title)")
    }

    mutating func check(_ condition: Bool, _ message: String) {
        if condition {
            pass(message)
        } else {
            fail(message)
        }
    }

    mutating func pass(_ message: String) {
        print("PASS \(message)")
    }

    mutating func fail(_ message: String) {
        hasFailures = true
        print("FAIL \(message)")
    }

    func finish() {
        print("\nResult: \(hasFailures ? "FAIL" : "PASS")")
    }
}
