import AppKit
import Foundation
import SwiftUI
import SleepHelperCore

extension Notification.Name {
    static let openMacSwitchPreferences = Notification.Name("openMacSwitchPreferences")
    static let showMacSwitchUpdate = Notification.Name("showMacSwitchUpdate")
    static let setMacSwitchPreferencesLayout = Notification.Name("setMacSwitchPreferencesLayout")
    static let resetMacSwitchDashboardTransientState = Notification.Name("resetMacSwitchDashboardTransientState")
    static let nightShiftStatusDidChange = Notification.Name("nightShiftStatusDidChange")
    static let bluetoothDeviceConnected = Notification.Name("IOBluetoothDeviceConnected")
    static let bluetoothDeviceDisconnected = Notification.Name("IOBluetoothDeviceDisconnected")
    static let quitMacSwitch = Notification.Name("quitMacSwitch")
}

enum SwitchKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case stageManager
    case hideWidgets
    case muteMicrophone
    case hideDesktopIcons
    case darkMode
    case keepAwake
    case screenSaver
    case bluetoothAudio
    case handoff
    case doNotDisturb
    case nightShift
    case trueTone
    case playMusic
    case showHiddenFiles
    case displaySleep
    case screenResolution
    case screenClean
    case lockKeyboard
    case lockScreen
    case xcodeClean
    case emptyTrash
    case ejectDisk
    case emptyPasteboard
    case hideWindows
    case hideDock
    case lowPowerMode
    case energyMode
    case chargeLimit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stageManager: return "Stage Manager"
        case .hideWidgets: return "Hide Widgets"
        case .muteMicrophone: return "Mute Microphone"
        case .hideDesktopIcons: return "Hide Desktop Icons"
        case .darkMode: return "Dark Mode"
        case .keepAwake: return "Keep Awake"
        case .screenSaver: return "Screen Saver"
        case .bluetoothAudio: return "Bluetooth Audio"
        case .handoff: return "Handoff"
        case .doNotDisturb: return "Do Not Disturb"
        case .nightShift: return "Night Shift"
        case .trueTone: return "True Tone"
        case .playMusic: return "Play Music"
        case .showHiddenFiles: return "Show Hidden Files"
        case .displaySleep: return "Display Sleep"
        case .screenResolution: return "Screen Resolution"
        case .screenClean: return "Screen Cleaning"
        case .lockKeyboard: return "Lock Keyboard"
        case .lockScreen: return "Lock Screen"
        case .xcodeClean: return "Xcode Cache Clean"
        case .emptyTrash: return "Empty Trash"
        case .ejectDisk: return "Eject Disk"
        case .emptyPasteboard: return "Empty Pasteboard"
        case .hideWindows: return "Hide Windows"
        case .hideDock: return "Hide Dock"
        case .lowPowerMode: return "Low Power Mode"
        case .energyMode: return "Energy Mode"
        case .chargeLimit: return "Charge Limit"
        }
    }

    var symbolName: String {
        switch self {
        case .stageManager: return "rectangle.3.group.fill"
        case .hideWidgets: return "rectangle.grid.2x2"
        case .muteMicrophone: return "mic.slash.fill"
        case .hideDesktopIcons: return "square.grid.3x3.square"
        case .darkMode: return "sun.max.fill"
        case .keepAwake: return "cup.and.saucer.fill"
        case .screenSaver: return "display"
        case .bluetoothAudio: return "headphones"
        case .handoff: return "arrow.left.arrow.right.circle.fill"
        case .doNotDisturb: return "moon.fill"
        case .nightShift: return "sun.max.fill"
        case .trueTone: return "sun.max.circle.fill"
        case .playMusic: return "music.note"
        case .showHiddenFiles: return "eye.fill"
        case .displaySleep: return "display.trianglebadge.exclamationmark"
        case .screenResolution: return "rectangle.inset.filled"
        case .screenClean: return "paintbrush.pointed.fill"
        case .lockKeyboard: return "keyboard.fill"
        case .lockScreen: return "lock.display"
        case .xcodeClean: return "hammer.fill"
        case .emptyTrash: return "trash.fill"
        case .ejectDisk: return "eject.fill"
        case .emptyPasteboard: return "doc.on.clipboard"
        case .hideWindows: return "macwindow.on.rectangle"
        case .hideDock: return "dock.rectangle"
        case .lowPowerMode: return "battery.25percent"
        case .energyMode: return "bolt.circle.fill"
        case .chargeLimit: return "battery.75percent"
        }
    }

    var isMomentaryAction: Bool {
        switch self {
        case .screenSaver, .displaySleep, .lockScreen, .xcodeClean, .emptyTrash, .ejectDisk, .emptyPasteboard, .hideWindows:
            return true
        default:
            return false
        }
    }

    var isModeEligible: Bool {
        switch self {
        case .stageManager, .hideWidgets, .muteMicrophone, .hideDesktopIcons,
             .darkMode, .keepAwake, .handoff, .doNotDisturb, .nightShift, .trueTone,
             .showHiddenFiles, .screenResolution, .hideDock:
            return true
        default:
            return false
        }
    }

    var defaultEnabled: Bool {
        switch self {
        case .stageManager, .hideDesktopIcons, .darkMode, .keepAwake,
             .screenSaver, .nightShift, .screenClean, .lockKeyboard:
            return true
        default:
            return false
        }
    }

    /// Do Not Disturb is hidden while its bundled Shortcuts helpers are removed.
    /// Charge Limit exists only where macOS has the charge limit it controls.
    var isOffered: Bool {
        switch self {
        case .doNotDisturb: return false
        case .chargeLimit: return ChargeLimitSupport.isOfferedOnThisMac
        default: return true
        }
    }
}

struct SwitchModeID: RawRepresentable, Hashable, Codable, Identifiable, Sendable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    var id: String { rawValue }

    static func custom() -> SwitchModeID {
        SwitchModeID(rawValue: "custom.\(UUID().uuidString.lowercased())")
    }

    var isCustom: Bool {
        rawValue.hasPrefix("custom.")
    }
}

struct SwitchModeDefinition: Identifiable, Codable, Equatable, Sendable {
    let id: SwitchModeID
    var title: String
    var subtitle: String
    var symbolName: String
    var items: [SwitchModeItem]

    var compactTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Mode" : trimmed
    }
}

struct SwitchModeItem: Codable, Equatable, Sendable {
    let kind: SwitchKind
    var targetIsOn: Bool
}

struct ActiveSwitchModeSession: Codable, Equatable, Sendable {
    var modeID: SwitchModeID
    private let rawOriginalStates: [String: Bool]
    let originalKeepAwakeEndDate: Date?
    let originalDoNotDisturbEndDate: Date?
    let originalNightShift: NightShiftRestorePoint?
    let originalDevices: [String: DeviceModeRestorePoint]?
    var phase: ModeSessionPhase?
    var attemptedKinds: [SwitchKind]?
    var pendingRestorationKinds: [SwitchKind]?
    var manuallyRecoveredKinds: [SwitchKind]?

    var needsRecovery: Bool { phase != .active }
    var legacyDeviceKinds: [SwitchKind] {
        originalKinds.filter { ($0 == .muteMicrophone || $0 == .screenResolution)
            && originalDevices?[$0.rawValue] == nil && !(manuallyRecoveredKinds ?? []).contains($0) }
    }

    init(
        modeID: SwitchModeID,
        originalStates: [SwitchKind: Bool],
        originalKeepAwakeEndDate: Date? = nil,
        originalDoNotDisturbEndDate: Date? = nil,
        originalNightShift: NightShiftRestorePoint? = nil,
        originalDevices: [String: DeviceModeRestorePoint]? = nil,
        phase: ModeSessionPhase = .active
    ) {
        self.modeID = modeID
        self.rawOriginalStates = Dictionary(uniqueKeysWithValues: originalStates.map { ($0.key.rawValue, $0.value) })
        self.originalKeepAwakeEndDate = originalKeepAwakeEndDate
        self.originalDoNotDisturbEndDate = originalDoNotDisturbEndDate
        self.originalNightShift = originalNightShift
        self.originalDevices = originalDevices
        self.phase = phase
        self.attemptedKinds = phase == .activating ? [] : nil
    }

    var originalKinds: [SwitchKind] {
        rawOriginalStates.keys.compactMap(SwitchKind.init(rawValue:))
    }

    func originalState(for kind: SwitchKind) -> Bool? {
        rawOriginalStates[kind.rawValue]
    }

    func restorationState(for kind: SwitchKind, at date: Date = Date()) -> Bool? {
        guard let originalState = originalState(for: kind) else { return nil }
        guard originalState else { return false }

        let endDate: Date?
        switch kind {
        case .keepAwake:
            endDate = originalKeepAwakeEndDate
        case .doNotDisturb:
            endDate = originalDoNotDisturbEndDate
        default:
            endDate = nil
        }
        return endDate.map { $0 > date } ?? true
    }

    func restorationEndDate(for kind: SwitchKind, at date: Date = Date()) -> Date? {
        guard restorationState(for: kind, at: date) == true else { return nil }
        switch kind {
        case .keepAwake:
            return originalKeepAwakeEndDate
        case .doNotDisturb:
            return originalDoNotDisturbEndDate
        default:
            return nil
        }
    }
}

enum KeepAwakeDuration: String, CaseIterable, Codable, Identifiable, Sendable {
    case indefinitely
    case fiveMinutes
    case fifteenMinutes
    case twentyFiveMinutes
    case thirtyMinutes
    case oneHour
    case twoHours
    case fiveHours
    case eightHours

    var id: String { rawValue }

    static var allCases: [KeepAwakeDuration] {
        [
            .indefinitely,
            .fiveMinutes,
            .fifteenMinutes,
            .twentyFiveMinutes,
            .thirtyMinutes,
            .oneHour,
            .twoHours,
            .fiveHours,
            .eightHours
        ]
    }

    var menuTitle: String {
        switch self {
        case .indefinitely: return "Indefinitely"
        case .fiveMinutes: return "5 Minutes"
        case .fifteenMinutes: return "15 Minutes"
        case .twentyFiveMinutes: return "25 Minutes"
        case .thirtyMinutes: return "30 Minutes"
        case .oneHour: return "1 Hour"
        case .twoHours: return "2 Hours"
        case .fiveHours: return "5 Hours"
        case .eightHours: return "8 Hours"
        }
    }

    var dashboardSubtitle: String {
        switch self {
        case .indefinitely: return "Activate indefinitely"
        default: return "Activate for \(menuTitle.lowercased())"
        }
    }

    var seconds: TimeInterval? {
        switch self {
        case .indefinitely: return nil
        case .fiveMinutes: return 5 * 60
        case .fifteenMinutes: return 15 * 60
        case .twentyFiveMinutes: return 25 * 60
        case .thirtyMinutes: return 30 * 60
        case .oneHour: return 60 * 60
        case .twoHours: return 2 * 60 * 60
        case .fiveHours: return 5 * 60 * 60
        case .eightHours: return 8 * 60 * 60
        }
    }
}

enum DoNotDisturbDuration: String, CaseIterable, Codable, Identifiable, Sendable {
    case indefinitely
    case fiveMinutes
    case fifteenMinutes
    case twentyFiveMinutes
    case thirtyMinutes
    case oneHour
    case twoHours
    case fiveHours
    case eightHours
    case tomorrow

    var id: String { rawValue }

    static var allCases: [DoNotDisturbDuration] {
        [
            .indefinitely,
            .fiveMinutes,
            .fifteenMinutes,
            .twentyFiveMinutes,
            .thirtyMinutes,
            .oneHour,
            .twoHours,
            .fiveHours,
            .eightHours,
            .tomorrow
        ]
    }

    var menuTitle: String {
        switch self {
        case .indefinitely: return "Indefinitely"
        case .fiveMinutes: return "5 Minutes"
        case .fifteenMinutes: return "15 Minutes"
        case .twentyFiveMinutes: return "25 Minutes"
        case .thirtyMinutes: return "30 Minutes"
        case .oneHour: return "1 Hour"
        case .twoHours: return "2 Hours"
        case .fiveHours: return "5 Hours"
        case .eightHours: return "8 Hours"
        case .tomorrow: return "Tomorrow"
        }
    }

    var dashboardSubtitle: String {
        switch self {
        case .indefinitely: return "Activate indefinitely"
        case .tomorrow: return "Activate until tomorrow"
        default: return "Activate for \(menuTitle.lowercased())"
        }
    }

    func endDate(from date: Date = Date(), calendar: Calendar = .current) -> Date? {
        switch self {
        case .indefinitely:
            return nil
        case .fiveMinutes:
            return date.addingTimeInterval(5 * 60)
        case .fifteenMinutes:
            return date.addingTimeInterval(15 * 60)
        case .twentyFiveMinutes:
            return date.addingTimeInterval(25 * 60)
        case .thirtyMinutes:
            return date.addingTimeInterval(30 * 60)
        case .oneHour:
            return date.addingTimeInterval(60 * 60)
        case .twoHours:
            return date.addingTimeInterval(2 * 60 * 60)
        case .fiveHours:
            return date.addingTimeInterval(5 * 60 * 60)
        case .eightHours:
            return date.addingTimeInterval(8 * 60 * 60)
        case .tomorrow:
            let startOfToday = calendar.startOfDay(for: date)
            return calendar.date(byAdding: .day, value: 1, to: startOfToday)
        }
    }
}

enum DarkModeScheduleMode: String, CaseIterable, Codable, Identifiable {
    case manual
    case custom
    case sunriseSunset

    var id: String { rawValue }

    var title: String {
        switch self {
        case .manual: return "Switch Manually"
        case .custom: return "Schedule From/To"
        case .sunriseSunset: return "Auto change from sunrise to sunset"
        }
    }
}

struct TimeOfDay: Codable, Equatable, Hashable, Sendable {
    var hour: Int
    var minute: Int

    static let defaultDarkStart = TimeOfDay(hour: 22, minute: 0)
    static let defaultDarkEnd = TimeOfDay(hour: 7, minute: 0)

    var minutesSinceMidnight: Int {
        hour * 60 + minute
    }

    var display: String {
        String(format: "%02d:%02d", hour, minute)
    }

    func contains(currentMinutes: Int, until end: TimeOfDay) -> Bool {
        let start = minutesSinceMidnight
        let finish = end.minutesSinceMidnight
        if start == finish {
            return true
        }
        if start < finish {
            return currentMinutes >= start && currentMinutes < finish
        }
        return currentMinutes >= start || currentMinutes < finish
    }
}

enum DarkModeSchedulePlanner {
    static func nextTransition(
        mode: DarkModeScheduleMode,
        start: TimeOfDay,
        end: TimeOfDay,
        sunWindows: [SunWindow] = [],
        after date: Date,
        calendar: Calendar
    ) -> Date? {
        switch mode {
        case .manual:
            return nil
        case .custom:
            guard start != end else { return nil }
            return [start, end]
                .compactMap { nextOccurrence(of: $0, after: date, calendar: calendar) }
                .min()
        case .sunriseSunset:
            return sunWindows
                .flatMap { [$0.sunrise, $0.sunset] }
                .filter { $0 > date }
                .min()
        }
    }

    private static func nextOccurrence(
        of time: TimeOfDay,
        after date: Date,
        calendar: Calendar
    ) -> Date? {
        calendar.nextDate(
            after: date,
            matching: DateComponents(hour: time.hour, minute: time.minute, second: 0),
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        )
    }
}

enum MenuBarIcon: String, CaseIterable, Codable, Identifiable {
    case switches
    case sliders
    case grid
    case power
    case command
    case sparkles

    var id: String { rawValue }

    var title: String {
        switch self {
        case .switches: return "Switches"
        case .sliders: return "Balance"
        case .grid: return "Tiles"
        case .power: return "Pulse"
        case .command: return "Orbit"
        case .sparkles: return "Spark"
        }
    }

    func templateImage(size: NSSize = NSSize(width: 18, height: 18)) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        defer {
            image.unlockFocus()
            image.isTemplate = true
            image.accessibilityDescription = "Mac Switch \(title)"
        }

        NSGraphicsContext.current?.shouldAntialias = true
        NSColor.black.setStroke()
        NSColor.black.setFill()

