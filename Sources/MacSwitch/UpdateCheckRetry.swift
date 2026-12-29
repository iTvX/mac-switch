import CoreGraphics
import Foundation
import Sparkle

/// Repeats an automatic update check that could not read the update feed.
///
/// Sparkle's daily timer also fires while the Mac is briefly awake for maintenance with the
/// display off. The network is often not ready then, the check fails without a message, and
/// Sparkle waits another day. A retry waits until the display is on.
@MainActor
final class UpdateCheckRetry {
    typealias Cancellation = @MainActor () -> Void

    /// Waits after consecutive failures; the last one repeats.
    static let delays: [TimeInterval] = [60, 5 * 60, 30 * 60, 2 * 60 * 60]
    /// Time for Wi-Fi and a VPN to come back after the display turns on.
    static let settleDelay: TimeInterval = 30

    private let now: () -> Date
    private let isDisplayAwake: () -> Bool
    private let schedule: (TimeInterval, @escaping @MainActor () -> Void) -> Cancellation
    /// Starts a check. Returns false when another update session is running.
    private let startCheck: () -> Bool

    private var failureCount = 0
    private var notBefore: Date?
    private var cancelTimer: Cancellation?

    var isPending: Bool { notBefore != nil }

    init(
        now: @escaping () -> Date = Date.init,
        isDisplayAwake: @escaping () -> Bool = { CGDisplayIsAsleep(CGMainDisplayID()) == 0 },
        schedule: @escaping (TimeInterval, @escaping @MainActor () -> Void) -> Cancellation = UpdateCheckRetry.scheduleTimer,
        startCheck: @escaping () -> Bool
    ) {
        self.now = now
        self.isDisplayAwake = isDisplayAwake
        self.schedule = schedule
        self.startCheck = startCheck
    }

    func checkFinished(_ updateCheck: SPUUpdateCheck, error: Error?) {
        guard updateCheck == .updatesInBackground, Self.couldNotReadFeed(error) else { return }
        let delay = Self.delays[min(failureCount, Self.delays.count - 1)]
        failureCount += 1
        notBefore = now().addingTimeInterval(delay)
        startTimer(after: delay)
    }

    /// The feed was read, or checks are switched off: there is nothing left to repeat.
    func reset() {
        failureCount = 0
        notBefore = nil
        stopTimer()
    }

    /// Call when the Mac or its display wakes. Timers do not advance during sleep.
    func macDidWake() {
        guard let notBefore else { return }
        // The upper bound covers a clock that was set back.
        let remaining = min(notBefore.timeIntervalSince(now()), Self.delays[Self.delays.count - 1])
        startTimer(after: max(Self.settleDelay, remaining))
    }

    private func timerFired() {
        cancelTimer = nil
        // With the display off, macDidWake() continues from here.
        guard isPending, isDisplayAwake() else { return }
        if !startCheck() {
            startTimer(after: Self.delays[0])
        }
    }

    private func startTimer(after delay: TimeInterval) {
        stopTimer()
        cancelTimer = schedule(delay) { [weak self] in self?.timerFired() }
    }

    private func stopTimer() {
        cancelTimer?()
        cancelTimer = nil
    }

    static func couldNotReadFeed(_ error: Error?) -> Bool {
        guard let error = error as NSError?, error.domain == SUSparkleErrorDomain else { return false }
        // A feed that arrived incomplete is a parse error.
        return [SUError.downloadError, .appcastParseError].contains { Int($0.rawValue) == error.code }
    }

    nonisolated static func scheduleTimer(
        after delay: TimeInterval,
        action: @escaping @MainActor () -> Void
    ) -> Cancellation {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in
            MainActor.assumeIsolated { action() }
        }
        RunLoop.main.add(timer, forMode: .common)
        return { timer.invalidate() }
    }
}
