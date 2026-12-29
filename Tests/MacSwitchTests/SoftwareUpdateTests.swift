import Foundation
import Sparkle
import XCTest
@testable import MacSwitch

@MainActor
final class SoftwareUpdateTests: XCTestCase {
    /// Stands in for the clock, the display, the timer and Sparkle.
    @MainActor
    private final class Mac {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var displayIsAwake = true
        var sessionIsRunning = false
        private(set) var startedChecks = 0
        private(set) var delay: TimeInterval?
        private var action: (@MainActor () -> Void)?

        lazy var retry = UpdateCheckRetry(
            now: { [unowned self] in now },
            isDisplayAwake: { [unowned self] in displayIsAwake },
            schedule: { [unowned self] delay, action in
                self.delay = delay
                self.action = action
                return { [unowned self] in
                    self.delay = nil
                    self.action = nil
                }
            },
            startCheck: { [unowned self] in
                guard !sessionIsRunning else { return false }
                startedChecks += 1
                return true
            }
        )

        func fireTimer() throws {
            let action = try XCTUnwrap(action, "no timer is running")
            now += try XCTUnwrap(delay)
            delay = nil
            self.action = nil
            action()
        }

        func failCheck(_ code: SUError = .downloadError) {
            retry.checkFinished(.updatesInBackground, error: SoftwareUpdateTests.sparkleError(code))
        }
    }

    private nonisolated static func sparkleError(_ code: SUError) -> NSError {
        NSError(domain: SUSparkleErrorDomain, code: Int(code.rawValue))
    }

    func testCheckThatFailedDuringSleepRunsAgainOnceTheDisplayIsOn() throws {
        let mac = Mac()
        mac.displayIsAwake = false
        mac.failCheck()

        try mac.fireTimer()
        XCTAssertEqual(mac.startedChecks, 0, "the Mac is still asleep")
        XCTAssertTrue(mac.retry.isPending)
        XCTAssertNil(mac.delay, "nothing polls while the display is off")

        mac.now += 8 * 60 * 60
        mac.displayIsAwake = true
        mac.retry.macDidWake()
        XCTAssertEqual(mac.delay, UpdateCheckRetry.settleDelay, "the network needs a moment after waking")
        try mac.fireTimer()
        XCTAssertEqual(mac.startedChecks, 1)
    }

    func testMaintenanceWakeDoesNotRunTheCheck() throws {
        let mac = Mac()
        mac.displayIsAwake = false
        mac.failCheck()
        mac.retry.macDidWake()
        try mac.fireTimer()
        XCTAssertEqual(mac.startedChecks, 0)
        XCTAssertTrue(mac.retry.isPending)
    }

    func testRepeatedFailuresWaitLongerUpToTwoHours() throws {
        let mac = Mac()
        var delays: [TimeInterval] = []
        for _ in 0..<6 {
            mac.failCheck()
            delays.append(try XCTUnwrap(mac.delay))
            try mac.fireTimer()
        }
        XCTAssertEqual(delays, [60, 300, 1800, 7200, 7200, 7200])
        XCTAssertEqual(mac.startedChecks, 6)
    }

    func testWakingDoesNotShortenTheWaitAfterRepeatedFailures() throws {
        let mac = Mac()
        for _ in 0..<2 {
            mac.failCheck()
            try mac.fireTimer()
        }
        mac.failCheck()
        mac.now += 600
        mac.retry.macDidWake()
        XCTAssertEqual(mac.delay, 1200)
    }

    func testClockSetBackCannotPostponeTheRetryIndefinitely() {
        let mac = Mac()
        mac.failCheck()
        mac.now -= 30 * 24 * 60 * 60
        mac.retry.macDidWake()
        XCTAssertEqual(mac.delay, 7200)
    }

