import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import os

// Screen Cleaning and Lock Keyboard block the keyboard with an event tap. No way out of them
// depends on AppKit delivering a click or on the main thread running: the tap lives on its own
// thread and recognizes a held Esc itself, and a background watchdog enforces the time limit
// and handles an app that stops responding. macOS events (sleep, lock, a desktop switch for
// Screen Cleaning) end a session too. When in doubt, a session ends: leaving early is a
// nuisance, being stuck behind a black screen is not acceptable.

enum InputLockMode: Sendable {
    case screenClean
    case keyboardOnly

    /// Swiping to another desktop leaves the black screen behind, so it ends Screen Cleaning,
    /// keyboard included. Lock Keyboard is meant to last while you use the Mac.
    var endsOnSpaceChange: Bool { self == .screenClean }
}

/// Why an input lock ended. Written to the log.
enum InputLockEndReason: String, Sendable {
    case escapeHold
    case spaceChanged
    case timeLimit
    case screenLocked
    case screenSaverStarted
    case systemSleep
    case displaySleep
    case sessionSwitched
    case displaysChanged
    case secureInput
    case tapDisabled
    case permissionLost
    case appStalled
    case presentationFailed
    case switchedOff
}

enum InputLockPolicy {
    static let screenCleanTimeLimit: TimeInterval = 3 * 60
    static let keyboardLockTimeLimit: TimeInterval = 30 * 60
    static let escapeKeyCode: Int64 = 53
    static let escapeHoldDuration: TimeInterval = 3
    /// After Esc ends a session, the rest of that press is swallowed for at most this long.
    static let escapeReleaseTimeout: TimeInterval = 5
    /// Main-thread silence after which Lock Keyboard releases the keys.
    static let stallReleaseAfter: TimeInterval = 3
    /// Main-thread silence after which Screen Cleaning quits the app, since only the main
    /// thread can take the black screen down.
    static let stallTerminateAfter: TimeInterval = 10
    /// How long Screen Cleaning shows how to leave before the screen goes fully black.
    static let screenCleanHintDuration: TimeInterval = 2
    /// `NX_SYSDEFINED`: media, volume, brightness and keyboard-light keys.
    static let systemDefinedEventType: UInt32 = 14

    static let secureInputMessage = "Another app is using Secure Keyboard Entry, so macOS will not let Mac Switch block keys. Leave its password field or turn off Secure Keyboard Entry, then try again."

    enum StallAction: Equatable {
        case none
        case release
        case terminate
    }

    static func stallAction(silence: TimeInterval, showsOverlay: Bool) -> StallAction {
        if showsOverlay {
            // Keys stay blocked until the app quits: released keys would reach an app the user
            // cannot see behind the black screen.
            return silence >= stallTerminateAfter ? .terminate : .none
        }
        return silence >= stallReleaseAfter ? .release : .none
    }

    /// Whether a system-defined key event is blocked. Media, volume, brightness and
    /// keyboard-light keys are; the power key is not, because locking the screen is a way out.
    static func blocksSystemKey(subtype: Int, data1: Int) -> Bool {
        let auxControlButtons = 8  // NX_SUBTYPE_AUX_CONTROL_BUTTONS
        let powerKey = 6           // NX_KEYTYPE_POWER
        guard subtype == auxControlButtons else { return false }
        return (data1 & 0xFFFF_0000) >> 16 != powerKey
    }
}

enum ScreenCleanExitPolicy {
    /// macOS disables a tap that is too slow or that user input overrides; the lock then ends.
    static func requiresFailSafeExit(type: CGEventType) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            return true
        default:
            return false
        }
    }
}

/// Recognizes Esc held on its own. Any other key or a modifier during the hold spoils it
/// until Esc is released, so wiping the keyboard rarely ends a session.
struct EscapeHoldTracker: Equatable {
    private(set) var escapeDownAt: TimeInterval?
    private(set) var spoiled = false
    private(set) var otherKeysDown: Set<Int64> = []
    private var modifiersDown = false

    /// Returns true when this press starts a clean hold, which should be checked once it is long enough.
    mutating func keyDown(_ keyCode: Int64, isRepeat: Bool, at time: TimeInterval) -> Bool {
        guard keyCode == InputLockPolicy.escapeKeyCode else {
            otherKeysDown.insert(keyCode)
            if escapeDownAt != nil { spoiled = true }
            return false
        }
        // Repeats of a held Esc keep the original start; a new press starts over, even if the
        // release of the last one was missed.
        if isRepeat, escapeDownAt != nil { return false }
        escapeDownAt = time
        spoiled = modifiersDown || !otherKeysDown.isEmpty
        return !spoiled
    }