        let side = min(size.width, size.height)
        let offsetX = (size.width - side) / 2
        let offsetY = (size.height - side) / 2
        let strokeWidth = max(1.45, side * 0.095)

        func x(_ value: CGFloat) -> CGFloat { offsetX + value / 18 * side }
        func y(_ value: CGFloat) -> CGFloat { offsetY + value / 18 * side }
        func point(_ xValue: CGFloat, _ yValue: CGFloat) -> NSPoint {
            NSPoint(x: x(xValue), y: y(yValue))
        }
        func rect(_ xValue: CGFloat, _ yValue: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
            NSRect(x: x(xValue), y: y(yValue), width: width / 18 * side, height: height / 18 * side)
        }
        func path(_ configure: (NSBezierPath) -> Void) -> NSBezierPath {
            let path = NSBezierPath()
            path.lineWidth = strokeWidth
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            configure(path)
            return path
        }
        func stroke(_ path: NSBezierPath) {
            path.lineWidth = strokeWidth
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
        func roundedRect(_ rect: NSRect, radius: CGFloat, filled: Bool = false) {
            let path = NSBezierPath(roundedRect: rect, xRadius: radius / 18 * side, yRadius: radius / 18 * side)
            filled ? path.fill() : stroke(path)
        }
        func oval(_ rect: NSRect, filled: Bool = false) {
            let path = NSBezierPath(ovalIn: rect)
            filled ? path.fill() : stroke(path)
        }
        func line(from start: NSPoint, to end: NSPoint) {
            stroke(path {
                $0.move(to: start)
                $0.line(to: end)
            })
        }
        func diamond(centerX: CGFloat, centerY: CGFloat, radius: CGFloat, filled: Bool = false) {
            let path = path {
                $0.move(to: point(centerX, centerY + radius))
                $0.line(to: point(centerX + radius, centerY))
                $0.line(to: point(centerX, centerY - radius))
                $0.line(to: point(centerX - radius, centerY))
                $0.close()
            }
            filled ? path.fill() : stroke(path)
        }

        switch self {
        case .switches:
            roundedRect(rect(8.0, 3.2, 2.0, 11.6), radius: 1.0, filled: true)
            roundedRect(rect(3.0, 4.1, 7.4, 3.6), radius: 1.8)
            roundedRect(rect(7.6, 10.3, 7.4, 3.6), radius: 1.8)
            oval(rect(4.0, 5.0, 1.8, 1.8), filled: true)
            oval(rect(12.2, 11.2, 1.8, 1.8), filled: true)
        case .sliders:
            roundedRect(rect(4.9, 3.1, 2.4, 11.8), radius: 1.2)
            roundedRect(rect(10.7, 3.1, 2.4, 11.8), radius: 1.2)
            oval(rect(3.6, 9.7, 5.0, 5.0), filled: true)
            oval(rect(9.4, 4.2, 5.0, 5.0), filled: true)
        case .grid:
            roundedRect(rect(3.1, 3.1, 4.5, 4.5), radius: 1.0)
            roundedRect(rect(10.4, 3.1, 4.5, 4.5), radius: 1.0)
            roundedRect(rect(3.1, 10.4, 4.5, 4.5), radius: 1.0)
            roundedRect(rect(10.4, 10.4, 4.5, 4.5), radius: 1.0, filled: true)
        case .power:
            oval(rect(4.7, 4.7, 8.6, 8.6))
            line(from: point(2.8, 9.0), to: point(5.1, 9.0))
            line(from: point(12.9, 9.0), to: point(15.2, 9.0))
            line(from: point(9.0, 12.9), to: point(9.0, 15.2))
            oval(rect(8.0, 8.0, 2.0, 2.0), filled: true)
        case .command:
            oval(rect(7.2, 7.2, 3.6, 3.6), filled: true)
            let arcA = path {
                $0.appendArc(
                    withCenter: point(9.0, 9.0),
                    radius: 6.1 / 18 * side,
                    startAngle: 18,
                    endAngle: 158
                )
            }
            stroke(arcA)
            let arcB = path {
                $0.appendArc(
                    withCenter: point(9.0, 9.0),
                    radius: 6.1 / 18 * side,
                    startAngle: 198,
                    endAngle: 338
                )
            }
            stroke(arcB)
            oval(rect(12.5, 12.0, 2.2, 2.2), filled: true)
            oval(rect(3.3, 3.8, 2.2, 2.2), filled: true)
        case .sparkles:
            diamond(centerX: 8.2, centerY: 10.4, radius: 4.1)
            diamond(centerX: 13.7, centerY: 5.1, radius: 1.8, filled: true)
            diamond(centerX: 4.0, centerY: 4.9, radius: 1.3, filled: true)
            line(from: point(12.8, 12.9), to: point(14.4, 14.5))
        }

        return image
    }
}

struct SwitchSnapshot: Equatable, Sendable {
    var isOn: Bool
    var isAvailable: Bool
    var subtitle: String?
    var warning: String?
    /// The numeric setting behind a switch that has one, such as the charge limit percent.
    var level: Int? = nil

    static let off = SwitchSnapshot(isOn: false, isAvailable: true, subtitle: nil, warning: nil)
}

enum ActionSafetyPreferences {
    private static let confirmationKeys: [SwitchKind: String] = [
        .emptyTrash: "switch.safety.confirmEmptyTrash",
        .emptyPasteboard: "switch.safety.confirmEmptyPasteboard",
        .xcodeClean: "switch.safety.confirmXcodeClean",
        .ejectDisk: "switch.safety.confirmEjectDisk"
    ]

    static let protectedKinds: Set<SwitchKind> = Set(confirmationKeys.keys)

    static func confirmationRequired(for kind: SwitchKind, defaults: UserDefaults = .standard) -> Bool {
        guard let key = confirmationKeys[kind] else { return false }
        return defaults.object(forKey: key) as? Bool ?? true
    }

    static func setConfirmationRequired(_ required: Bool, for kind: SwitchKind, defaults: UserDefaults = .standard) {
        guard let key = confirmationKeys[kind] else { return }
        defaults.set(required, forKey: key)
    }

    static func confirmationTitle(for kind: SwitchKind) -> String {
        switch kind {
        case .emptyTrash:
            return "Empty Trash?"
        case .emptyPasteboard:
            return "Clear Pasteboard?"
        case .xcodeClean:
            return "Clean Xcode DerivedData?"
        case .ejectDisk:
            return "Eject Disks?"
        default:
            return "Run \(kind.title)?"
        }
    }

    static func confirmationMessage(for kind: SwitchKind, snapshot: SwitchSnapshot? = nil) -> String {
        switch kind {
        case .emptyTrash:
            return snapshot?.isAvailable == false
                ? "Trash is already empty."
                : "This will permanently empty \(snapshot?.subtitle ?? "the current contents") from Trash using Finder."
        case .emptyPasteboard:
            return snapshot?.isAvailable == false
                ? "The pasteboard is already empty."
                : "This will clear \(snapshot?.subtitle ?? "the current pasteboard contents"). Clipboard contents cannot be restored by Mac Switch."
        case .xcodeClean:
            return "This removes Xcode DerivedData build caches. Xcode will recreate needed files, but the next build can take longer."
        case .ejectDisk:
            return snapshot?.isAvailable == false
                ? "No ejectable disks are currently included."
                : "This will eject \(snapshot?.subtitle ?? "the included removable disks") that are not excluded in settings."
        default:
            return "\(kind.title) will run now."
        }
    }

    static func confirmationButtonTitle(for kind: SwitchKind) -> String {
        switch kind {
        case .emptyTrash:
            return "Empty Trash"
        case .emptyPasteboard:
            return "Clear Pasteboard"
        case .xcodeClean:
            return "Clean"
        case .ejectDisk:
            return "Eject"
        default:
            return "Run"
        }
    }
}

@MainActor
final class SwitchStore: ObservableObject {
    private static let customizationDefaultsVersion = 2
    private static let legacyRemovedBuiltInModeIDsKey = "switch.modes.removedBuiltIn"
    private static let legacyPresetModeIDs: Set<SwitchModeID> = [
        SwitchModeID(rawValue: "presentation"),
        SwitchModeID(rawValue: "focus"),
        SwitchModeID(rawValue: "meeting"),
        SwitchModeID(rawValue: "cleanDesktop")
    ]
    private static let legacyDefaultEnabledKinds: Set<SwitchKind> = [
        .hideDesktopIcons,
        .darkMode,
        .keepAwake,
        .screenSaver,
        .bluetoothAudio,
        .doNotDisturb,
        .nightShift,
        .trueTone,
        .screenClean
    ]

    @Published var orderedKinds: [SwitchKind] {
        didSet { saveOrder() }
    }

    @Published var enabledKinds: Set<SwitchKind> {
        didSet { saveEnabledKinds() }
    }

    @Published var enabledModeIDs: Set<SwitchModeID> {
        didSet { saveEnabledModeIDs() }
    }

    @Published var activeModeSessions: [SwitchModeID: ActiveSwitchModeSession] {
        didSet { saveActiveModeSessions() }
    }

    @Published var customModes: [SwitchModeDefinition] {
        didSet { saveCustomModes() }
    }

    @Published var shortcuts: [SwitchKind: HotKeyShortcut] {
        didSet {
            saveShortcuts()
            registerShortcuts()
        }
    }

    @Published var snapshots: [SwitchKind: SwitchSnapshot] = [:] {
        didSet { adoptSystemChargeLimitIfNeeded() }
    }
    lazy var nightShiftSettings = NightShiftSettingsModel(store: self)

    /// The level the Charge Limit switch applies. It follows the system's own setting
    /// whenever that changes elsewhere, so the two never disagree for long.
    @Published private(set) var chargeLimitLevel: Int
    private var chargeLimitApplyWorkItem: DispatchWorkItem?
    private var chargeLimitEditPending = false
    private var chargeLimitAdoptionHold = Date.distantPast
    /// The password dialog that installs the helper is open.
    @Published private(set) var privilegedHelperInstalling = false
    /// Bumped when the helper is installed or removed, so settings panels re-read its state.
    @Published private(set) var privilegedHelperRevision = 0
    /// The installed helper could not replace itself after an app update; the password install can.
    @Published private(set) var privilegedHelperNeedsUpdate = false
    private var privilegedHelperInstallCompletions: [@MainActor @Sendable (Bool) -> Void] = []
    /// What to send once the helper is installed: a level, or nil to turn the limit off.
    /// The outer nil means nothing is waiting.
    private var chargeLimitRequestAwaitingHelper: Int?? = nil
    nonisolated static let privilegedHelperUpdateFailedMessage = "Mac Switch could not update its helper. Open Keep Awake settings and choose Update Helper."
    /// False on a macOS where Charge Limit can only turn an existing limit off.
    var chargeLimitAcceptsLevels: Bool { controller.chargeLimitAcceptsLevels }
    static let chargeLimitAuthorizationPrompt = "Enter your password to finish setup"
    private var chargeLimitFollowUpGeneration = 0

    @Published private(set) var keepAwakeDuration: KeepAwakeDuration
    @Published private(set) var keepAwakeWhenLidClosed: Bool
    private var pendingKeepAwakeLidChange: (previousValue: Bool, endDate: Date?)?

    @Published var doNotDisturbDuration: DoNotDisturbDuration {
        didSet {
            defaults.set(doNotDisturbDuration.rawValue, forKey: DefaultsKey.doNotDisturbDuration)
            if snapshots[.doNotDisturb]?.isOn == true {
                updateDoNotDisturbExpiration(enabled: true)
            }
            refresh(.doNotDisturb)
        }
    }

    @Published var darkModeScheduleMode: DarkModeScheduleMode {
        didSet {
            defaults.set(darkModeScheduleMode.rawValue, forKey: DefaultsKey.darkModeScheduleMode)
            if darkModeScheduleMode == .sunriseSunset {
                requestDarkModeLocation()
            }
            reconcileDarkModeSchedule()
            refresh(.darkMode)
        }
    }

    @Published var darkModeScheduleStart: TimeOfDay {
        didSet {
            saveTimeOfDay(darkModeScheduleStart, forKey: DefaultsKey.darkModeScheduleStart)
            reconcileDarkModeSchedule()
            refresh(.darkMode)
        }
    }

    @Published var darkModeScheduleEnd: TimeOfDay {
        didSet {
            saveTimeOfDay(darkModeScheduleEnd, forKey: DefaultsKey.darkModeScheduleEnd)
            reconcileDarkModeSchedule()
            refresh(.darkMode)
        }
    }

    @Published var menuBarIcon: MenuBarIcon {
        didSet { defaults.set(menuBarIcon.rawValue, forKey: DefaultsKey.menuBarIcon) }
    }

    @Published var appLanguage: AppLanguage {
        didSet { defaults.set(appLanguage.rawValue, forKey: DefaultsKey.appLanguage) }
    }

    @Published var startAtLogin: Bool {
        didSet {
            updateStartAtLoginIfNeeded(startAtLogin)
        }
    }

    @Published var lastError: String?
    @Published var darkModeLocationStatus: String = "Location is not available"
    @Published var preferredPreferencesTab: String = "general"
    @Published var preferredCustomizeKind: SwitchKind?
    @Published private(set) var actionsInProgress: Set<SwitchKind> = []
    @Published private(set) var actionsPreparing: Set<SwitchKind> = []
    @Published private(set) var activeModeOperationID: SwitchModeID?
    @Published private(set) var pendingCustomModeDeletionID: SwitchModeID?
    @Published private(set) var isRefreshing = false
    @Published private(set) var isUpdatingStartAtLogin = false
    @Published private(set) var startAtLoginNeedsRepair = false
    @Published private(set) var startAtLoginNeedsApproval = false

    private let defaults: UserDefaults
    private let controller: any SystemSwitchControlling
    private let sunScheduleProvider: SunScheduleProvider
    private let shortcutManager = GlobalShortcutManager()
    private let refreshQueue = DispatchQueue(label: "com.maxyu.macswitch.snapshot-refresh", qos: .utility)
    private let actionQueue = DispatchQueue(label: "com.maxyu.macswitch.switch-actions", qos: .userInitiated)
    private var resourceActionQueues: [String: DispatchQueue] = [:]

    private func actionQueue(for kind: SwitchKind) -> DispatchQueue {
        let resource: String
        switch kind {
        case .lowPowerMode, .energyMode: resource = "power-mode"
        case .hideDesktopIcons, .showHiddenFiles: resource = "finder"
        case .stageManager, .hideWidgets, .hideDock: resource = "dock"
        default: resource = kind.rawValue
        }
        if let queue = resourceActionQueues[resource] { return queue }
        let queue = DispatchQueue(label: "com.maxyu.macswitch.action.\(resource)", qos: .userInitiated)
        resourceActionQueues[resource] = queue
        return queue
    }
    private var snapshotVersions: [SwitchKind: Int] = [:]
    private var actionVersions: [SwitchKind: Int] = [:]
    private var refreshInFlight = false
    private var pendingRefreshKinds: Set<SwitchKind> = []
    private var isApplyingStartAtLoginState = false
    private var startAtLoginStatusRefreshInFlight = false
    private var darkModeScheduleEnforcementInFlight = false
    private var doNotDisturbExpirationEnforcementInFlight = false
    private var darkModeScheduleWorkItem: DispatchWorkItem?
    private var darkModeScheduleGeneration = 0
    private var doNotDisturbExpirationWorkItem: DispatchWorkItem?
    private var legacyPresetRestorationWorkItem: DispatchWorkItem?
    private var scheduledFollowUpRefreshes: Set<SwitchKind> = []
    private var pendingHideAfterDeactivation: Set<SwitchKind> = []
    private var keepAwakeRestoreEndDate: Date?
    private var modeReservedKinds: Set<SwitchKind> = []
    private var runtimeNotificationObservers: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    private var modeErrorMessage: String?

    private struct ModeStep: Sendable {
        let kind: SwitchKind
        let targetIsOn: Bool
        let endDate: Date?
        let forcesIndefiniteDuration: Bool
        var nightShift: NightShiftModeAction? = nil
        var device: DeviceModeRestorePoint? = nil
        var restoresDevice = false
    }

    // A temporary Night Shift change ends at the next scheduled time, so Modes hold the state
    // through the schedule and restore the exact schedule they replaced.
    private enum NightShiftModeAction: Sendable {
        case hold
        case restore(NightShiftRestorePoint)
    }