    func testRetryWaitsForARunningUpdateSession() throws {
        let mac = Mac()
        mac.failCheck()
        mac.sessionIsRunning = true
        try mac.fireTimer()
        XCTAssertEqual(mac.startedChecks, 0)
        XCTAssertEqual(mac.delay, 60)
        mac.sessionIsRunning = false
        try mac.fireTimer()
        XCTAssertEqual(mac.startedChecks, 1)
    }

    func testReadingTheFeedEndsTheRetriesAndStartsTheWaitsOver() throws {
        let mac = Mac()
        mac.failCheck()
        try mac.fireTimer()
        mac.failCheck()
        mac.retry.reset()
        XCTAssertFalse(mac.retry.isPending)
        XCTAssertNil(mac.delay)
        mac.retry.macDidWake()
        XCTAssertNil(mac.delay, "waking without a failed check does nothing")
        mac.failCheck()
        XCTAssertEqual(mac.delay, 60)
    }

    func testOnlyAutomaticChecksThatCouldNotReadTheFeedAreRepeated() {
        for code in [SUError.downloadError, .appcastParseError] {
            let mac = Mac()
            mac.failCheck(code)
            XCTAssertTrue(mac.retry.isPending, "\(code.rawValue)")
        }
        for code in [SUError.noUpdateError, .signatureError, .installationCanceledError, .invalidFeedURLError] {
            let mac = Mac()
            mac.failCheck(code)
            XCTAssertFalse(mac.retry.isPending, "\(code.rawValue)")
        }

        let mac = Mac()
        mac.retry.checkFinished(.updatesInBackground, error: nil)
        mac.retry.checkFinished(.updatesInBackground, error: URLError(.timedOut))
        mac.retry.checkFinished(.updates, error: Self.sparkleError(.downloadError))
        XCTAssertFalse(mac.retry.isPending, "Sparkle already shows the error of a check the user started")
    }

    func testMenuOffersTheFoundVersionUntilItIsGone() throws {
        let manager = SoftwareUpdateManager.shared
        let updater = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: nil,
            userDriverDelegate: nil
        ).updater
        defer { manager.updaterDidNotFindUpdate(updater, error: Self.sparkleError(.noUpdateError)) }

        XCTAssertNil(manager.availableVersion)
        manager.updater(updater, didFindValidUpdate: SUAppcastItem.empty())
        XCTAssertNotNil(manager.availableVersion)
        manager.updater(
            updater,
            didFinishUpdateCycleFor: .updatesInBackground,
            error: Self.sparkleError(.installationCanceledError)
        )
        XCTAssertNotNil(manager.availableVersion, "closing the window keeps the menu entry")
        manager.updaterDidNotFindUpdate(updater, error: Self.sparkleError(.noUpdateError))
        XCTAssertNil(manager.availableVersion)
    }

    /// Sparkle's delegate methods are optional, so a misspelled one compiles and is never called.
    func testSparkleCanCallEveryDelegateMethod() {
        let manager = SoftwareUpdateManager.shared
        for selector in [
            "updater:didFinishLoadingAppcast:",
            "updater:didFindValidUpdate:",
            "updaterDidNotFindUpdate:error:",
            "updater:userDidMakeChoice:forUpdate:state:",
            "updater:didFinishUpdateCycleForUpdateCheck:error:",
            "updater:didAbortWithError:",
            "supportsGentleScheduledUpdateReminders"
        ] {
            XCTAssertTrue(manager.responds(to: NSSelectorFromString(selector)), selector)
        }
        XCTAssertTrue(manager.supportsGentleScheduledUpdateReminders)
    }

    func testUpdateBannerMakesRoomInTheMenu() {
        let plain = DashboardLayout.height(visibleCount: 5, showsError: false)
        let withUpdate = DashboardLayout.height(visibleCount: 5, showsError: false, showsUpdate: true)
        XCTAssertEqual(withUpdate - plain, 45)
        XCTAssertEqual(
            DashboardLayout.height(visibleCount: 20, showsError: true, showsUpdate: true),
            DashboardLayout.maxHeight
        )
    }
}