    mutating func keyUp(_ keyCode: Int64) {
        if keyCode == InputLockPolicy.escapeKeyCode {
            escapeDownAt = nil
            spoiled = false
        } else {
            otherKeysDown.remove(keyCode)
        }
    }

    mutating func modifiersChanged(anyDown: Bool) {
        modifiersDown = anyDown
        if anyDown, escapeDownAt != nil { spoiled = true }
    }

    /// Forgets keys whose release was missed, so they cannot spoil every later hold.
    mutating func keepOnly(pressed: Set<Int64>) {
        otherKeysDown.formIntersection(pressed)
    }

    func isComplete(at time: TimeInterval) -> Bool {
        guard let start = escapeDownAt, !spoiled else { return false }
        return time - start >= InputLockPolicy.escapeHoldDuration
    }
}

/// A thread whose run loop hosts the input-lock event taps, so they keep running, and keep
/// recognizing exits, while the main thread is busy.
final class InputLockThread: @unchecked Sendable {
    static let shared = InputLockThread()

    private(set) var runLoop: CFRunLoop!

    private init() {
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [unowned self] in
            self.runLoop = CFRunLoopGetCurrent()
            // A port keeps the run loop alive while no tap is attached.
            RunLoop.current.add(NSMachPort(), forMode: .default)
            ready.signal()
            while true {
                CFRunLoopRun()
            }
        }
        thread.name = "com.maxyu.macswitch.input-lock"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
    }
}

/// One input lock: a keyboard-blocking event tap plus every exit that does not depend on AppKit.
/// `start` and `stop` run on the main thread; `requestEnd` may run anywhere.
final class InputLockEngine: @unchecked Sendable {
    typealias EndHandler = @MainActor @Sendable (InputLockEndReason) -> Void

    static let logger = Logger(subsystem: "com.maxyu.macswitch", category: "InputLock")

    private static let modifierFlags: CGEventFlags = [
        .maskShift, .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn
    ]

    let mode: InputLockMode
    private let lock = NSLock()
    /// The time limit, stalls, Esc holds and tap removal. The permission and tap-state checks,
    /// which wait on other processes, run on `healthQueue` instead, so a hang there cannot stop these.
    private let queue = DispatchQueue(label: "com.maxyu.macswitch.input-lock-watchdog", qos: .userInteractive)
    private let healthQueue = DispatchQueue(label: "com.maxyu.macswitch.input-lock-health", qos: .utility)

    // Guarded by `lock`.
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var session = 0
    private var ending = true
    private var deadline: Date?
    private var lastMainBeat: TimeInterval = 0
    private var escape = EscapeHoldTracker()
    private var onEnd: EndHandler?
    /// The session whose permission and tap-state check is running, if any.
    private var healthCheckSession: Int?
    /// After Esc ends a session, the tap swallows the rest of that press, so its repeats do not
    /// reach the app behind. The tap outlives the session until Esc is released.
    private var drainingEscape = false
    private var drainTap: CFMachPort?
    private var drainSource: CFRunLoopSource?
    /// Identifies the kept tap, so a timer from an earlier drain cannot remove a later one.
    private var drainGeneration = 0

    // Watchdog queue only.
    private var watchdogTicks = 0

    // Main thread only.
    private var watchdog: DispatchSourceTimer?
    private var heartbeat: Timer?
    private var systemObserver: InputLockSystemObserver?
    private var activity: NSObjectProtocol?

    init(mode: InputLockMode) {
        self.mode = mode
    }