    private struct ModeStepFailure: Sendable {
        let kind: SwitchKind
        let message: String
    }

    private enum HidePreparationResult {
        case readyToHide
        case waitingForDeactivation
        case blocked
    }

    var visibleKinds: [SwitchKind] {
        Self.normalizedOrder(orderedKinds).filter { $0.isOffered && enabledKinds.contains($0) }
    }

    var visibleModes: [SwitchModeDefinition] {
        customModes.filter { enabledModeIDs.contains($0.id) || activeModeSessions[$0.id] != nil }
    }

    var effectiveLanguage: AppLanguage {
        appLanguage.effectiveLanguage
    }

    init(
        controller: any SystemSwitchControlling = SystemSwitchController(),
        defaults: UserDefaults = .standard,
        enableRuntimeServices: Bool = true
    ) {
        self.defaults = defaults
        self.controller = controller
        self.sunScheduleProvider = SunScheduleProvider(defaults: defaults)

        let storedOrder = defaults.stringArray(forKey: DefaultsKey.order)?
            .compactMap(SwitchKind.init(rawValue:))
        let fullDefaultOrder = SwitchKind.allCases
        let missingKinds: [SwitchKind]
        if let storedOrder, !storedOrder.isEmpty {
            let storedUnique = Self.deduplicatedKinds(storedOrder)
            let storedSet = Set(storedUnique)
            let missing = fullDefaultOrder.filter { !storedSet.contains($0) }
            orderedKinds = storedUnique + missing
            missingKinds = missing
        } else {
            orderedKinds = fullDefaultOrder
            missingKinds = []
        }

        let storedEnabled = defaults.stringArray(forKey: DefaultsKey.enabledKinds)?
            .compactMap(SwitchKind.init(rawValue:))
        if let storedEnabled, !storedEnabled.isEmpty {
            var updated = Set(storedEnabled)
            for kind in missingKinds where kind.defaultEnabled {
                updated.insert(kind)
            }
            updated = Self.migratedEnabledKindsIfNeeded(updated, defaults: defaults)
            enabledKinds = updated
        } else {
            enabledKinds = Set(fullDefaultOrder.filter(\.defaultEnabled))
        }
        defaults.set(Self.customizationDefaultsVersion, forKey: DefaultsKey.customizationDefaultsVersion)

        let loadedCustomModes = Self.loadCustomModes(from: defaults)
        customModes = loadedCustomModes

        defaults.removeObject(forKey: Self.legacyRemovedBuiltInModeIDsKey)

        let customModeIDs = Set(loadedCustomModes.map(\.id))
        let modesWithSwitches = Set(loadedCustomModes.filter { !$0.items.isEmpty }.map(\.id))
        let storedModeIDs = defaults.stringArray(forKey: DefaultsKey.enabledModeIDs)?
            .map(SwitchModeID.init(rawValue:))
        enabledModeIDs = Set(storedModeIDs ?? []).intersection(modesWithSwitches)
        activeModeSessions = Self.loadActiveModeSessions(
            from: defaults,
            validModeIDs: customModeIDs.union(Self.legacyPresetModeIDs)
        )

        shortcuts = Self.loadShortcuts(from: defaults)

        chargeLimitLevel = ChargeLimitPreferences.storedLevel(in: defaults)

        let durationRaw = defaults.string(forKey: DefaultsKey.keepAwakeDuration)
        keepAwakeDuration = durationRaw.flatMap(KeepAwakeDuration.init(rawValue:)) ?? .indefinitely
        keepAwakeWhenLidClosed = defaults.bool(forKey: KeepAwakePreferences.keepAwakeWhenLidClosedKey)

        let doNotDisturbDurationRaw = defaults.string(forKey: DefaultsKey.doNotDisturbDuration)
        doNotDisturbDuration = doNotDisturbDurationRaw.flatMap(DoNotDisturbDuration.init(rawValue:)) ?? .indefinitely

        let darkModeScheduleRaw = defaults.string(forKey: DefaultsKey.darkModeScheduleMode)
        darkModeScheduleMode = darkModeScheduleRaw.flatMap(DarkModeScheduleMode.init(rawValue:)) ?? .manual
        darkModeScheduleStart = Self.loadTimeOfDay(
            from: defaults,
            key: DefaultsKey.darkModeScheduleStart,
            defaultValue: .defaultDarkStart
        )
        darkModeScheduleEnd = Self.loadTimeOfDay(
            from: defaults,
            key: DefaultsKey.darkModeScheduleEnd,
            defaultValue: .defaultDarkEnd
        )

        let iconRaw = defaults.string(forKey: DefaultsKey.menuBarIcon)
        menuBarIcon = iconRaw.flatMap(MenuBarIcon.init(rawValue:)) ?? .switches

        let languageRaw = defaults.string(forKey: DefaultsKey.appLanguage)
        appLanguage = languageRaw.flatMap(AppLanguage.init(rawValue:)) ?? .system

        startAtLogin = enableRuntimeServices ? LoginItemManager.initialIsEnabled : false
        saveOrder()
        saveEnabledKinds()
        saveEnabledModeIDs()
        if enableRuntimeServices {
            refreshStartAtLoginStatusAsync()
        }

        for kind in SwitchKind.allCases { snapshots[kind] = .off }
        exposeLegacyDeviceRecovery()
        if activeModeSessions.values.contains(where: \.needsRecovery) {
            reportModeError("A Mode was interrupted. Select it to restore its previous settings.")
        }

        if enableRuntimeServices {
            controller.onExternalChange = { [weak self] kind in
                DispatchQueue.main.async {
                    if kind == .chargeLimit, self?.enabledKinds.contains(.chargeLimit) != true { return }
                    self?.refresh(kind)
                    if kind == .keepAwake, self?.snapshots[.keepAwake]?.isOn == false {
                        self?.clearKeepAwakeRestoreState()
                    }
                }
            }

            darkModeLocationStatus = sunScheduleProvider.statusText
            sunScheduleProvider.onUpdate = { [weak self] in
                guard let self else { return }
                darkModeLocationStatus = sunScheduleProvider.statusText
                reconcileDarkModeSchedule()
                refresh(.darkMode)
            }

            installRuntimeNotificationObservers()
            refreshVisibleAsync()
            restoreKeepAwakeIfNeeded()
            scheduleDoNotDisturbExpirationMonitorFromDefaults()
            enforceDoNotDisturbExpirationAsync()
            if darkModeScheduleMode == .sunriseSunset {
                requestDarkModeLocation()
            }
            reconcileDarkModeSchedule()
            registerShortcuts()
            scheduleLegacyPresetRestoration()
            if activeModeSessions.values.contains(where: \.needsRecovery) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.recoverInterruptedMode() }
            }
        }
    }

    func setEnabled(_ kind: SwitchKind, _ enabled: Bool) {
        if enabled {
            pendingHideAfterDeactivation.remove(kind)
            enabledKinds.insert(kind)
            clearLastErrorIfCustomizationOwned()
            refreshAsync(kind)
        } else {
            guard enabledKinds.contains(kind) else { return }
            guard canHideKindFromDashboard(kind) else {
                lastError = "Please select at least one switch to start Mac Switch."
                return
            }
            switch prepareToHideKind(kind) {
            case .waitingForDeactivation:
                pendingHideAfterDeactivation.insert(kind)
                return
            case .blocked:
                return
            case .readyToHide:
                hideKindFromDashboard(kind)
            }
        }
    }

    /// Chooses the charge limit and applies it. `debounced` is for steppers and sliders:
    /// only the last value of a burst is sent, because macOS adopts each target slowly and
    /// competing requests can leave an older one in force.
    func setChargeLimitLevel(_ level: Int, debounced: Bool = false) {
        guard chargeLimitAcceptsLevels else { return }
        let level = ChargeLimitPolicy.clamped(level)
        chargeLimitApplyWorkItem?.cancel()
        chargeLimitLevel = level
        ChargeLimitPreferences.store(level, in: defaults)
        chargeLimitEditPending = true
        scheduleChargeLimitApply(after: debounced ? 0.9 : 0)
    }

    private func scheduleChargeLimitApply(after delay: TimeInterval) {
        let work = DispatchWorkItem { [weak self] in self?.applyChargeLimitLevel() }
        chargeLimitApplyWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func applyChargeLimitLevel() {
        chargeLimitApplyWorkItem = nil
        guard !isActionBusy(.chargeLimit) else {
            // The level changed while a request was in flight; send the new one after it.
            scheduleChargeLimitApply(after: 0.5)
            return
        }
        set(.chargeLimit, enabled: true)
        if !actionsInProgress.contains(.chargeLimit) { chargeLimitEditPending = false }
    }

    /// Installs the helper behind one password prompt, then calls back with whether it is ready.
    /// Closing the dialog is not an error; a failed install is reported.
    func installPrivilegedHelper(for feature: HelperFeature = .chargeLimit, completion: (@MainActor @Sendable (Bool) -> Void)? = nil) {
        // A second request while the dialog is open waits for the same answer instead of being dropped.
        if let completion { privilegedHelperInstallCompletions.append(completion) }
        guard !privilegedHelperInstalling else { return }
        privilegedHelperInstalling = true
        refreshChargeLimitAuthorizationPrompt()
        let controller = self.controller
        let prompt = L10n.localizedResource(
            PrivilegedHelperInstaller.promptKey,
            locale: Locale(identifier: effectiveLanguage.localeIdentifier)
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = controller.installPrivilegedHelper(for: feature, prompt: prompt)
            DispatchQueue.main.async {
                guard let self else { return }
                self.privilegedHelperInstalling = false
                self.privilegedHelperRevision += 1
                self.refreshChargeLimitAuthorizationPrompt()
                if case .failed(let message) = result { self.lastError = message }
                if result == .installed {
                    self.privilegedHelperNeedsUpdate = false
                    self.clearLastErrorIfHelperUpdateOwned()
                }
                let completions = self.privilegedHelperInstallCompletions
                self.privilegedHelperInstallCompletions = []
                completions.forEach { $0(result == .installed) }
            }
        }
    }

    func reportPrivilegedHelperUpdateFailed() {
        privilegedHelperNeedsUpdate = true
        lastError = Self.privilegedHelperUpdateFailedMessage
    }

    func uninstallPrivilegedHelper() {
        guard !privilegedHelperInstalling else { return }
        privilegedHelperInstalling = true
        let controller = self.controller
        let prompt = L10n.localizedResource(
            PrivilegedHelperInstaller.removalPromptKey,
            locale: Locale(identifier: effectiveLanguage.localeIdentifier)
        )
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let error = controller.uninstallPrivilegedHelper(prompt: prompt)
            DispatchQueue.main.async {
                guard let self else { return }
                self.privilegedHelperInstalling = false
                self.privilegedHelperRevision += 1
                self.privilegedHelperNeedsUpdate = false
                if let error { self.lastError = error }
                // Anything that asked for the helper while it was being removed gets its answer.
                let completions = self.privilegedHelperInstallCompletions
                self.privilegedHelperInstallCompletions = []
                completions.forEach { $0(false) }
                self.refreshAsync(.chargeLimit)
            }
        }
    }

    /// The first use of Charge Limit installs the helper, then sends the request that started it.
    private func beginChargeLimitAuthorization(thenApplying level: Int?) {
        // A choice made while the password dialog is already open replaces the earlier one.
        let alreadyWaiting = chargeLimitRequestAwaitingHelper != nil
        chargeLimitRequestAwaitingHelper = .some(level)
        guard !alreadyWaiting else { return }
        installPrivilegedHelper(for: .chargeLimit) { [weak self] installed in
            guard let self, let request = self.chargeLimitRequestAwaitingHelper else { return }
            self.chargeLimitRequestAwaitingHelper = nil
            let level = request
            guard installed else {
                self.chargeLimitEditPending = false
                self.refreshAsync(.chargeLimit)
                return
            }
            // The level chosen before the dialog, not whatever macOS reported while it was open.
            if let level {
                self.chargeLimitLevel = level
                ChargeLimitPreferences.store(level, in: self.defaults)
            }
            self.set(.chargeLimit, enabled: level != nil)
            if !self.actionsInProgress.contains(.chargeLimit) { self.chargeLimitEditPending = false }
        }
    }

    private func refreshChargeLimitAuthorizationPrompt() {
        guard var snapshot = snapshots[.chargeLimit] else { return }
        if privilegedHelperInstalling {
            snapshot.warning = Self.chargeLimitAuthorizationPrompt
        } else if snapshot.warning == Self.chargeLimitAuthorizationPrompt {
            snapshot.warning = nil
        }
        snapshots[.chargeLimit] = snapshot
    }

    /// The system setting is the source of truth. A limit set in System Settings, or by
    /// another tool, becomes the level shown here; Mac Switch never writes its own back.
    private func adoptSystemChargeLimitIfNeeded() {
        // Right after a request the agent can still report the previous target for a moment.
        guard !chargeLimitEditPending, chargeLimitApplyWorkItem == nil, Date() >= chargeLimitAdoptionHold,
              let snapshot = snapshots[.chargeLimit], snapshot.isOn,
              let level = snapshot.level, level != chargeLimitLevel,
              (ChargeLimitPolicy.minimum...ChargeLimitPolicy.maximum).contains(level)
        else { return }
        chargeLimitLevel = level
        ChargeLimitPreferences.store(level, in: defaults)
    }

    func setKeepAwakeDuration(_ duration: KeepAwakeDuration) {
        guard !isActionBusy(.keepAwake), keepAwakeDuration != duration else { return }
        keepAwakeDuration = duration
        defaults.set(duration.rawValue, forKey: DefaultsKey.keepAwakeDuration)
        if snapshots[.keepAwake]?.isOn == true {
            set(.keepAwake, enabled: true)
        } else {
            refreshAsync(.keepAwake)
        }
    }

    func retryKeepAwakeLidSetup() {
        guard !isActionBusy(.keepAwake), snapshots[.keepAwake]?.isOn == true else { return }
        restoreKeepAwake(endDate: defaults.object(forKey: DefaultsKey.keepAwakeEndDate) as? Date)
    }

    func setKeepAwakeWhenLidClosed(_ enabled: Bool) {
        guard !isActionBusy(.keepAwake), keepAwakeWhenLidClosed != enabled else { return }
        // Lid-closed mode needs the helper; the first time, install it and then turn the mode on.
        if enabled, !controller.isPrivilegedHelperReady {
            installPrivilegedHelper(for: .keepAwake) { [weak self] installed in
                if installed { self?.applyKeepAwakeWhenLidClosed(true) }
            }
            return
        }
        applyKeepAwakeWhenLidClosed(enabled)
    }

    private func applyKeepAwakeWhenLidClosed(_ enabled: Bool) {
        guard !isActionBusy(.keepAwake), keepAwakeWhenLidClosed != enabled else { return }
        let previousValue = keepAwakeWhenLidClosed
        keepAwakeWhenLidClosed = enabled
        defaults.set(enabled, forKey: KeepAwakePreferences.keepAwakeWhenLidClosedKey)
        guard snapshots[.keepAwake]?.isOn == true else {
            refreshAsync(.keepAwake)
            return
        }
        let endDate = defaults.object(forKey: DefaultsKey.keepAwakeEndDate) as? Date
        if let endDate, endDate <= Date() {
            set(.keepAwake, enabled: false)
            return
        }
        pendingKeepAwakeLidChange = (previousValue, endDate)
        restoreKeepAwake(endDate: endDate)
    }

    func move(_ source: SwitchKind, before target: SwitchKind) {
        guard source != target,
              let from = orderedKinds.firstIndex(of: source),
              let to = orderedKinds.firstIndex(of: target)
        else { return }

        var updated = orderedKinds
        let item = updated.remove(at: from)
        let adjustedIndex = from < to ? to - 1 : to
        updated.insert(item, at: adjustedIndex)
        orderedKinds = Self.normalizedOrder(updated)
    }

    func move(_ source: SwitchKind, after target: SwitchKind) {
        guard source != target,
              let from = orderedKinds.firstIndex(of: source),
              let to = orderedKinds.firstIndex(of: target)
        else { return }

        var updated = orderedKinds
        let item = updated.remove(at: from)
        let adjustedIndex = min(from < to ? to : to + 1, updated.count)
        updated.insert(item, at: adjustedIndex)
        orderedKinds = Self.normalizedOrder(updated)
    }

    func setVisibleOrder(_ visibleOrder: [SwitchKind]) {
        let currentVisibleKinds = visibleKinds
        let visibleSet = Set(currentVisibleKinds)
        let sanitizedVisibleOrder = Self.deduplicatedKinds(visibleOrder).filter { visibleSet.contains($0) }
        guard sanitizedVisibleOrder.count == currentVisibleKinds.count,
              Set(sanitizedVisibleOrder) == visibleSet
        else { return }

        var visibleIterator = sanitizedVisibleOrder.makeIterator()
        let updated = Self.normalizedOrder(orderedKinds).map { kind in
            visibleSet.contains(kind) ? (visibleIterator.next() ?? kind) : kind
        }
        let normalized = Self.normalizedOrder(updated)
        guard normalized != orderedKinds else { return }
        orderedKinds = normalized
    }

    func resetCustomization() {
        guard !hasBusyActions else {
            lastError = "Finish the current switch update before restoring defaults."
            return
        }
        let defaultEnabledKinds = Set(SwitchKind.allCases.filter(\.defaultEnabled))
        pendingHideAfterDeactivation.subtract(defaultEnabledKinds)
        for kind in enabledKinds.subtracting(defaultEnabledKinds) {
            switch prepareToHideKind(kind) {
            case .waitingForDeactivation:
                pendingHideAfterDeactivation.insert(kind)
            case .readyToHide:
                enabledKinds.remove(kind)
            case .blocked:
                break
            }
        }
        orderedKinds = SwitchKind.allCases
        enabledKinds.formUnion(defaultEnabledKinds)
        defaults.set(Self.customizationDefaultsVersion, forKey: DefaultsKey.customizationDefaultsVersion)
        clearLastErrorIfCustomizationOwned()
        refreshVisibleAsync()
    }

    func clearLastError() {
        lastError = nil
    }

    func refreshStartAtLoginStatusAsync() {
        guard !isUpdatingStartAtLogin, !startAtLoginStatusRefreshInFlight else { return }
        startAtLoginStatusRefreshInFlight = true
        actionQueue.async { [weak self] in
            try? LoginItemManager.migrateLegacyRegistrationIfNeeded()
            let enabled = LoginItemManager.isEnabled
            let needsRepair = LoginItemManager.needsRepair
            let needsApproval = LoginItemManager.needsUserApproval
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.isUpdatingStartAtLogin {
                    self.startAtLoginStatusRefreshInFlight = false
                    return
                }
                self.isApplyingStartAtLoginState = true
                self.startAtLogin = enabled
                self.startAtLoginNeedsRepair = needsRepair
                self.startAtLoginNeedsApproval = needsApproval
                self.isApplyingStartAtLoginState = false
                self.startAtLoginStatusRefreshInFlight = false
            }
        }
    }

    func repairStartAtLogin() {
        updateStartAtLoginIfNeeded(true)
    }

    func cancelStartAtLoginApproval() {
        updateStartAtLoginIfNeeded(false)
    }

    /// Reserve Night Shift just like a switch action so menu settings, shortcuts and Modes cannot race.
    @discardableResult
    func performNightShiftSettingsUpdate(
        _ operation: @escaping @Sendable () -> (NightShiftPanelState, String?),
        completion: @escaping @MainActor @Sendable (NightShiftPanelState, String?) -> Void
    ) -> Bool {
        guard !isCustomizationBusy(.nightShift) else { return false }
        actionsInProgress.insert(.nightShift)
        invalidatePendingSnapshot(for: .nightShift)
        let controller = controller
        let duration = keepAwakeDuration
        actionQueue(for: .nightShift).async { [weak self] in
            let (state, error) = operation()
            let snapshot = controller.snapshot(for: .nightShift, keepAwakeDuration: duration)
            DispatchQueue.main.async {
                guard let self else { return }
                self.actionsInProgress.remove(.nightShift)
                self.snapshots[.nightShift] = self.decoratedSnapshot(snapshot, for: .nightShift)
                completion(state, error)
            }
        }
        return true
    }

    func isActionBusy(_ kind: SwitchKind) -> Bool {
        isDirectActionBusy(kind)
            || conflictingActionKinds(for: kind).contains { isDirectActionBusy($0) }
    }

    var hasBusyActions: Bool {
        !actionsInProgress.isEmpty || !actionsPreparing.isEmpty || activeModeOperationID != nil
    }

    private func isDirectActionBusy(_ kind: SwitchKind) -> Bool {
        actionsInProgress.contains(kind) || actionsPreparing.contains(kind) || modeReservedKinds.contains(kind)
    }

    private func conflictingActionKinds(for kind: SwitchKind) -> Set<SwitchKind> {
        switch kind {
        case .lowPowerMode:
            return [.energyMode]
        case .energyMode:
            return [.lowPowerMode]
        default:
            return []
        }
    }

    func isCustomizationBusy(_ kind: SwitchKind) -> Bool {
        pendingHideAfterDeactivation.contains(kind) || isActionBusy(kind)
    }

    func customizationStatusText(for kind: SwitchKind) -> String {
        let locale = Locale(identifier: effectiveLanguage.localeIdentifier)
        let key: String
        if pendingHideAfterDeactivation.contains(kind) {
            key = "Turning off before hiding"
        } else if isActionBusy(kind) {
            key = "Updating..."
        } else {
            key = enabledKinds.contains(kind) ? "Shown in menu" : "Hidden"
        }
        return L10n.localizedResource(key, locale: locale)
    }

    func hasModeSession(_ modeID: SwitchModeID) -> Bool { activeModeSessions[modeID] != nil }

    func isModeActive(_ modeID: SwitchModeID) -> Bool { activeModeSessions[modeID]?.phase == .active }

    func modeNeedsManualRecovery(_ modeID: SwitchModeID) -> Bool {
        !(activeModeSessions[modeID]?.legacyDeviceKinds.isEmpty ?? true)
    }

    func confirmManualModeRecovery(_ modeID: SwitchModeID) {
        guard activeModeOperationID == nil, var session = activeModeSessions[modeID], !session.legacyDeviceKinds.isEmpty else { return }
        session.manuallyRecoveredKinds = (session.manuallyRecoveredKinds ?? []) + session.legacyDeviceKinds
        activeModeSessions[modeID] = session
        if modeID.rawValue.hasPrefix("custom.recovery.") { pendingCustomModeDeletionID = modeID }
        if let mode = customModes.first(where: { $0.id == modeID }) { deactivateMode(mode) }
    }

    /// Retired presets have no editor. Give ambiguous device journals a visible recovery entry.
    private func exposeLegacyDeviceRecovery() {
        var sessions = activeModeSessions
        for oldID in Self.legacyPresetModeIDs {
            guard var session = sessions[oldID], !session.legacyDeviceKinds.isEmpty else { continue }
            let id = SwitchModeID(rawValue: "custom.recovery.\(oldID.rawValue)")
            if !customModes.contains(where: { $0.id == id }) {
                customModes.append(SwitchModeDefinition(
                    id: id, title: L10n.localizedResource("Previous Mode", locale: Locale(identifier: effectiveLanguage.localeIdentifier)),
                    subtitle: "", symbolName: "arrow.counterclockwise",
                    items: session.originalKinds.map { SwitchModeItem(kind: $0, targetIsOn: session.originalState(for: $0) ?? false) }
                ))
            }
            // Persist the visible entry first; then replace the journal key in one write.
            session.modeID = id
            sessions.removeValue(forKey: oldID)
            sessions[id] = session
        }
        if sessions != activeModeSessions { activeModeSessions = sessions }
    }

    func isModeBusy(_ mode: SwitchModeDefinition) -> Bool {
        activeModeOperationID == mode.id || mode.items.contains { isActionBusy($0.kind) }
    }

    func isModeInteractionDisabled(_ mode: SwitchModeDefinition) -> Bool {
        activeModeOperationID != nil || mode.items.contains { isActionBusy($0.kind) }
    }

    func modeStatusText(for mode: SwitchModeDefinition) -> String {
        if pendingCustomModeDeletionID == mode.id {
            return modeText(.restoringBeforeDeletion)
        }
        if activeModeSessions[mode.id]?.needsRecovery == true, !isModeBusy(mode) {
            return L10n.localizedResource("Needs recovery", locale: Locale(identifier: effectiveLanguage.localeIdentifier))
        }
        if isModeActive(mode.id) { return modeText(.active) }
        if isModeBusy(mode) {
            return modeText(.updating)
        }
        if mode.items.isEmpty {
            return text(.noSwitchAdded)
        }
        return enabledModeIDs.contains(mode.id) ? modeText(.shownInMenu) : modeText(.hidden)
    }

    func setModeVisible(_ modeID: SwitchModeID, _ visible: Bool) {
        if visible {
            if let mode = customModes.first(where: { $0.id == modeID }),
               mode.items.isEmpty {
                reportModeError(modeText(.addSwitchBeforeShowing, mode.title))
                return
            }
            enabledModeIDs.insert(modeID)
        } else {
            if hasModeSession(modeID) || activeModeOperationID == modeID {
                reportModeError(modeText(.turnOffBeforeHiding))
                return
            }
            enabledModeIDs.remove(modeID)
        }
    }

    @discardableResult
    func createCustomMode() -> SwitchModeID {
        let id = SwitchModeID.custom()
        let mode = SwitchModeDefinition(
            id: id,
            title: uniqueCustomModeTitle(base: modeText(.customMode)),
            subtitle: modeText(.customWorkflow),
            symbolName: "slider.horizontal.3",
            items: []
        )
        customModes.append(mode)
        return id
    }

    func updateCustomMode(_ mode: SwitchModeDefinition) {
        guard mode.id.isCustom,
              let index = customModes.firstIndex(where: { $0.id == mode.id }),
              activeModeSessions[mode.id] == nil,
              !isModeInteractionDisabled(mode)
        else { return }

        let wasEmpty = customModes[index].items.isEmpty
        let sanitized = sanitizedCustomMode(mode)
        customModes[index] = sanitized
        if sanitized.items.isEmpty {
            enabledModeIDs.remove(sanitized.id)
        } else if wasEmpty {
            enabledModeIDs.insert(sanitized.id)
        }
    }

    func deleteCustomMode(_ modeID: SwitchModeID) {
        guard modeID.isCustom,
              let mode = customModes.first(where: { $0.id == modeID })
        else { return }

        guard activeModeOperationID == nil,
              !isModeInteractionDisabled(mode)
        else {
            reportModeError(modeText(.waitBeforeDeleting))
            return
        }

        if hasModeSession(modeID) {
            pendingCustomModeDeletionID = modeID
            deactivateMode(mode)
            return
        }

        removeCustomMode(modeID)
    }

    private func removeCustomMode(_ modeID: SwitchModeID) {
        guard activeModeSessions[modeID] == nil else { return }
        customModes.removeAll { $0.id == modeID }
        enabledModeIDs.remove(modeID)
    }

    func toggleMode(_ mode: SwitchModeDefinition) {
        guard let currentMode = customModes.first(where: { $0.id == mode.id }) else { return }
        guard activeModeOperationID == nil else { return }
        if hasModeSession(currentMode.id) {
            deactivateMode(currentMode)
        } else {
            activateMode(currentMode)
        }
    }

    private func activateMode(_ mode: SwitchModeDefinition) {
        let items = Self.deduplicatedModeItems(mode.items).filter { $0.kind.isModeEligible }
        guard !items.isEmpty else {
            reportModeError(modeText(.addSwitchBeforeStarting, mode.title))
            return
        }
        guard activeModeSessions.isEmpty else {
            reportModeError(modeText(.turnOffCurrentBeforeStarting))
            return
        }
        let kinds = Set(items.map(\.kind))
        guard !kinds.contains(where: { kind in isActionBusy(kind) }) else {
            reportModeError(modeText(.finishSwitchBeforeChanging))
            return
        }

        beginModeOperation(mode.id, reserving: kinds)
        captureFreshModeSnapshots(for: kinds) { [weak self] captured in
            guard let self, self.activeModeOperationID == mode.id else { return }
            let capturesNightShift = captured[.nightShift]?.isAvailable == true
            self.captureNightShiftRestorePoint(if: capturesNightShift) { [weak self] nightShiftPoint in
                guard let self, self.activeModeOperationID == mode.id else { return }
                let controller = self.controller
                self.actionQueue.async { [weak self] in
                    let points = Dictionary(uniqueKeysWithValues: items.compactMap { item -> (String, DeviceModeRestorePoint)? in
                        guard captured[item.kind]?.isAvailable == true,
                              let point = controller.captureDeviceRestorePoint(for: item.kind) else { return nil }
                        return (item.kind.rawValue, point)
                    })
                    Task { @MainActor in
                        self?.startMode(mode, items: items, kinds: kinds, captured: captured, nightShiftPoint: nightShiftPoint, devicePoints: points)
                    }
                }
            }
        }
    }

    private func captureNightShiftRestorePoint(
        if needed: Bool,
        completion: @escaping @MainActor @Sendable (NightShiftRestorePoint?) -> Void
    ) {
        guard needed else {
            completion(nil)
            return
        }
        let controller = self.controller
        actionQueue.async {
            let point = controller.captureNightShiftRestorePoint()
            Task { @MainActor in
                completion(point)
            }
        }
    }

    private func startMode(
        _ mode: SwitchModeDefinition,
        items: [SwitchModeItem],
        kinds: Set<SwitchKind>,
        captured: [SwitchKind: SwitchSnapshot],
        nightShiftPoint: NightShiftRestorePoint?,
        devicePoints: [String: DeviceModeRestorePoint]
    ) {
        guard activeModeOperationID == mode.id else { return }
        let availableItems = items.filter { captured[$0.kind]?.isAvailable == true }
        let skipped = items.filter { captured[$0.kind]?.isAvailable != true }
        guard !availableItems.isEmpty else {
            self.finishModeOperation(mode.id, reservedKinds: kinds)
            self.reportModeError(self.modeText(.unavailableToStart, mode.title))
            return
        }

        let missingRestorePoint = availableItems.contains { item in
            if item.kind == .nightShift { return nightShiftPoint == nil }
            return (item.kind == .muteMicrophone || item.kind == .screenResolution) && devicePoints[item.kind.rawValue] == nil
        }
        guard !missingRestorePoint else {
            finishModeOperation(mode.id, reservedKinds: kinds)
            reportModeError("Could not save the original device state. The Mode was not started.")
            return
        }

        let originalStates = Dictionary(uniqueKeysWithValues: availableItems.compactMap { item -> (SwitchKind, Bool)? in
            guard let snapshot = captured[item.kind] else { return nil }
            return (item.kind, snapshot.isOn)
        })
        let session = ActiveSwitchModeSession(
            modeID: mode.id,
            originalStates: originalStates,
            originalKeepAwakeEndDate: originalStates[.keepAwake] == true
                ? self.defaults.object(forKey: DefaultsKey.keepAwakeEndDate) as? Date
                : nil,
            originalDoNotDisturbEndDate: originalStates[.doNotDisturb] == true
                ? self.defaults.object(forKey: DefaultsKey.doNotDisturbEndDate) as? Date
                : nil,
            originalNightShift: originalStates[.nightShift] == nil ? nil : nightShiftPoint,
            originalDevices: devicePoints,
            phase: .activating
        )
        self.activeModeSessions[mode.id] = session
        self.clearModeError()

        let steps = availableItems.compactMap { item in
            self.activationStep(for: item, snapshot: captured[item.kind] ?? .off, session: session)
        }
        self.runModeSteps(steps, stopOnFailure: true) { [weak self] failures in
            guard let self, self.activeModeOperationID == mode.id else { return }
            guard !failures.isEmpty else {
                self.activeModeSessions[mode.id]?.phase = .active
                self.activeModeSessions[mode.id]?.attemptedKinds = nil
                self.finishModeOperation(mode.id, reservedKinds: kinds)
                if !skipped.isEmpty {
                    let skippedTitles = skipped.map { self.switchTitle($0.kind) }.joined(separator: ", ")
                    self.reportModeError(self.modeText(.skippedUnavailable, mode.title, skippedTitles))
                }
                return
            }

            let currentSession = self.activeModeSessions[mode.id] ?? session
            let rollback = self.restorationPlan(for: currentSession, snapshots: self.snapshots)
            self.markRestoring(mode.id, steps: rollback.steps, failures: rollback.failures)
            self.runModeSteps(rollback.steps, stopOnFailure: false) { [weak self] rollbackFailures in
                guard let self, self.activeModeOperationID == mode.id else { return }
                let allRollbackFailures = rollback.failures + rollbackFailures
                if allRollbackFailures.isEmpty {
                    self.activeModeSessions.removeValue(forKey: mode.id)
                    self.reportModeError(self.modeText(
                        .startFailedRestored,
                        mode.title,
                        self.modeFailureDescription(failures)
                    ))
                } else {
                    self.reportModeError(self.modeText(
                        .startPartialRestoreFailed,
                        mode.title,
                        self.modeFailureDescription(failures + allRollbackFailures)
                    ))
                }
                self.finishModeOperation(mode.id, reservedKinds: kinds)
            }
        }
    }

    private func deactivateMode(_ mode: SwitchModeDefinition) {
        guard let session = activeModeSessions[mode.id] else { return }
        let kinds = Set(session.originalKinds)
        guard activeModeOperationID == nil,
              !kinds.contains(where: { kind in isActionBusy(kind) })
        else {
            reportModeError(modeText(.finishBeforeTurningOff))
            if Self.legacyPresetModeIDs.contains(mode.id) {
                scheduleLegacyPresetRestoration(after: 30)
            }
            return
        }

        guard !kinds.isEmpty else {
            activeModeSessions.removeValue(forKey: mode.id)
            finishPendingCustomModeDeletionIfNeeded(mode.id)
            return
        }

        beginModeOperation(mode.id, reserving: kinds)
        captureFreshModeSnapshots(for: kinds) { [weak self] captured in
            guard let self, self.activeModeOperationID == mode.id else { return }
            let plan = self.restorationPlan(for: session, snapshots: captured)
            self.markRestoring(mode.id, steps: plan.steps, failures: plan.failures)
            self.runModeSteps(plan.steps, stopOnFailure: false) { [weak self] operationFailures in
                guard let self, self.activeModeOperationID == mode.id else { return }
                let failures = plan.failures + operationFailures
                if failures.isEmpty {
                    self.activeModeSessions.removeValue(forKey: mode.id)
                    self.clearModeError()
                    self.reconcileDarkModeSchedule()
                    self.enforceDoNotDisturbExpirationAsync()
                } else {
                    self.pendingCustomModeDeletionID = nil
                    self.reportModeError(self.modeText(
                        .restoreFailed,
                        mode.title,
                        self.modeFailureDescription(failures)
                    ))
                    if Self.legacyPresetModeIDs.contains(mode.id) {
                        self.scheduleLegacyPresetRestoration(after: 30)
                    }
                }
                self.finishModeOperation(mode.id, reservedKinds: kinds)
                if failures.isEmpty {
                    self.finishPendingCustomModeDeletionIfNeeded(mode.id)
                }
            }
        }
    }

    func recoverInterruptedMode() {
        guard activeModeOperationID == nil,
              let session = activeModeSessions.values.first(where: \.needsRecovery),
              let mode = customModes.first(where: { $0.id == session.modeID }) else { return }
        if session.originalKinds.contains(where: { isActionBusy($0) }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.recoverInterruptedMode() }
            return
        }
        deactivateMode(mode)
    }

    private func markRestoring(_ id: SwitchModeID, steps: [ModeStep], failures: [ModeStepFailure]) {
        activeModeSessions[id]?.phase = .restoring
        activeModeSessions[id]?.pendingRestorationKinds = Array(Set(steps.map(\.kind) + failures.map(\.kind)))
    }

    private func finishPendingCustomModeDeletionIfNeeded(_ modeID: SwitchModeID) {
        guard pendingCustomModeDeletionID == modeID else { return }
        pendingCustomModeDeletionID = nil
        removeCustomMode(modeID)
    }

    private func scheduleLegacyPresetRestoration(after delay: TimeInterval = 0.8) {
        guard activeModeSessions.keys.contains(where: Self.legacyPresetModeIDs.contains) else {
            legacyPresetRestorationWorkItem?.cancel()
            legacyPresetRestorationWorkItem = nil
            return
        }

        legacyPresetRestorationWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.legacyPresetRestorationWorkItem = nil
            self.restoreLegacyPresetSessionIfNeeded()
        }
        legacyPresetRestorationWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func restoreLegacyPresetSessionIfNeeded() {
        guard activeModeOperationID == nil else {
            scheduleLegacyPresetRestoration(after: 1)
            return
        }
        guard let modeID = activeModeSessions.keys.first(where: Self.legacyPresetModeIDs.contains) else { return }

        let retiredMode = SwitchModeDefinition(
            id: modeID,
            title: "Previous Mode",
            subtitle: "",
            symbolName: "slider.horizontal.3",
            items: []
        )
        deactivateMode(retiredMode)
    }

    private func beginModeOperation(_ modeID: SwitchModeID, reserving kinds: Set<SwitchKind>) {
        for kind in kinds {
            invalidatePendingSnapshot(for: kind)
        }
        modeReservedKinds.formUnion(kinds)
        activeModeOperationID = modeID
    }

    private func finishModeOperation(_ modeID: SwitchModeID, reservedKinds: Set<SwitchKind>) {
        guard activeModeOperationID == modeID else { return }
        modeReservedKinds.subtract(reservedKinds)
        activeModeOperationID = nil
        refreshAsync(kinds: Array(reservedKinds))
    }

    private func captureFreshModeSnapshots(
        for kinds: Set<SwitchKind>,
        completion: @escaping @MainActor @Sendable ([SwitchKind: SwitchSnapshot]) -> Void
    ) {
        let duration = keepAwakeDuration
        let controller = self.controller
        let mainKinds = kinds.filter(\.snapshotRequiresMainThread)
        let backgroundKinds = kinds.filter { !$0.snapshotRequiresMainThread }
        let captured = Dictionary(uniqueKeysWithValues: mainKinds.map { kind in
            (kind, controller.snapshotForAction(for: kind, keepAwakeDuration: duration))
        })

        let finish: @MainActor @Sendable ([SwitchKind: SwitchSnapshot]) -> Void = { [weak self] backgroundSnapshots in
            guard let self else { return }
            var captured = captured
            for (kind, rawSnapshot) in backgroundSnapshots {
                captured[kind] = rawSnapshot
            }
            let decorated = Dictionary(uniqueKeysWithValues: captured.map { kind, snapshot in
                (kind, self.decoratedSnapshot(snapshot, for: kind))
            })
            for (kind, snapshot) in decorated {
                self.snapshots[kind] = snapshot
            }
            completion(decorated)
        }

        guard !backgroundKinds.isEmpty else {
            finish([:])
            return
        }

        actionQueue.async {
            let backgroundSnapshots = Dictionary(uniqueKeysWithValues: backgroundKinds.map { kind in
                (kind, controller.snapshotForAction(for: kind, keepAwakeDuration: duration))
            })
            Task { @MainActor in
                finish(backgroundSnapshots)
            }
        }
    }

    private func activationStep(
        for item: SwitchModeItem,
        snapshot: SwitchSnapshot,
        session: ActiveSwitchModeSession
    ) -> ModeStep? {
        if let point = session.originalDevices?[item.kind.rawValue] {
            return ModeStep(kind: item.kind, targetIsOn: item.targetIsOn, endDate: nil, forcesIndefiniteDuration: false, device: point)
        }
        if item.kind == .nightShift, session.originalNightShift != nil {
            // Hold even when already there, or the next scheduled time would change it mid-Mode.
            return ModeStep(
                kind: .nightShift,
                targetIsOn: item.targetIsOn,
                endDate: nil,
                forcesIndefiniteDuration: false,
                nightShift: .hold
            )
        }
        let hadFiniteDuration: Bool
        switch item.kind {
        case .keepAwake:
            hadFiniteDuration = session.originalKeepAwakeEndDate != nil
        case .doNotDisturb:
            hadFiniteDuration = session.originalDoNotDisturbEndDate != nil
        default:
            hadFiniteDuration = false
        }
        let replacesFiniteDuration = item.targetIsOn && hadFiniteDuration
        guard snapshot.isOn != item.targetIsOn || replacesFiniteDuration else { return nil }
        return ModeStep(
            kind: item.kind,
            targetIsOn: item.targetIsOn,
            endDate: nil,
            forcesIndefiniteDuration: item.targetIsOn && (item.kind == .keepAwake || item.kind == .doNotDisturb)
        )
    }

    private func restorationPlan(
        for session: ActiveSwitchModeSession,
        snapshots currentSnapshots: [SwitchKind: SwitchSnapshot],
        at date: Date = Date()
    ) -> (steps: [ModeStep], failures: [ModeStepFailure]) {
        var steps: [ModeStep] = []
        var failures: [ModeStepFailure] = []
        for kind in session.originalKinds {
            if (session.manuallyRecoveredKinds ?? []).contains(kind) { continue }
            if session.phase == .activating, let attempted = session.attemptedKinds, !attempted.contains(kind) { continue }
            if session.phase == .restoring, let pending = session.pendingRestorationKinds, !pending.contains(kind) { continue }
            guard let target = session.restorationState(for: kind, at: date) else { continue }
            if let point = session.originalDevices?[kind.rawValue] {
                steps.append(ModeStep(kind: kind, targetIsOn: target, endDate: nil, forcesIndefiniteDuration: false, device: point, restoresDevice: true))
                continue
            }
            if kind == .muteMicrophone || kind == .screenResolution {
                failures.append(ModeStepFailure(kind: kind, message: "This older Mode did not record its original device. Restore it manually in Mode settings."))
                continue
            }
            guard let snapshot = currentSnapshots[kind], snapshot.isAvailable else {
                failures.append(ModeStepFailure(kind: kind, message: "unavailable"))
                continue
            }
            if kind == .nightShift, let point = session.originalNightShift {
                steps.append(ModeStep(
                    kind: kind,
                    targetIsOn: point.enabled,
                    endDate: nil,
                    forcesIndefiniteDuration: false,
                    nightShift: .restore(point)
                ))
                continue
            }
            let endDate = session.restorationEndDate(for: kind, at: date)
            let restoresFiniteDuration = endDate != nil && (kind == .keepAwake || kind == .doNotDisturb)
            guard snapshot.isOn != target || restoresFiniteDuration else { continue }
            steps.append(ModeStep(
                kind: kind,
                targetIsOn: target,
                endDate: endDate,
                forcesIndefiniteDuration: target && endDate == nil && (kind == .keepAwake || kind == .doNotDisturb)
            ))
        }
        return (steps, failures)
    }

    private func runModeSteps(
        _ steps: [ModeStep],
        index: Int = 0,
        failures: [ModeStepFailure] = [],
        stopOnFailure: Bool,
        completion: @escaping @MainActor @Sendable ([ModeStepFailure]) -> Void
    ) {
        guard index < steps.count else {
            completion(failures)
            return
        }
        let step = steps[index]
        performModeStep(step) { [weak self] failure in
            guard let self else { return }
            var updatedFailures = failures
            if let failure {
                updatedFailures.append(failure)
                if stopOnFailure {
                    completion(updatedFailures)
                    return
                }
            }
            self.runModeSteps(
                steps,
                index: index + 1,
                failures: updatedFailures,
                stopOnFailure: stopOnFailure,
                completion: completion
            )
        }
    }

    private func performModeStep(
        _ step: ModeStep,
        completion: @escaping @MainActor @Sendable (ModeStepFailure?) -> Void
    ) {
        if let id = activeModeOperationID, activeModeSessions[id]?.phase == .activating {
            var attempted = activeModeSessions[id]?.attemptedKinds ?? []
            if !attempted.contains(step.kind) { attempted.append(step.kind) }
            activeModeSessions[id]?.attemptedKinds = attempted
        }
        guard defaults.synchronize() else {
            completion(ModeStepFailure(kind: step.kind, message: "Could not save Mode recovery information."))
            return
        }
        invalidatePendingSnapshot(for: step.kind)
        let actionVersion = nextActionVersion(for: step.kind)
        actionsInProgress.insert(step.kind)
        if step.kind == .keepAwake, step.targetIsOn, let endDate = step.endDate {
            keepAwakeRestoreEndDate = endDate
        }

        let duration = keepAwakeDuration
        let controller = self.controller
        let operation: @Sendable () -> SwitchOperationResult = {
            if let point = step.device {
                return step.restoresDevice
                    ? controller.restoreDevice(point, kind: step.kind, duration: duration)
                    : controller.setDevice(point, kind: step.kind, enabled: step.targetIsOn, duration: duration)
            }
            switch step.nightShift {
            case .hold:
                return controller.holdNightShift(step.targetIsOn, keepAwakeDuration: duration)
            case .restore(let point):
                return controller.restoreNightShift(point, keepAwakeDuration: duration)
            case nil:
                break
            }
            if step.kind == .keepAwake, step.targetIsOn {
                let requestedDuration = step.endDate.map { max(1, $0.timeIntervalSinceNow) }
                return controller.setKeepAwake(
                    enabled: true,
                    duration: step.forcesIndefiniteDuration ? nil : requestedDuration,
                    defaultDuration: duration
                )
            }
            return controller.set(step.kind, enabled: step.targetIsOn, keepAwakeDuration: duration)
        }
        let finish: @MainActor @Sendable (SwitchOperationResult) -> Void = { [weak self] result in
            guard let self, self.isCurrentAction(step.kind, version: actionVersion) else { return }
            self.applySetResult(result, for: step.kind, enabled: step.targetIsOn, actionVersion: actionVersion)
            self.applyModeDurationPersistence(for: step, result: result)

            let failureMessage: String?
            let restoresNightShift: Bool
            if case .restore = step.nightShift {
                restoresNightShift = true
            } else {
                restoresNightShift = false
            }
            if let error = result.error {
                failureMessage = error
            } else if !restoresNightShift, step.device == nil, result.snapshot.isOn != step.targetIsOn {
                // A restored Night Shift follows its schedule, which may differ from the captured state.
                failureMessage = self.modeText(.macOSDidNotReachState)
            } else {
                failureMessage = nil
            }
            if failureMessage == nil, let id = self.activeModeOperationID, self.activeModeSessions[id]?.phase == .restoring {
                self.activeModeSessions[id]?.pendingRestorationKinds?.removeAll { $0 == step.kind }
            }
            completion(failureMessage.map { ModeStepFailure(kind: step.kind, message: $0) })
        }

        if step.kind.operationRequiresMainThread {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                finish(operation())
            }
        } else {
            actionQueue(for: step.kind).async {
                let result = operation()
                Task { @MainActor in
                    finish(result)
                }
            }
        }
    }

    private func applyModeDurationPersistence(for step: ModeStep, result: SwitchOperationResult) {
        guard result.error == nil, result.snapshot.isOn == step.targetIsOn, step.targetIsOn else { return }
        if step.kind == .keepAwake, step.forcesIndefiniteDuration {
            defaults.set(true, forKey: DefaultsKey.keepAwakeActive)
            defaults.removeObject(forKey: DefaultsKey.keepAwakeEndDate)
        }
        if step.kind == .doNotDisturb {
            if let endDate = step.endDate {
                defaults.set(endDate, forKey: DefaultsKey.doNotDisturbEndDate)
                scheduleDoNotDisturbExpirationMonitor(for: endDate)
            } else if step.forcesIndefiniteDuration {
                defaults.removeObject(forKey: DefaultsKey.doNotDisturbEndDate)
                cancelDoNotDisturbExpirationMonitor()
            }
        }
    }

    private func modeFailureDescription(_ failures: [ModeStepFailure]) -> String {
        failures.map { "\(switchTitle($0.kind)): \(L10n.localizedRuntimeMessage($0.message, locale: Locale(identifier: effectiveLanguage.localeIdentifier)))" }.joined(separator: "; ")
    }

    private func uniqueCustomModeTitle(base: String) -> String {
        let existing = Set(customModes.map(\.title))
        guard existing.contains(base) else { return base }
        for index in 2...99 {
            let candidate = "\(base) \(index)"
            if !existing.contains(candidate) {
                return candidate
            }
        }
        return "\(base) \(customModes.count + 1)"
    }

    private func sanitizedCustomMode(_ mode: SwitchModeDefinition) -> SwitchModeDefinition {
        Self.sanitizedCustomModePayload(mode)
    }

    func toggle(_ kind: SwitchKind) {
        guard !pendingHideAfterDeactivation.contains(kind) else { return }
        guard !isActionBusy(kind) else { return }
        if kind.requiresFreshStateBeforeToggle {
            preflightToggle(kind)
            return
        }
        guard ensureSwitchAvailable(kind) else { return }
        let target = !(snapshots[kind]?.isOn ?? false)
        if kind == .bluetoothAudio {
            snapshots[kind] = SwitchSnapshot(
                isOn: !target,
                isAvailable: true,
                subtitle: target ? "Connecting..." : "Disconnecting...",
                warning: nil
            )
            set(kind, enabled: target)
            return
        }
        set(kind, enabled: target)
    }

    private func preflightToggle(_ kind: SwitchKind) {
        actionsPreparing.insert(kind)
        let duration = keepAwakeDuration
        let controller = self.controller

        let finish: @MainActor @Sendable (SwitchSnapshot) -> Void = { [weak self] snapshot in
            guard let self, self.actionsPreparing.contains(kind) else { return }
            let decorated = self.decoratedSnapshot(snapshot, for: kind)
            self.snapshots[kind] = decorated
            guard self.ensurePreparedSnapshotAvailable(kind, snapshot: decorated) else {
                self.actionsPreparing.remove(kind)
                return
            }
            let target = !decorated.isOn
            self.actionsPreparing.remove(kind)
            if kind == .bluetoothAudio {
                self.snapshots[kind] = SwitchSnapshot(
                    isOn: decorated.isOn,
                    isAvailable: true,
                    subtitle: target ? "Connecting..." : "Disconnecting...",
                    warning: nil
                )
            }
            self.set(kind, enabled: target)
        }

        if kind.snapshotRequiresMainThread {
            DispatchQueue.main.async {
                finish(controller.snapshotForAction(for: kind, keepAwakeDuration: duration))
            }
        } else {
            actionQueue(for: kind).async {
                let snapshot = controller.snapshotForAction(for: kind, keepAwakeDuration: duration)
                Task { @MainActor in
                    finish(snapshot)
                }
            }
        }
    }

    func trigger(_ kind: SwitchKind) {
        guard !isActionBusy(kind) else { return }
        if kind.requiresFreshAvailabilityBeforeAction {
            preflightTrigger(kind)
            return
        }

        guard ensureSwitchAvailable(kind, forceFreshSnapshot: kind.requiresFreshAvailabilityBeforeAction) else { return }
        if ActionSafetyPreferences.confirmationRequired(for: kind) {
            actionsPreparing.insert(kind)
            let confirmed = confirmActionIfNeeded(kind)
            actionsPreparing.remove(kind)
            guard confirmed else { return }
        } else {
            guard confirmActionIfNeeded(kind) else { return }
        }
        runConfirmedTrigger(kind)
    }

    private func runConfirmedTrigger(_ kind: SwitchKind) {
        if kind == .xcodeClean {
            runXcodeClean()
            return
        }
        if let subtitle = kind.executingSubtitle {
            snapshots[kind] = SwitchSnapshot(isOn: false, isAvailable: true, subtitle: subtitle, warning: nil)
            set(kind, enabled: true)
            return
        }
        set(kind, enabled: true)
    }

    private func preflightTrigger(_ kind: SwitchKind) {
        actionsPreparing.insert(kind)
        let duration = keepAwakeDuration
        let controller = self.controller

        if kind.snapshotRequiresMainThread {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let snapshot = self.controller.snapshot(for: kind, keepAwakeDuration: duration)
                self.finishPreflightTrigger(kind, snapshot: snapshot)
            }
            return
        }

        actionQueue(for: kind).async { [weak self] in
            let snapshot = controller.snapshot(for: kind, keepAwakeDuration: duration)
            DispatchQueue.main.async { [weak self] in
                self?.finishPreflightTrigger(kind, snapshot: snapshot)
            }
        }
    }

    private func finishPreflightTrigger(_ kind: SwitchKind, snapshot: SwitchSnapshot) {
        guard actionsPreparing.contains(kind) else { return }
        let decorated = decoratedSnapshot(snapshot, for: kind)
        snapshots[kind] = decorated
        guard ensurePreparedSnapshotAvailable(kind, snapshot: decorated) else {
            actionsPreparing.remove(kind)
            return
        }
        guard confirmActionIfNeeded(kind) else {
            actionsPreparing.remove(kind)
            return
        }
        actionsPreparing.remove(kind)
        runConfirmedTrigger(kind)
    }

    private func confirmActionIfNeeded(_ kind: SwitchKind) -> Bool {
        guard ActionSafetyPreferences.confirmationRequired(for: kind) else { return true }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.icon = NSImage(systemSymbolName: kind.symbolName, accessibilityDescription: kind.title)
        alert.messageText = ActionSafetyPreferences.confirmationTitle(for: kind)
        alert.informativeText = ActionSafetyPreferences.confirmationMessage(for: kind, snapshot: snapshots[kind])
        alert.addButton(withTitle: ActionSafetyPreferences.confirmationButtonTitle(for: kind))
        alert.addButton(withTitle: "Cancel")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Do not ask again for this action"

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return false }

        if alert.suppressionButton?.state == .on {
            ActionSafetyPreferences.setConfirmationRequired(false, for: kind)
        }
        return true
    }

    func setShortcut(_ kind: SwitchKind, shortcut: HotKeyShortcut?) {
        if let reason = shortcut?.validationFailureMessage {
            lastError = reason
            return
        }
        if let shortcut, let owner = shortcutOwner(for: shortcut, excluding: kind) {
            lastError = "This shortcut is already used by \"\(owner.title)\"."
            return
        }
        clearLastErrorIfShortcutOwned()
        shortcuts[kind] = shortcut
    }

    func clearAllShortcuts() {
        shortcuts.removeAll()
        clearLastErrorIfShortcutOwned()
    }

    func shortcutOwner(for shortcut: HotKeyShortcut, excluding ignoredKind: SwitchKind? = nil) -> SwitchKind? {
        shortcuts.first { kind, value in
            kind != ignoredKind && value.keyCode == shortcut.keyCode && value.modifiers == shortcut.modifiers
        }?.key
    }

    func set(_ kind: SwitchKind, enabled: Bool) {
        if kind == .chargeLimit, !enabled {
            // Turning the limit off outranks a level change still waiting to be sent, which
            // would otherwise switch it back on a moment later.
            chargeLimitApplyWorkItem?.cancel()
            chargeLimitApplyWorkItem = nil
            chargeLimitEditPending = false
        }
        guard !isActionBusy(kind) else { return }
        guard ensureSwitchAvailable(kind) else { return }
        invalidatePendingSnapshot(for: kind)
        let actionVersion = nextActionVersion(for: kind)
        actionsInProgress.insert(kind)
        let duration = keepAwakeDuration

        if kind.operationRequiresMainThread {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                guard let self, self.isCurrentAction(kind, version: actionVersion) else { return }
                let result = self.controller.set(kind, enabled: enabled, keepAwakeDuration: duration)
                self.applySetResult(result, for: kind, enabled: enabled, actionVersion: actionVersion)
            }
            return
        }

        let controller = self.controller
        let operationQueue = actionQueue(for: kind)
        let chargeLimitLevel = self.chargeLimitLevel
        operationQueue.async { [weak self] in
            let result = kind == .chargeLimit
                ? controller.setChargeLimit(enabled ? chargeLimitLevel : nil)
                : controller.set(kind, enabled: enabled, keepAwakeDuration: duration)
            DispatchQueue.main.async {
                self?.applySetResult(result, for: kind, enabled: enabled, actionVersion: actionVersion)
            }
        }
    }

    private func applySetResult(_ result: SwitchOperationResult, for kind: SwitchKind, enabled: Bool, actionVersion: Int) {
        guard isCurrentAction(kind, version: actionVersion) else { return }
        actionsInProgress.remove(kind)
        if kind == .chargeLimit {
            if result.needsAuthorization {
                // Not an error: the first use starts the one-time approval and finishes by itself.
                // The chosen level is captured, and stays pending, before the system's own limit
                // (which may already be on at another level) is shown again.
                let requested = enabled ? chargeLimitLevel : nil
                chargeLimitEditPending = true
                snapshots[kind] = decoratedSnapshot(result.snapshot, for: kind)
                clearLastErrorIfOwned(by: kind, failureTitle: Self.operationFailureTitle(for: kind, enabled: enabled))
                beginChargeLimitAuthorization(thenApplying: requested)
                completePendingHideAfterDeactivation(for: kind, enabled: enabled, error: result.error)
                return
            }
            if enabled, result.error == nil {
                chargeLimitAdoptionHold = Date().addingTimeInterval(10)
                // Also the record that Charge Limit has been used here: after a macOS upgrade it
                // keeps the row, so a limit turned on with the switch alone can still be removed.
                ChargeLimitPreferences.store(chargeLimitLevel, in: defaults)
            }
            chargeLimitEditPending = false
        }
        if result.error == nil, kind == .doNotDisturb {
            updateDoNotDisturbExpiration(enabled: enabled)
        }
        if kind == .keepAwake {
            let restoredEndDate = keepAwakeRestoreEndDate
            keepAwakeRestoreEndDate = nil
            persistKeepAwakeRestoreState(
                enabled: enabled,
                snapshot: result.snapshot,
                restoredEndDate: restoredEndDate
            )
            if let change = pendingKeepAwakeLidChange {
                pendingKeepAwakeLidChange = nil
                if result.snapshot.isOn {
                    // A lid-only change must preserve a finite or indefinite session.
                    if let endDate = change.endDate {
                        defaults.set(endDate, forKey: DefaultsKey.keepAwakeEndDate)
                    } else {
                        defaults.removeObject(forKey: DefaultsKey.keepAwakeEndDate)
                    }
                }
                if result.error != nil {
                    keepAwakeWhenLidClosed = change.previousValue
                    defaults.set(change.previousValue, forKey: KeepAwakePreferences.keepAwakeWhenLidClosedKey)
                }
            }
        }
        var snapshot = decoratedSnapshot(result.snapshot, for: kind)
        let failureTitle = Self.operationFailureTitle(for: kind, enabled: enabled)
        if let error = result.error {
            snapshot.warning = failureTitle
            lastError = "\(failureTitle): \(error)"
        } else {
            clearLastErrorIfOwned(by: kind, failureTitle: failureTitle)
        }
        snapshots[kind] = snapshot
        completePendingHideAfterDeactivation(for: kind, enabled: enabled, error: result.error)
        schedulePostActionRefresh(for: kind)
    }

    @discardableResult
    private func ensureSwitchAvailable(_ kind: SwitchKind, forceFreshSnapshot: Bool = false) -> Bool {
        var snapshot = snapshots[kind] ?? .off
        if forceFreshSnapshot || (snapshot == .off && kind.snapshotRequiresMainThread) {
            snapshot = decoratedSnapshot(
                controller.snapshot(for: kind, keepAwakeDuration: keepAwakeDuration),
                for: kind
            )
            snapshots[kind] = snapshot
        }

        return ensurePreparedSnapshotAvailable(kind, snapshot: snapshot)
    }

    private func ensurePreparedSnapshotAvailable(_ kind: SwitchKind, snapshot: SwitchSnapshot) -> Bool {
        guard !snapshot.isAvailable else { return true }
        let updated = decoratedSnapshot(snapshot, for: kind)
        snapshots[kind] = updated
        let detail = updated.warning ?? updated.subtitle ?? "This switch is not available on this Mac."
        lastError = "\(kind.title) is not available: \(detail)"
        return false
    }

    private func clearLastErrorIfOwned(by kind: SwitchKind, failureTitle: String) {
        guard let lastError else { return }
        let ownedPrefixes = [
            "\(failureTitle):",
            "\(kind.title) is not available:"
        ]
        if ownedPrefixes.contains(where: { lastError.hasPrefix($0) }) {
            self.lastError = nil
        }
    }

    func refresh(_ kind: SwitchKind) {
        refreshAsync(kind)
    }

    func refreshAll() {
        refreshAllAsync()
    }

    func refreshVisibleAsync() {
        refreshAsync(kinds: visibleKinds)
    }

    func refreshAllAsync() {
        refreshAsync(kinds: SwitchKind.allCases)
    }

    func refreshAsync(_ kind: SwitchKind) {
        refreshAsync(kinds: [kind])
    }

    private func refreshAsync(kinds: [SwitchKind]) {
        let requestedKinds = Set(kinds.filter { !isActionBusy($0) })
        guard !requestedKinds.isEmpty else { return }

        if refreshInFlight {
            pendingRefreshKinds.formUnion(requestedKinds)
            return
        }

        refreshInFlight = true
        isRefreshing = true

        let duration = keepAwakeDuration
        let controller = self.controller
        let requestedVersions = Dictionary(uniqueKeysWithValues: requestedKinds.map { ($0, snapshotVersions[$0, default: 0]) })
        let mainKinds = requestedKinds.filter(\.snapshotRequiresMainThread)
        let backgroundKinds = requestedKinds.filter { !$0.snapshotRequiresMainThread }

        if !mainKinds.isEmpty {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                for kind in mainKinds
                    where !self.isActionBusy(kind)
                    && self.snapshotVersions[kind, default: 0] == requestedVersions[kind, default: 0] {
                    let snapshot = self.controller.snapshot(for: kind, keepAwakeDuration: duration)
                    let decorated = self.decoratedSnapshot(snapshot, for: kind)
                    self.snapshots[kind] = decorated
                    self.clearAvailabilityErrorIfResolved(for: kind, snapshot: decorated)
                    self.scheduleFollowUpRefreshIfNeeded(for: kind, snapshot: decorated)
                }
            }
        }

        guard !backgroundKinds.isEmpty else {
            DispatchQueue.main.async { [weak self] in
                self?.finishRefreshCycle()
            }
            return
        }

        refreshQueue.async { [weak self] in
            let snapshots = backgroundKinds.map { kind in
                (kind, controller.snapshot(for: kind, keepAwakeDuration: duration))
            }
            DispatchQueue.main.async {
                guard let self else { return }
                for (kind, snapshot) in snapshots
                    where !self.isActionBusy(kind)
                    && self.snapshotVersions[kind, default: 0] == requestedVersions[kind, default: 0] {
                    let decorated = self.decoratedSnapshot(snapshot, for: kind)
                    self.snapshots[kind] = decorated
                    self.clearAvailabilityErrorIfResolved(for: kind, snapshot: decorated)
                    self.scheduleFollowUpRefreshIfNeeded(for: kind, snapshot: decorated)
                }
                self.finishRefreshCycle()
            }
        }
    }

    private func finishRefreshCycle() {
        refreshInFlight = false
        isRefreshing = false

        let pending = pendingRefreshKinds.filter { !isActionBusy($0) }
        pendingRefreshKinds.removeAll()
        if !pending.isEmpty {
            refreshAsync(kinds: Array(pending))
        }
    }

    private func invalidatePendingSnapshot(for kind: SwitchKind) {
        snapshotVersions[kind, default: 0] += 1
    }

    private func nextActionVersion(for kind: SwitchKind) -> Int {
        actionVersions[kind, default: 0] += 1
        return actionVersions[kind, default: 0]
    }

    private func isCurrentAction(_ kind: SwitchKind, version: Int) -> Bool {
        actionsInProgress.contains(kind) && actionVersions[kind, default: 0] == version
    }

    private func clearAvailabilityErrorIfResolved(for kind: SwitchKind, snapshot: SwitchSnapshot) {
        guard snapshot.isAvailable,
              lastError?.hasPrefix("\(kind.title) is not available:") == true
        else { return }
        lastError = nil
    }

    private func scheduleFollowUpRefreshIfNeeded(for kind: SwitchKind, snapshot: SwitchSnapshot) {
        guard kind == .xcodeClean,
              snapshot.subtitle?.contains("Calculating") == true,
              !scheduledFollowUpRefreshes.contains(kind)
        else { return }

        scheduledFollowUpRefreshes.insert(kind)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.scheduledFollowUpRefreshes.remove(kind)
            self.refreshAsync(kind)
        }
    }

    private func prepareToHideKind(_ kind: SwitchKind) -> HidePreparationResult {
        guard !kind.isMomentaryAction else {
            return .readyToHide
        }
        guard !isActionBusy(kind) else {
            return .waitingForDeactivation
        }
        guard snapshots[kind]?.isOn == true else {
            return .readyToHide
        }
        // A limit set in System Settings stays where it is when Mac Switch was never allowed
        // to change it; hiding the row must not get stuck on an authorization it does not need.
        if kind == .chargeLimit, !controller.isPrivilegedHelperReady {
            return .readyToHide
        }
        set(kind, enabled: false)
        if actionsInProgress.contains(kind) {
            return .waitingForDeactivation
        }
        return snapshots[kind]?.isOn == true ? .blocked : .readyToHide
    }

    private func completePendingHideAfterDeactivation(for kind: SwitchKind, enabled: Bool, error: String?) {
        guard pendingHideAfterDeactivation.remove(kind) != nil else { return }
        guard error == nil else { return }
        if !enabled {
            hideKindFromDashboard(kind)
        } else {
            switch prepareToHideKind(kind) {
            case .waitingForDeactivation:
                pendingHideAfterDeactivation.insert(kind)
            case .readyToHide:
                hideKindFromDashboard(kind)
            case .blocked:
                break
            }
        }
    }

    private func hideKindFromDashboard(_ kind: SwitchKind) {
        guard enabledKinds.contains(kind) else { return }
        guard canHideKindFromDashboard(kind) else {
            lastError = "Please select at least one switch to start Mac Switch."
            return
        }
        enabledKinds.remove(kind)
        clearLastErrorIfCustomizationOwned()
    }

    private func canHideKindFromDashboard(_ kind: SwitchKind) -> Bool {
        let effectiveVisible = enabledKinds.subtracting(pendingHideAfterDeactivation)
        return !effectiveVisible.subtracting([kind]).isEmpty
    }

    private func installRuntimeNotificationObservers() {
        observeRuntimeNotification(.NSSystemClockDidChange, center: .default)
        observeRuntimeNotification(.NSSystemTimeZoneDidChange, center: .default)
        observeRuntimeNotification(NSApplication.didBecomeActiveNotification, center: .default)
        observeRuntimeNotification(NSWorkspace.didWakeNotification, center: NSWorkspace.shared.notificationCenter)
    }

    private func observeRuntimeNotification(_ name: Notification.Name, center: NotificationCenter) {
        let token = center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleRuntimeContextChange(isApplicationActivation: name == NSApplication.didBecomeActiveNotification)
            }
        }
        runtimeNotificationObservers.append((center, token))
    }

    func handleRuntimeContextChange(isApplicationActivation: Bool = false) {
        if darkModeScheduleMode == .sunriseSunset {
            sunScheduleProvider.requestLocationIfStale()
            darkModeLocationStatus = sunScheduleProvider.statusText
        }
        reconcileDarkModeSchedule()
        // The expiry timer and wake/clock notifications own timed DND actions, not menu activation.
        if !isApplicationActivation { enforceDoNotDisturbExpirationAsync() }
        if enabledKinds.contains(.doNotDisturb) {
            refreshAsync(.doNotDisturb)
        }
    }

    private func removeRuntimeNotificationObservers() {
        for observer in runtimeNotificationObservers {
            observer.center.removeObserver(observer.token)
        }
        runtimeNotificationObservers.removeAll()
    }

    func requestDarkModeLocation() {
        sunScheduleProvider.requestLocation()
        darkModeLocationStatus = sunScheduleProvider.statusText
    }

    func prepareForTermination() {
        cancelDarkModeScheduleMonitor()
        cancelDoNotDisturbExpirationMonitor()
        removeRuntimeNotificationObservers()
        legacyPresetRestorationWorkItem?.cancel()
        legacyPresetRestorationWorkItem = nil
        controller.prepareForTermination()
    }

    private func runXcodeClean() {
        guard !actionsInProgress.contains(.xcodeClean) else { return }
        let actionVersion = nextActionVersion(for: .xcodeClean)
        actionsInProgress.insert(.xcodeClean)
        snapshots[.xcodeClean] = SwitchSnapshot(
            isOn: false,
            isAvailable: true,
            subtitle: Self.xcodeCleaningSubtitle(percent: 0),
            warning: nil
        )

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = self.controller.performXcodeClean { [weak self] percent in
                DispatchQueue.main.async {
                    guard let self, self.isCurrentAction(.xcodeClean, version: actionVersion) else { return }
                    self.snapshots[.xcodeClean] = SwitchSnapshot(
                        isOn: false,
                        isAvailable: true,
                        subtitle: Self.xcodeCleaningSubtitle(percent: percent),
                        warning: nil
                    )
                }
            }

            DispatchQueue.main.async { [weak self] in
                guard let self, self.isCurrentAction(.xcodeClean, version: actionVersion) else { return }
                self.actionsInProgress.remove(.xcodeClean)
                var snapshot = self.decoratedSnapshot(result.snapshot, for: .xcodeClean)
                if let error = result.error {
                    let failureTitle = Self.operationFailureTitle(for: .xcodeClean, enabled: true)
                    snapshot.warning = failureTitle
                    self.lastError = "\(failureTitle): \(error)"
                } else {
                    self.clearLastErrorIfOwned(
                        by: .xcodeClean,
                        failureTitle: Self.operationFailureTitle(for: .xcodeClean, enabled: true)
                    )
                }
                self.snapshots[.xcodeClean] = snapshot
                self.schedulePostActionRefresh(for: .xcodeClean)
            }
        }
    }

    private func schedulePostActionRefresh(for kind: SwitchKind) {
        var kinds: Set<SwitchKind> = [kind]
        kinds.formUnion(conflictingActionKinds(for: kind))
        if kind == .bluetoothAudio {
            for delay in [1.2, 4.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.refreshAsync(.bluetoothAudio)
                }
            }
            return
        }
        if kind == .handoff {
            for delay in [0.5, 2.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.refreshAsync(.handoff)
                }
            }
            return
        }
        if kind == .chargeLimit {
            // macOS adopts a target on its own schedule: within seconds on wall power, or only
            // once the level changes while charging. Look again; never write again.
            chargeLimitFollowUpGeneration += 1
            let generation = chargeLimitFollowUpGeneration
            for delay in [3.0, 15, 60, 150] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.chargeLimitFollowUpGeneration == generation else { return }
                    self.refreshAsync(.chargeLimit)
                }
            }
            return
        }
        guard kind.isMomentaryAction || kinds.count > 1 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.refreshAsync(kinds: Array(kinds))
        }
    }

    private static func xcodeCleaningSubtitle(percent: Double) -> String {
        "Cleaning DerivedData...\(Int(percent.rounded()))%"
    }

    private static func operationFailureTitle(for kind: SwitchKind, enabled: Bool) -> String {
        if kind.isMomentaryAction {
            return "\(kind.title) failed"
        }
        return "\(enabled ? "Enable" : "Disable") \"\(kind.title)\" failed"
    }

    var darkModeSunScheduleDescription: String {
        guard let window = sunScheduleProvider.sunWindow() else {
            return darkModeLocationStatus
        }
        return "Sunrise \(window.sunriseDisplay), sunset \(window.sunsetDisplay)"
    }

    func quit() {
        NSApplication.shared.terminate(nil)
    }

    func text(_ key: L10nKey) -> String {
        L10n.text(key, language: effectiveLanguage)
    }

    func modeText(_ key: ModeL10nKey) -> String {
        ModeL10n.text(key, language: effectiveLanguage)
    }

    func modeText(_ key: ModeL10nKey, _ arguments: any CVarArg...) -> String {
        ModeL10n.formatted(key, language: effectiveLanguage, arguments: arguments)
    }

    func modesInMenuText(_ count: Int) -> String {
        ModeL10n.modesInMenu(count, language: effectiveLanguage)
    }

    func modeCountText(_ count: Int) -> String {
        ModeL10n.modeCount(count, language: effectiveLanguage)
    }

    func selectedModeSwitchCountText(_ count: Int) -> String {
        ModeL10n.selectedCount(count, language: effectiveLanguage)
    }

    func switchTitle(_ kind: SwitchKind) -> String {
        L10n.switchTitle(kind, language: effectiveLanguage)
    }

    func menuBarIconTitle(_ icon: MenuBarIcon) -> String {
        L10n.menuBarIconTitle(icon, language: effectiveLanguage)
    }

    private func updateStartAtLoginIfNeeded(_ enabled: Bool) {
        guard !isApplyingStartAtLoginState else { return }
        guard !isUpdatingStartAtLogin else { return }
        isUpdatingStartAtLogin = true
        actionQueue.async { [weak self] in
            let failure: String?
            do {
                try LoginItemManager.setEnabled(enabled)
                failure = nil
            } catch {
                failure = error.localizedDescription
            }
            let refreshedEnabled = LoginItemManager.isEnabled
            let refreshedNeedsRepair = LoginItemManager.needsRepair
            let refreshedNeedsApproval = LoginItemManager.needsUserApproval

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isUpdatingStartAtLogin = false
                self.isApplyingStartAtLoginState = true
                self.startAtLogin = refreshedEnabled
                self.startAtLoginNeedsRepair = refreshedNeedsRepair
                self.startAtLoginNeedsApproval = refreshedNeedsApproval
                self.isApplyingStartAtLoginState = false
                if let failure {
                    self.lastError = "Start at Login failed: \(failure)"
                } else {
                    self.clearLastErrorIfPrefixed("Start at Login failed:")
                }
            }
        }
    }

    private func saveOrder() {
        defaults.set(Self.normalizedOrder(orderedKinds).map(\.rawValue), forKey: DefaultsKey.order)
    }

    private func saveEnabledKinds() {
        let orderedEnabled = Self.normalizedOrder(orderedKinds).filter { enabledKinds.contains($0) }
        defaults.set(orderedEnabled.map(\.rawValue), forKey: DefaultsKey.enabledKinds)
    }

    private func saveEnabledModeIDs() {
        let ordered = customModes.map(\.id).filter { enabledModeIDs.contains($0) }
        defaults.set(ordered.map(\.rawValue), forKey: DefaultsKey.enabledModeIDs)
    }

    private func saveActiveModeSessions() {
        let orderedSessions = activeModeSessions.values.sorted { $0.modeID.rawValue < $1.modeID.rawValue }
        guard let data = try? JSONEncoder().encode(orderedSessions) else { return }
        defaults.set(data, forKey: DefaultsKey.activeModeSessions)
        _ = defaults.synchronize()
    }

    private func saveCustomModes() {
        let sanitized = customModes
            .filter { $0.id.isCustom }
            .map(sanitizedCustomMode)
        guard let data = try? JSONEncoder().encode(sanitized) else { return }
        defaults.set(data, forKey: DefaultsKey.customModes)
    }

    private func updateDoNotDisturbExpiration(enabled: Bool) {
        if enabled, let endDate = doNotDisturbDuration.endDate() {
            defaults.set(endDate, forKey: DefaultsKey.doNotDisturbEndDate)
            scheduleDoNotDisturbExpirationMonitor(for: endDate)
        } else {
            defaults.removeObject(forKey: DefaultsKey.doNotDisturbEndDate)
            cancelDoNotDisturbExpirationMonitor()
        }
    }

    private func persistKeepAwakeRestoreState(
        enabled: Bool,
        snapshot: SwitchSnapshot,
        restoredEndDate: Date? = nil
    ) {
        guard enabled, snapshot.isOn else {
            clearKeepAwakeRestoreState()
            return
        }

        defaults.set(true, forKey: DefaultsKey.keepAwakeActive)
        if let restoredEndDate {
            defaults.set(restoredEndDate, forKey: DefaultsKey.keepAwakeEndDate)
        } else if let duration = keepAwakeDuration.seconds {
            defaults.set(Date().addingTimeInterval(duration), forKey: DefaultsKey.keepAwakeEndDate)
        } else {
            defaults.removeObject(forKey: DefaultsKey.keepAwakeEndDate)
        }
    }

    private func clearKeepAwakeRestoreState() {
        defaults.removeObject(forKey: DefaultsKey.keepAwakeActive)
        defaults.removeObject(forKey: DefaultsKey.keepAwakeEndDate)
    }

    private func restoreKeepAwakeIfNeeded() {
        guard defaults.bool(forKey: DefaultsKey.keepAwakeActive) else {
            defaults.removeObject(forKey: DefaultsKey.keepAwakeEndDate)
            return
        }

        let restoreEndDate: Date?
        if let endDate = defaults.object(forKey: DefaultsKey.keepAwakeEndDate) as? Date {
            let remaining = endDate.timeIntervalSinceNow
            guard remaining > 0 else {
                clearKeepAwakeRestoreState()
                return
            }
            restoreEndDate = endDate
        } else {
            restoreEndDate = nil
        }

        restoreKeepAwake(endDate: restoreEndDate)
    }

    private func restoreKeepAwake(endDate: Date?) {
        guard !isActionBusy(.keepAwake) else { return }
        invalidatePendingSnapshot(for: .keepAwake)
        let actionVersion = nextActionVersion(for: .keepAwake)
        actionsInProgress.insert(.keepAwake)
        keepAwakeRestoreEndDate = endDate
        let defaultDuration = keepAwakeDuration
        let controller = self.controller

        actionQueue(for: .keepAwake).async { [weak self] in
            let result = controller.setKeepAwake(
                endingAt: endDate,
                defaultDuration: defaultDuration
            )
            DispatchQueue.main.async {
                self?.applySetResult(
                    result,
                    for: .keepAwake,
                    enabled: true,
                    actionVersion: actionVersion
                )
            }
        }
    }

    private func reconcileDarkModeSchedule() {
        scheduleDarkModeTransitionMonitor()
        enforceDarkModeScheduleAsync()
    }

    private func scheduleDarkModeTransitionMonitor(
        now: Date = Date(),
        calendar: Calendar = .autoupdatingCurrent
    ) {
        cancelDarkModeScheduleMonitor()

        let sunWindows: [SunWindow]
        if darkModeScheduleMode == .sunriseSunset {
            var scheduleDates = [now]
            if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) {
                scheduleDates.append(tomorrow)
            }
            sunWindows = scheduleDates.compactMap {
                sunScheduleProvider.sunWindow(for: $0, calendar: calendar)
            }
        } else {
            sunWindows = []
        }

        guard let transitionDate = DarkModeSchedulePlanner.nextTransition(
            mode: darkModeScheduleMode,
            start: darkModeScheduleStart,
            end: darkModeScheduleEnd,
            sunWindows: sunWindows,
            after: now,
            calendar: calendar
        ) else { return }

        let generation = darkModeScheduleGeneration
        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.darkModeScheduleGeneration == generation else { return }
                self.darkModeScheduleWorkItem = nil
                if self.darkModeScheduleMode == .sunriseSunset {
                    self.sunScheduleProvider.requestLocationIfStale()
                    self.darkModeLocationStatus = self.sunScheduleProvider.statusText
                }
                self.reconcileDarkModeSchedule()
            }
        }
        darkModeScheduleWorkItem = workItem
        DispatchQueue.main.asyncAfter(
            deadline: .now() + max(transitionDate.timeIntervalSince(now), 0.1),
            execute: workItem
        )
    }

    private func cancelDarkModeScheduleMonitor() {
        darkModeScheduleGeneration += 1
        darkModeScheduleWorkItem?.cancel()
        darkModeScheduleWorkItem = nil
    }

    private func enforceDarkModeScheduleAsync() {
        guard darkModeScheduleMode != .manual else { return }
        guard activeModeTarget(for: .darkMode) == nil else { return }
        guard !darkModeScheduleEnforcementInFlight else { return }

        darkModeScheduleEnforcementInFlight = true
        let mode = darkModeScheduleMode
        let start = darkModeScheduleStart
        let end = darkModeScheduleEnd
        let sunWindow = mode == .sunriseSunset ? sunScheduleProvider.sunWindow() : nil
        let duration = keepAwakeDuration
        let controller = self.controller

        refreshQueue.async { [weak self] in
            let snapshot = controller.snapshot(for: .darkMode, keepAwakeDuration: duration)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.darkModeScheduleEnforcementInFlight = false
                guard self.darkModeScheduleMode == mode,
                      self.darkModeScheduleStart == start,
                      self.darkModeScheduleEnd == end,
                      self.activeModeTarget(for: .darkMode) == nil
                else {
                    if self.activeModeTarget(for: .darkMode) == nil {
                        self.reconcileDarkModeSchedule()
                    }
                    return
                }

                guard let shouldEnable = self.darkModeScheduleTarget(mode: mode, start: start, end: end, sunWindow: sunWindow) else {
                    self.snapshots[.darkMode] = self.decoratedSnapshot(snapshot, for: .darkMode)
                    return
                }

                if snapshot.isOn != shouldEnable {
                    self.set(.darkMode, enabled: shouldEnable)
                } else {
                    self.snapshots[.darkMode] = self.decoratedSnapshot(snapshot, for: .darkMode)
                }
            }
        }
    }

    private func darkModeScheduleTarget(
        mode: DarkModeScheduleMode,
        start: TimeOfDay,
        end: TimeOfDay,
        sunWindow: SunWindow?
    ) -> Bool? {
        switch mode {
        case .manual:
            return nil
        case .custom:
            let components = Calendar.current.dateComponents([.hour, .minute], from: Date())
            guard let hour = components.hour, let minute = components.minute else { return nil }
            return start.contains(currentMinutes: hour * 60 + minute, until: end)
        case .sunriseSunset:
            return sunWindow?.shouldEnableDarkMode()
        }
    }

    private func enforceDoNotDisturbExpirationAsync() {
        guard activeModeTarget(for: .doNotDisturb) == nil else { return }
        guard let endDate = defaults.object(forKey: DefaultsKey.doNotDisturbEndDate) as? Date else {
            cancelDoNotDisturbExpirationMonitor()
            return
        }
        guard Date() >= endDate else {
            scheduleDoNotDisturbExpirationMonitor(for: endDate)
            if let snapshot = snapshots[.doNotDisturb] {
                snapshots[.doNotDisturb] = decoratedDoNotDisturbSnapshot(snapshot)
            }
            return
        }

        guard !doNotDisturbExpirationEnforcementInFlight else { return }
        doNotDisturbExpirationEnforcementInFlight = true
        let duration = keepAwakeDuration
        let controller = self.controller

        refreshQueue.async { [weak self] in
            let snapshot = controller.snapshotForAction(for: .doNotDisturb, keepAwakeDuration: duration)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.doNotDisturbExpirationEnforcementInFlight = false
                guard let currentEndDate = self.defaults.object(forKey: DefaultsKey.doNotDisturbEndDate) as? Date,
                      currentEndDate == endDate,
                      Date() >= currentEndDate,
                      self.activeModeTarget(for: .doNotDisturb) == nil
                else { return }

                let decorated = self.decoratedSnapshot(snapshot, for: .doNotDisturb)
                self.snapshots[.doNotDisturb] = decorated

                guard snapshot.isAvailable else {
                    self.scheduleDoNotDisturbExpirationMonitor(for: currentEndDate, minimumDelay: 30)
                    return
                }

                if snapshot.isOn {
                    self.set(.doNotDisturb, enabled: false)
                    self.scheduleDoNotDisturbExpirationMonitor(for: currentEndDate, minimumDelay: 30)
                } else {
                    self.defaults.removeObject(forKey: DefaultsKey.doNotDisturbEndDate)
                    self.cancelDoNotDisturbExpirationMonitor()
                }
            }
        }
    }

    private func activeModeTarget(for kind: SwitchKind) -> Bool? {
        guard let activeModeID = activeModeSessions.keys.first,
              let session = activeModeSessions[activeModeID],
              session.originalState(for: kind) != nil,
              let mode = customModes.first(where: { $0.id == activeModeID })
        else { return nil }
        return mode.items.first(where: { $0.kind == kind })?.targetIsOn
    }

    private func scheduleDoNotDisturbExpirationMonitorFromDefaults() {
        if let endDate = defaults.object(forKey: DefaultsKey.doNotDisturbEndDate) as? Date {
            scheduleDoNotDisturbExpirationMonitor(for: endDate)
        } else {
            cancelDoNotDisturbExpirationMonitor()
        }
    }

    private func scheduleDoNotDisturbExpirationMonitor(for endDate: Date, minimumDelay: TimeInterval = 0) {
        doNotDisturbExpirationWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.enforceDoNotDisturbExpirationAsync()
        }
        doNotDisturbExpirationWorkItem = workItem
        let delay = max(endDate.timeIntervalSinceNow, minimumDelay)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func cancelDoNotDisturbExpirationMonitor() {
        doNotDisturbExpirationWorkItem?.cancel()
        doNotDisturbExpirationWorkItem = nil
    }

    private func decoratedSnapshot(_ snapshot: SwitchSnapshot, for kind: SwitchKind) -> SwitchSnapshot {
        if kind == .doNotDisturb {
            return decoratedDoNotDisturbSnapshot(snapshot)
        }
        if kind == .chargeLimit, privilegedHelperInstalling, snapshot.warning == nil {
            var updated = snapshot
            updated.warning = Self.chargeLimitAuthorizationPrompt
            return updated
        }
        guard kind == .darkMode else { return snapshot }
        var updated = snapshot
        switch darkModeScheduleMode {
        case .manual:
            break
        case .custom:
            updated.subtitle = "From \(darkModeScheduleStart.display) to \(darkModeScheduleEnd.display)"
        case .sunriseSunset:
            if let window = sunScheduleProvider.sunWindow() {
                updated.subtitle = updated.isOn
                    ? "Will turn off at \(window.sunriseDisplay)"
                    : "Will turn on at \(window.sunsetDisplay)"
            } else {
                updated.warning = darkModeLocationStatus
            }
        }
        return updated
    }

    private func decoratedDoNotDisturbSnapshot(_ snapshot: SwitchSnapshot) -> SwitchSnapshot {
        guard snapshot.warning == nil else {
            return snapshot
        }

        var updated = snapshot
        if updated.isOn {
            if let endDate = defaults.object(forKey: DefaultsKey.doNotDisturbEndDate) as? Date {
                updated.subtitle = doNotDisturbDuration == .tomorrow
                    ? "Will turn off tomorrow"
                    : "Will turn off at \(timeDisplay(for: endDate))"
            } else {
                updated.subtitle = DoNotDisturbDuration.indefinitely.dashboardSubtitle
            }
        } else {
            updated.subtitle = doNotDisturbDuration.dashboardSubtitle
        }
        return updated
    }

    private func timeDisplay(for date: Date) -> String {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        guard let hour = components.hour, let minute = components.minute else { return "" }
        return TimeOfDay(hour: hour, minute: minute).display
    }

    private func saveShortcuts() {
        let encoded = Dictionary(uniqueKeysWithValues: shortcuts.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(encoded) {
            defaults.set(data, forKey: DefaultsKey.shortcuts)
        }
    }

    private func saveTimeOfDay(_ value: TimeOfDay, forKey key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private func registerShortcuts() {
        let error = shortcutManager.register(shortcuts: shortcuts) { [weak self] kind in
            guard let self else { return }
            if kind.isMomentaryAction {
                trigger(kind)
            } else {
                toggle(kind)
            }
        }
        if let error {
            lastError = error
        } else if lastError?.hasPrefix("Could not register shortcut:") == true ||
                    lastError?.hasPrefix("Could not install global shortcut handler") == true {
            lastError = nil
        }
    }

    private func clearLastErrorIfCustomizationOwned() {
        guard let lastError else { return }
        if lastError == "Please select at least one switch to start Mac Switch." ||
            lastError.hasPrefix("This shortcut is already used by") ||
            lastError == "Use at least two of Command, Option, or Control." ||
            lastError == "Choose a letter, number, or function key for the shortcut." {
            self.lastError = nil
        }
    }

    private func clearLastErrorIfHelperUpdateOwned() {
        if lastError == Self.privilegedHelperUpdateFailedMessage {
            self.lastError = nil
        }
    }

    private func clearLastErrorIfShortcutOwned() {
        guard let lastError else { return }
        if lastError.hasPrefix("Could not register shortcut:") ||
            lastError.hasPrefix("This shortcut is already used by") ||
            lastError == "Use at least two of Command, Option, or Control." ||
            lastError == "Choose a letter, number, or function key for the shortcut." {
            self.lastError = nil
        }
    }

    private func clearLastErrorIfPrefixed(_ prefix: String) {
        if lastError?.hasPrefix(prefix) == true {
            lastError = nil
        }
    }

    private func reportModeError(_ message: String) {
        let localized = L10n.localizedRuntimeMessage(message, locale: Locale(identifier: effectiveLanguage.localeIdentifier))
        modeErrorMessage = localized
        lastError = localized
    }

    private func clearModeError() {
        if lastError == modeErrorMessage {
            lastError = nil
        }
        modeErrorMessage = nil
    }

    private static func loadShortcuts(from defaults: UserDefaults) -> [SwitchKind: HotKeyShortcut] {
        guard let data = defaults.data(forKey: DefaultsKey.shortcuts),
              let raw = try? JSONDecoder().decode([String: HotKeyShortcut].self, from: data)
        else { return [:] }

        var loaded: [SwitchKind: HotKeyShortcut] = [:]
        var seenShortcuts: Set<String> = []
        for kind in SwitchKind.allCases {
            guard let value = raw[kind.rawValue],
                  value.isValidGlobalShortcut
            else { continue }

            let shortcutKey = "\(value.keyCode)-\(value.modifiers)"
            guard seenShortcuts.insert(shortcutKey).inserted else { continue }
            loaded[kind] = value
        }
        return loaded
    }

    private static func loadCustomModes(from defaults: UserDefaults) -> [SwitchModeDefinition] {
        guard let data = defaults.data(forKey: DefaultsKey.customModes),
              let modes = try? JSONDecoder().decode([SwitchModeDefinition].self, from: data)
        else { return [] }

        var seen: Set<SwitchModeID> = []
        return modes.compactMap { mode in
            guard mode.id.isCustom,
                  seen.insert(mode.id).inserted
            else { return nil }

            return sanitizedCustomModePayload(mode)
        }
    }

    private static func loadActiveModeSessions(
        from defaults: UserDefaults,
        validModeIDs: Set<SwitchModeID>
    ) -> [SwitchModeID: ActiveSwitchModeSession] {
        guard let data = defaults.data(forKey: DefaultsKey.activeModeSessions),
              let sessions = try? JSONDecoder().decode([ActiveSwitchModeSession].self, from: data)
        else { return [:] }

        let validSwitchKinds = Set(SwitchKind.allCases)
        var loaded: [SwitchModeID: ActiveSwitchModeSession] = [:]
        for session in sessions where validModeIDs.contains(session.modeID) {
            let hasKnownSwitches = session.originalKinds.contains { validSwitchKinds.contains($0) }
            guard hasKnownSwitches else { continue }
            loaded[session.modeID] = session
            break
        }
        return loaded
    }

    private static func deduplicatedKinds(_ kinds: [SwitchKind]) -> [SwitchKind] {
        var seen: Set<SwitchKind> = []
        return kinds.filter { seen.insert($0).inserted }
    }

    private static func deduplicatedModeItems(_ items: [SwitchModeItem]) -> [SwitchModeItem] {
        var seen: Set<SwitchKind> = []
        return items.filter { seen.insert($0.kind).inserted }
    }

    private static func sanitizedCustomModePayload(_ mode: SwitchModeDefinition) -> SwitchModeDefinition {
        let title = mode.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle = mode.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let symbolName = mode.symbolName.trimmingCharacters(in: .whitespacesAndNewlines)
        let items = deduplicatedModeItems(mode.items).filter { $0.kind.isModeEligible }
        return SwitchModeDefinition(
            id: mode.id,
            title: title.isEmpty ? "Custom Mode" : title,
            subtitle: subtitle.isEmpty ? "Custom workflow" : subtitle,
            symbolName: symbolName.isEmpty ? "slider.horizontal.3" : symbolName,
            items: items
        )
    }

    private static func normalizedOrder(
        _ kinds: [SwitchKind],
        appendingMissingFrom defaultOrder: [SwitchKind] = SwitchKind.allCases
    ) -> [SwitchKind] {
        let unique = deduplicatedKinds(kinds)
        guard !unique.isEmpty else { return defaultOrder }
        let present = Set(unique)
        return unique + defaultOrder.filter { !present.contains($0) }
    }

    private static func migratedEnabledKindsIfNeeded(_ kinds: Set<SwitchKind>, defaults: UserDefaults) -> Set<SwitchKind> {
        let storedVersion = defaults.integer(forKey: DefaultsKey.customizationDefaultsVersion)
        guard storedVersion < customizationDefaultsVersion,
              kinds == legacyDefaultEnabledKinds
        else { return kinds }
        return Set(SwitchKind.allCases.filter(\.defaultEnabled))
    }

    private static func loadTimeOfDay(from defaults: UserDefaults, key: String, defaultValue: TimeOfDay) -> TimeOfDay {
        guard let data = defaults.data(forKey: key),
              let value = try? JSONDecoder().decode(TimeOfDay.self, from: data),
              (0...23).contains(value.hour),
              (0...59).contains(value.minute)
        else { return defaultValue }
        return value
    }
}

private enum DefaultsKey {
    static let order = "switch.order"
    static let enabledKinds = "switch.enabledKinds"
    static let keepAwakeDuration = "switch.keepAwakeDuration"
    static let keepAwakeActive = "switch.keepAwake.active"
    static let keepAwakeEndDate = "switch.keepAwake.endDate"
    static let doNotDisturbDuration = "switch.doNotDisturb.duration"
    static let doNotDisturbEndDate = "switch.doNotDisturb.endDate"
    static let darkModeScheduleMode = "switch.darkMode.scheduleMode"
    static let darkModeScheduleStart = "switch.darkMode.scheduleStart"
    static let darkModeScheduleEnd = "switch.darkMode.scheduleEnd"
    static let menuBarIcon = "app.menuBarIcon"
    static let appLanguage = "app.language"
    static let shortcuts = "switch.shortcuts"
    static let enabledModeIDs = "switch.modes.enabled"
    static let activeModeSessions = "switch.modes.activeSessions"
    static let customModes = "switch.modes.custom"
    static let customizationDefaultsVersion = "switch.customizationDefaultsVersion"
}

private extension SwitchKind {
    var requiresFreshStateBeforeToggle: Bool {
        switch self {
        case .stageManager, .hideWidgets, .muteMicrophone, .hideDesktopIcons,
             .darkMode, .bluetoothAudio, .handoff, .doNotDisturb, .nightShift,
             .trueTone, .playMusic, .showHiddenFiles, .screenResolution, .hideDock,
             .lowPowerMode, .energyMode, .chargeLimit:
            return true
        default:
            return false
        }
    }

    var operationRequiresMainThread: Bool {
        switch self {
        case .screenClean, .lockKeyboard, .emptyPasteboard:
            return true
        default:
            return false
        }
    }

    var snapshotRequiresMainThread: Bool {
        switch self {
        case .screenClean, .lockKeyboard, .emptyPasteboard, .hideWindows:
            return true
        default:
            return false
        }
    }

    var requiresFreshAvailabilityBeforeAction: Bool {
        switch self {
        case .displaySleep, .emptyTrash, .ejectDisk, .emptyPasteboard, .hideWindows:
            return true
        default:
            return false
        }
    }

    var executingSubtitle: String? {
        switch self {
        case .screenSaver:
            return "Starting screen saver..."
        case .displaySleep:
            return "Sleeping display..."
        case .lockScreen:
            return "Locking screen..."
        case .xcodeClean:
            return "Cleaning DerivedData..."
        case .emptyTrash:
            return "Emptying the Trash..."
        case .ejectDisk:
            return "Ejecting the disks..."
        case .emptyPasteboard:
            return "Emptying the Pasteboard..."
        case .hideWindows:
            return "Hiding windows..."
        default:
            return nil
        }
    }
}
