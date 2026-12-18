import AppKit
import SwiftUI

/// Lock Keyboard: blocks keys until the switch is turned off, Esc is held for three seconds,
/// the screen locks or the Mac sleeps, or the time limit passes. The pointer keeps working.
@MainActor
final class KeyboardLocker {
    var onFinished: (() -> Void)?
    private(set) var lastEndReason: InputLockEndReason?

    private let engine = InputLockEngine(mode: .keyboardOnly)
    private let timeLimit: TimeInterval

    init(timeLimit: TimeInterval = InputLockPolicy.keyboardLockTimeLimit) {
        self.timeLimit = timeLimit
    }

    func snapshot() -> SwitchSnapshot {
        guard engine.isActive || AccessibilityPermission.isTrusted else {
            return SwitchSnapshot(
                isOn: false,
                isAvailable: true,
                subtitle: "Accessibility permission required",
                warning: "Open System Settings"
            )
        }
        return SwitchSnapshot(
            isOn: engine.isActive,
            isAvailable: true,
            subtitle: engine.isActive ? "Hold Esc for 3 seconds to unlock" : nil,
            warning: nil
        )
    }

    func setEnabled(_ enabled: Bool) -> String? {
        guard enabled else {
            if engine.isActive {
                lastEndReason = .switchedOff
                InputLockEngine.logger.notice("Lock Keyboard ended: switchedOff")
            }
            engine.stop()
            return engine.isActive ? "Could not stop the keyboard lock event tap." : nil
        }
        if engine.isActive { return nil }
        lastEndReason = nil
        return engine.start(
            until: Date().addingTimeInterval(timeLimit),
            onEnd: { [weak self] reason in self?.finish(reason) }
        )
    }

    private func finish(_ reason: InputLockEndReason) {
        let wasActive = engine.isActive
        engine.stop()
        if wasActive {
            lastEndReason = reason
            InputLockEngine.logger.notice("Lock Keyboard ended: \(reason.rawValue, privacy: .public)")
            onFinished?()
        }
    }
}

/// Screen Cleaning: every display goes black and the keyboard is blocked. There is nothing to
/// click: you leave by holding Esc, swiping to another desktop, locking the screen or closing
/// the lid, and the session also ends by itself. The black panels stay on the desktop they
/// started on and never activate Mac Switch.
@MainActor
final class ScreenCleaner {
    static let exitHint = "Hold Esc for 3 seconds to exit"

    var onFinished: (() -> Void)?
    private(set) var lastEndReason: InputLockEndReason?

    private let engine = InputLockEngine(mode: .screenClean)
    private let timeLimit: TimeInterval
    private var panels: [ScreenCleanPanel] = []

    init(timeLimit: TimeInterval = InputLockPolicy.screenCleanTimeLimit) {
        self.timeLimit = timeLimit
    }

    deinit {
        MainActor.assumeIsolated {
            finish(.switchedOff)
        }
    }

    var isActive: Bool { !panels.isEmpty || engine.isActive }

    func snapshot() -> SwitchSnapshot {
        guard isActive || AccessibilityPermission.isTrusted else {
            return SwitchSnapshot(
                isOn: false,
                isAvailable: true,
                subtitle: "Accessibility permission required",
                warning: "Open System Settings"
            )
        }
        // Shown before you start, so you know the way out before the screen goes black.
        return SwitchSnapshot(isOn: isActive, isAvailable: true, subtitle: Self.exitHint, warning: nil)
    }

    func setEnabled(_ enabled: Bool) -> String? {
        guard enabled else {
            finish(.switchedOff)
            return isActive ? "Could not exit screen cleaning mode." : nil
        }
        if isActive { return nil }

        lastEndReason = nil
        if let error = engine.start(
            until: Date().addingTimeInterval(timeLimit),
            onEnd: { [weak self] reason in self?.finish(reason) }
        ) {
            return error
        }
        guard showOverlay() else {
            engine.stop()
            return "No display is available for cleaning mode."
        }
        guard panels.allSatisfy({ $0.isVisible }), engine.isActive else {
            finish(.presentationFailed)
            return "Could not present screen cleaning mode on every display."
        }
        return nil
    }

    private func showOverlay() -> Bool {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return false }
        let language = UserDefaults.standard.string(forKey: "app.language").flatMap(AppLanguage.init(rawValue:)) ?? .system
        let locale = Locale(identifier: language.effectiveLanguage.localeIdentifier)

        panels = screens.map { screen in
            let panel = ScreenCleanPanel(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .screenSaver
            // Not on all desktops: swiping to another desktop leaves the black screen behind.
            panel.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
            panel.hidesOnDeactivate = false
            panel.isOpaque = true
            panel.backgroundColor = .black
            panel.contentView = NSHostingView(rootView: ScreenCleanOverlayView(locale: locale))
            panel.orderFrontRegardless()
            return panel
        }
        if !panels.allSatisfy({ $0.isVisible }) {
            panels.forEach { $0.orderOut(nil) }
            panels.removeAll()
            return false
        }
        return true
    }

    private func finish(_ reason: InputLockEndReason) {
        let wasActive = isActive
        // The keyboard comes back first, then the panels go.
        engine.stop()
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        if wasActive {
            lastEndReason = reason
            InputLockEngine.logger.notice("Screen Cleaning ended: \(reason.rawValue, privacy: .public)")
            onFinished?()
        }
    }
}

/// Like the dashboard, the black panels never make Mac Switch the active app. They take
/// clicks and touches, so wiping the screen does not reach the windows behind.
final class ScreenCleanPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Black, with the way out shown for a moment before it fades away.
struct ScreenCleanOverlayView: View {
    let locale: Locale
    @State private var showsHint = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Text(LocalizedStringKey(ScreenCleaner.exitHint))
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .opacity(showsHint ? 1 : 0)
        }
        .environment(\.locale, locale)
        .task {
            try? await Task.sleep(for: .seconds(InputLockPolicy.screenCleanHintDuration))
            withAnimation(.easeOut(duration: 0.6)) {
                showsHint = false
            }
        }
    }
}