    deinit {
        // Engines live as long as the app. This only protects the tap's unretained pointer.
        watchdog?.cancel()
        systemObserver?.invalidate()
        Self.removeTap(tap, source: tapSource)
        Self.removeTap(drainTap, source: drainSource)
    }

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return tap != nil
    }

    @MainActor
    func start(until endDate: Date, onEnd: @escaping EndHandler) -> String? {
        if isActive { return nil }

        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            return "Accessibility permission is required."
        }
        // Event taps get no keys while another app has Secure Keyboard Entry on, so nothing
        // would be blocked.
        guard !IsSecureEventInputEnabled() else {
            return InputLockPolicy.secureInputMessage
        }
        finishEscapeRelease()

        // Keys only: the pointer, trackpad gestures and touches keep working.
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
            | (1 << CGEventMask(InputLockPolicy.systemDefinedEventType))
        // The tap holds an unretained pointer; engines live as long as the app.
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let newTap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: inputLockTapCallback,
            userInfo: refcon
        ) else {
            return "Could not create the input event tap."
        }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0) else {
            CFMachPortInvalidate(newTap)
            return "Could not attach the input event tap."
        }

        lock.lock()
        session += 1
        tap = newTap
        tapSource = source
        ending = false
        deadline = endDate
        lastMainBeat = ProcessInfo.processInfo.systemUptime
        escape = EscapeHoldTracker()
        healthCheckSession = nil
        self.onEnd = onEnd
        lock.unlock()

        let runLoop = InputLockThread.shared.runLoop
        CFRunLoopAddSource(runLoop, source, .commonModes)
        CGEvent.tapEnable(tap: newTap, enable: true)
        CFRunLoopWakeUp(runLoop)
        guard CGEvent.tapIsEnabled(tap: newTap) else {
            stop()
            return "Could not enable the input event tap."
        }

        // App Nap would slow the heartbeat and look like a stalled app. Idle sleep stays allowed.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
            reason: "Keyboard is locked"
        )
        startHeartbeat()
        startWatchdog()
        systemObserver = InputLockSystemObserver(endsOnSpaceChange: mode.endsOnSpaceChange) { [weak self] reason in
            self?.requestEnd(reason)
        }
        Self.logger.notice(
            "Input lock started: \(String(describing: self.mode), privacy: .public), ends in \(Int(endDate.timeIntervalSinceNow.rounded()), privacy: .public) s"
        )
        return nil
    }

    /// Ends the session at once: the keyboard is released before anything else happens.
    @MainActor
    func stop() {
        let escapeHeld = CGEventSource.keyState(.hidSystemState, key: CGKeyCode(InputLockPolicy.escapeKeyCode))
        lock.lock()
        let oldTap = tap
        let oldSource = tapSource
        tap = nil
        tapSource = nil
        ending = true
        deadline = nil
        onEnd = nil
        // Esc ended the session and is still held: keep the tap to swallow the rest of it.
        let keepsTapForEscape = drainingEscape && escapeHeld && oldTap != nil
        if keepsTapForEscape {
            drainTap = oldTap
            drainSource = oldSource
            drainGeneration += 1
        } else {
            drainingEscape = false
        }
        let generation = drainGeneration
        lock.unlock()

        if keepsTapForEscape {
            queue.asyncAfter(deadline: .now() + InputLockPolicy.escapeReleaseTimeout) { [weak self] in
                self?.finishEscapeRelease(generation: generation)
            }
        } else {
            Self.removeTap(oldTap, source: oldSource)
        }
        watchdog?.cancel()
        watchdog = nil
        heartbeat?.invalidate()
        heartbeat = nil
        systemObserver?.invalidate()
        systemObserver = nil
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
        }
        activity = nil
    }

    /// Asks the main thread to finish the session. Lock Keyboard releases the keys at once;
    /// Screen Cleaning keeps them blocked until its black screen is gone, since keys would
    /// otherwise reach an app the user cannot see. With `session`, only that session is
    /// ended, so a late check cannot end a newer one.
    func requestEnd(_ reason: InputLockEndReason, session expected: Int? = nil) {
        lock.lock()
        guard !ending, let currentTap = tap, expected == nil || expected == session else {
            lock.unlock()
            return
        }
        ending = true
        let endingSession = session
        // Esc is still down when a hold completes; the tap swallows it until it is released.
        drainingEscape = reason == .escapeHold
        let releasesNow = mode == .keyboardOnly && !drainingEscape
        lock.unlock()

        if releasesNow {
            CGEvent.tapEnable(tap: currentTap, enable: false)
        }
        Self.logger.notice("Input lock ending: \(reason.rawValue, privacy: .public)")
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // A session started after this request is not the one that asked to end.
            self.lock.lock()
            let handler = self.session == endingSession && self.tap != nil ? self.onEnd : nil
            self.lock.unlock()
            MainActor.assumeIsolated {
                handler?(reason)
            }
        }
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if ScreenCleanExitPolicy.requiresFailSafeExit(type: type) {
            requestEnd(.tapDisabled)
            return Unmanaged.passUnretained(event)
        }
        let isKey = type == .keyDown || type == .keyUp || type == .flagsChanged
        let isSystemKey = type.rawValue == InputLockPolicy.systemDefinedEventType
        guard isKey || isSystemKey else { return Unmanaged.passUnretained(event) }
        let keyCode = isKey ? event.getIntegerValueField(.keyboardEventKeycode) : -1

        lock.lock()
        if ending {
            return handleWhileEnding(type: type, keyCode: keyCode, event: event)
        }
        if isSystemKey {
            lock.unlock()
            guard let systemEvent = NSEvent(cgEvent: event) else { return Unmanaged.passUnretained(event) }
            let blocks = InputLockPolicy.blocksSystemKey(subtype: Int(systemEvent.subtype.rawValue), data1: systemEvent.data1)
            return blocks ? nil : Unmanaged.passUnretained(event)
        }
        let trackedKeys = escape.otherKeysDown
        lock.unlock()

        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        var pressed: Set<Int64>?
        if type == .keyDown, keyCode == InputLockPolicy.escapeKeyCode, !isRepeat, !trackedKeys.isEmpty {
            // Asked outside the lock; the hardware state shows which tracked keys are still down.
            pressed = trackedKeys.filter { CGEventSource.keyState(.hidSystemState, key: CGKeyCode(truncatingIfNeeded: $0)) }
        }

        lock.lock()
        if ending {
            return handleWhileEnding(type: type, keyCode: keyCode, event: event)
        }
        if let pressed {
            escape.keepOnly(pressed: pressed)
        }
        var startsHold = false
        switch type {
        case .keyDown:
            startsHold = escape.keyDown(keyCode, isRepeat: isRepeat, at: ProcessInfo.processInfo.systemUptime)
        case .keyUp:
            escape.keyUp(keyCode)
        default:
            escape.modifiersChanged(anyDown: !event.flags.intersection(Self.modifierFlags).isEmpty)
        }
        let currentSession = session
        lock.unlock()
        if startsHold {
            scheduleEscapeCheck(session: currentSession)
        }
        return nil
    }

    /// Decides a key event once a session is ending or over. Called with `lock` held; unlocks it.
    private func handleWhileEnding(type: CGEventType, keyCode: Int64, event: CGEvent) -> Unmanaged<CGEvent>? {
        let isEscape = keyCode == InputLockPolicy.escapeKeyCode && (type == .keyDown || type == .keyUp)
        if drainingEscape, isEscape {
            let released = type == .keyUp
            if released { drainingEscape = false }
            let generation = drainGeneration
            lock.unlock()
            if released {
                queue.async { [weak self] in self?.finishEscapeRelease(generation: generation) }
            }
            return nil
        }
        // Until the main thread takes the black screen down, keys stay blocked.
        let blocks = mode == .screenClean && tap != nil
        lock.unlock()
        return blocks ? nil : Unmanaged.passUnretained(event)
    }

    private func scheduleEscapeCheck(session expected: Int) {
        queue.asyncAfter(deadline: .now() + InputLockPolicy.escapeHoldDuration + 0.05) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let complete = self.session == expected
                && !self.ending
                && self.escape.isComplete(at: ProcessInfo.processInfo.systemUptime)
            self.lock.unlock()
            if complete {
                self.requestEnd(.escapeHold, session: expected)
            }
        }
    }

    /// Removes the tap kept for a held Esc. With `generation`, only that drain is finished.
    private func finishEscapeRelease(generation: Int? = nil) {
        lock.lock()
        if let generation, generation != drainGeneration {
            lock.unlock()
            return
        }
        let oldTap = drainTap
        let oldSource = drainSource
        drainTap = nil
        drainSource = nil
        drainingEscape = false
        lock.unlock()
        Self.removeTap(oldTap, source: oldSource)
    }

    private static func removeTap(_ tap: CFMachPort?, source: CFRunLoopSource?) {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source {
            CFRunLoopRemoveSource(InputLockThread.shared.runLoop, source, .commonModes)
        }
        if let tap {
            CFMachPortInvalidate(tap)
        }
    }

    @MainActor
    private func startHeartbeat() {
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.beat()
            }
        }
        timer.tolerance = 0
        RunLoop.main.add(timer, forMode: .common)
        heartbeat = timer
    }

    @MainActor
    private func beat() {
        lock.lock()
        lastMainBeat = ProcessInfo.processInfo.systemUptime
        let currentSession = session
        lock.unlock()
        // With Secure Keyboard Entry on, the tap gets no keys: nothing is blocked any more.
        if IsSecureEventInputEnabled() {
            requestEnd(.secureInput, session: currentSession)
        }
    }

    @MainActor
    private func startWatchdog() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.watchdogTicks += 1
            self.watchdogTick(checksHealth: self.watchdogTicks % 4 == 0)
        }
        timer.resume()
        watchdog = timer
    }

    private func watchdogTick(checksHealth: Bool) {
        lock.lock()
        let hasTap = tap != nil
        let alreadyEnding = ending
        let currentSession = session
        let silence = ProcessInfo.processInfo.systemUptime - lastMainBeat
        let expired = deadline.map { Date() >= $0 } ?? false
        let canCheckHealth = checksHealth && hasTap && !alreadyEnding && healthCheckSession == nil
        lock.unlock()
        guard hasTap else { return }

        switch InputLockPolicy.stallAction(silence: silence, showsOverlay: mode == .screenClean) {
        case .terminate:
            Self.logger.fault("App stopped responding for \(Int(silence), privacy: .public) s during Screen Cleaning; quitting to remove the black screen")
            // Only the main thread can take the black screen down, and it is not running.
            _exit(EXIT_FAILURE)
        case .release:
            requestEnd(.appStalled, session: currentSession)
            return
        case .none:
            break
        }
        guard !alreadyEnding else { return }

        if expired {
            requestEnd(.timeLimit, session: currentSession)
        } else if canCheckHealth {
            lock.lock()
            healthCheckSession = currentSession
            lock.unlock()
            healthQueue.async { [weak self] in
                self?.checkHealth(session: currentSession)
            }
        }
    }

    private func checkHealth(session expected: Int) {
        lock.lock()
        let currentTap = session == expected ? tap : nil
        lock.unlock()
        defer {
            lock.lock()
            if healthCheckSession == expected { healthCheckSession = nil }
            lock.unlock()
        }
        guard let currentTap else { return }
        if !CGEvent.tapIsEnabled(tap: currentTap) {
            requestEnd(.tapDisabled, session: expected)
        } else if !AXIsProcessTrusted() {
            requestEnd(.permissionLost, session: expected)
        }
    }
}

private let inputLockTapCallback: CGEventTapCallBack = { _, type, event, refcon in
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let engine = Unmanaged<InputLockEngine>.fromOpaque(refcon).takeUnretainedValue()
    return engine.handle(type: type, event: event)
}

/// Ends an input lock when the Mac sleeps, locks, switches user or changes displays, and
/// Screen Cleaning when you switch desktops. Distributed notifications are delivered
/// immediately: Mac Switch is rarely the active app.
private final class InputLockSystemObserver: NSObject {
    private let onEvent: @Sendable (InputLockEndReason) -> Void
    private let screenFrames: [CGRect]

    @MainActor
    init(endsOnSpaceChange: Bool, onEvent: @escaping @Sendable (InputLockEndReason) -> Void) {
        self.onEvent = onEvent
        self.screenFrames = NSScreen.screens.map(\.frame)
        super.init()

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(systemWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displaysDidSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(sessionDidResignActive), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        if endsOnSpaceChange {
            workspace.addObserver(self, selector: #selector(activeSpaceDidChange), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        }

        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(
            self,
            selector: #selector(screenDidLock),
            name: NSNotification.Name("com.apple.screenIsLocked"),
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
        distributed.addObserver(
            self,
            selector: #selector(screenSaverDidStart),
            name: NSNotification.Name("com.apple.screensaver.didstart"),
            object: nil,
            suspensionBehavior: .deliverImmediately
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    func invalidate() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func systemWillSleep(_ notification: Notification) { onEvent(.systemSleep) }
    @objc private func displaysDidSleep(_ notification: Notification) { onEvent(.displaySleep) }
    @objc private func sessionDidResignActive(_ notification: Notification) { onEvent(.sessionSwitched) }
    @objc private func activeSpaceDidChange(_ notification: Notification) { onEvent(.spaceChanged) }
    @objc private func screenDidLock(_ notification: Notification) { onEvent(.screenLocked) }
    @objc private func screenSaverDidStart(_ notification: Notification) { onEvent(.screenSaverStarted) }

    @objc private func screenParametersDidChange(_ notification: Notification) {
        let frames = MainActor.assumeIsolated { NSScreen.screens.map(\.frame) }
        if frames != screenFrames {
            onEvent(.displaysChanged)
        }
    }
}
