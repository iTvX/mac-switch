import XCTest
@testable import MacSwitch

final class NightShiftBehaviorTests: XCTestCase {
    func testSnapshotUsesEnabledInsteadOfActive() {
        let disabledClient = FakeNightShiftClient(state: makeState(active: true, enabled: false))
        let disabledSwitch = makeSwitch(disabledClient)
        XCTAssertFalse(disabledSwitch.snapshot().isOn)

        let legacyClient = FakeNightShiftClient(state: makeState(active: false, enabled: true))
        let legacySwitch = makeSwitch(legacyClient)
        let legacySnapshot = legacySwitch.snapshot()
        XCTAssertTrue(legacySnapshot.isOn)
        XCTAssertEqual(legacySnapshot.warning, "Enabled, but macOS is not applying Night Shift")
    }

    func testEnableUsesSetEnabledWhenFeatureIsAlreadyActive() {
        let client = FakeNightShiftClient(state: makeState(active: true, enabled: false))
        let nightShift = makeSwitch(client)

        XCTAssertNil(nightShift.setEnabled(true))
        XCTAssertEqual(client.operations, [.setEnabled(true)])
        XCTAssertEqual(client.state?.enabled, true)
    }

    func testEnableRepairsLegacyInactiveStateBeforeSettingEnabled() {
        let client = FakeNightShiftClient(state: makeState(active: false, enabled: false))
        let nightShift = makeSwitch(client)

        XCTAssertNil(nightShift.setEnabled(true))
        XCTAssertEqual(client.operations, [.setActive(true), .setEnabled(true)])
        XCTAssertEqual(client.state?.active, true)
        XCTAssertEqual(client.state?.enabled, true)
    }

    func testDisableNeverDisablesTheNightShiftMasterState() {
        let client = FakeNightShiftClient(state: makeState(active: true, enabled: true))
        let nightShift = makeSwitch(client)

        XCTAssertNil(nightShift.setEnabled(false))
        XCTAssertEqual(client.operations, [.setEnabled(false)])
        XCTAssertEqual(client.state?.active, true)
        XCTAssertEqual(client.state?.enabled, false)
    }

    func testCustomScheduleIsPreservedAcrossModeChanges() {
        let custom = NightShiftScheduleState(
            start: TimeOfDay(hour: 21, minute: 30),
            end: TimeOfDay(hour: 7, minute: 15)
        )
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: true, mode: .custom, schedule: custom)
        )
        let nightShift = makeSwitch(client)

        XCTAssertNil(nightShift.applySchedule(.sunsetToSunrise, customSchedule: custom))
        XCTAssertEqual(client.operations, [.setScheduleMode(.sunsetToSunrise)])
        XCTAssertEqual(client.state?.schedule, custom)

        client.operations.removeAll()
        let updated = NightShiftScheduleState(
            start: TimeOfDay(hour: 22, minute: 0),
            end: TimeOfDay(hour: 6, minute: 45)
        )
        XCTAssertNil(nightShift.applySchedule(.custom, customSchedule: updated))
        XCTAssertEqual(client.operations, [.setSchedule(updated), .setScheduleMode(.custom)])
        XCTAssertEqual(client.state?.scheduleMode, .custom)
        XCTAssertEqual(client.state?.schedule, updated)
    }

    func testSubtitleShowsWhenMacOSWillChangeACustomSchedule() {
        let calendar = utcCalendar
        var state = makeState(active: true, enabled: true, mode: .custom, schedule: .defaultSchedule)

        XCTAssertEqual(subtitle(state, at: date(hour: 23), calendar), "On until tomorrow 07:00")
        XCTAssertEqual(subtitle(state, at: date(hour: 1), calendar), "On until 07:00")

        state.enabled = false
        XCTAssertEqual(subtitle(state, at: date(hour: 15), calendar), "Off until 22:00")
        state.override = .offUntilNextTransition
        XCTAssertEqual(subtitle(state, at: date(hour: 23), calendar), "Off until tomorrow 22:00")
    }

    func testSubtitleUsesReportedSunTimesAndFallsBackToWords() {
        let calendar = utcCalendar
        let sunTimes = NightShiftSunTimes(
            sunrises: [date(hour: 7, minute: 4), date(day: 28, hour: 7, minute: 5)],
            sunsets: [date(hour: 18, minute: 55), date(day: 28, hour: 18, minute: 53)]
        )
        var state = makeState(active: true, enabled: true, mode: .sunsetToSunrise)
        state.sunTimes = sunTimes

        XCTAssertEqual(subtitle(state, at: date(hour: 23), calendar), "On until tomorrow 07:05")
        state.enabled = false
        XCTAssertEqual(subtitle(state, at: date(hour: 12), calendar), "Off until 18:55")

        state.sunTimes = nil
        XCTAssertEqual(subtitle(state, at: date(hour: 12), calendar), "Off until sunset")
        state.enabled = true
        XCTAssertEqual(subtitle(state, at: date(hour: 23), calendar), "On until sunrise")
    }

    func testManualOnWithoutScheduleEndsAtStoredEndTime() {
        let calendar = utcCalendar
        var state = makeState(active: true, enabled: true, mode: .off, schedule: .defaultSchedule)
        state.override = .onUntilNextTransition

        XCTAssertEqual(subtitle(state, at: date(hour: 20), calendar), "On until tomorrow 07:00")
        state.enabled = false
        state.override = NightShiftOverride.none
        XCTAssertNil(subtitle(state, at: date(hour: 20), calendar))
    }

    func testSessionOverridesHaveNoPredictableEnd() {
        var state = makeState(active: true, enabled: true, mode: .custom)
        state.override = .onForSession
        XCTAssertNil(subtitle(state, at: date(hour: 23), utcCalendar))
    }

    func testAlwaysOnIsRecognizedFromTheNativeSchedule() {
        let alwaysOn = NightShiftAlwaysOn.schedule(resumingAt: TimeOfDay(hour: 5, minute: 0))
        XCTAssertEqual(alwaysOn, NightShiftScheduleState(start: .init(hour: 5, minute: 0), end: .init(hour: 4, minute: 59)))
        XCTAssertEqual(NightShiftAlwaysOn.schedule(resumingAt: .init(hour: 0, minute: 0)).end, TimeOfDay(hour: 23, minute: 59))
        XCTAssertEqual(NightShiftSchedulePreset.current(mode: .custom, schedule: alwaysOn), .alwaysOn)
        XCTAssertEqual(NightShiftSchedulePreset.current(mode: .custom, schedule: .defaultSchedule), .custom)

        var state = makeState(active: true, enabled: true, mode: .custom, schedule: alwaysOn)
        XCTAssertEqual(subtitle(state, at: date(hour: 23), utcCalendar), "Always on")
        state.enabled = false
        state.override = .offUntilNextTransition
        XCTAssertEqual(subtitle(state, at: date(hour: 23), utcCalendar), "Off until tomorrow 05:00")
    }

    func testAlwaysOnSavesThePreviousScheduleAndLeavingItRestoresTheCustomTimes() {
        let clock = TestClock(date(hour: 14))
        let previous = NightShiftScheduleState(start: .init(hour: 21, minute: 0), end: .init(hour: 6, minute: 30))
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: false, mode: .custom, schedule: previous),
            clock: clock
        )
        let nightShift = makeSwitch(client, clock: clock)

        XCTAssertNil(nightShift.applySchedule(.alwaysOn, customSchedule: previous))
        XCTAssertEqual(client.state?.schedule, NightShiftAlwaysOn.schedule(resumingAt: NightShiftAlwaysOn.defaultResumeTime))
        XCTAssertEqual(client.state?.enabled, true)
        XCTAssertEqual(nightShift.restoredCustomSchedule, previous)

        XCTAssertNil(nightShift.applySchedule(.sunsetToSunrise, customSchedule: previous))
        XCTAssertEqual(client.state?.scheduleMode, .sunsetToSunrise)
        XCTAssertEqual(client.state?.schedule, previous)
        XCTAssertNil(nightShift.scheduleBackup)
    }

    func testAlwaysOnKeepsAnExistingFullDaySchedule() {
        let existing = NightShiftAlwaysOn.schedule(resumingAt: .init(hour: 3, minute: 30))
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: true, mode: .custom, schedule: existing),
            clock: TestClock(date(hour: 14))
        )
        let nightShift = makeSwitch(client)

        XCTAssertNil(nightShift.applySchedule(.alwaysOn, customSchedule: .defaultSchedule))
        XCTAssertFalse(client.operations.contains(.setSchedule(NightShiftAlwaysOn.schedule(resumingAt: NightShiftAlwaysOn.defaultResumeTime))))
        XCTAssertEqual(client.state?.schedule, existing)
    }

    func testLeavingAlwaysOnHandsControlBackToTheSchedule() {
        let clock = TestClock(date(hour: 14))
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: false, mode: .custom, schedule: .defaultSchedule),
            clock: clock
        )
        let nightShift = makeSwitch(client, clock: clock)
        XCTAssertNil(nightShift.applySchedule(.alwaysOn, customSchedule: .defaultSchedule))
        XCTAssertEqual(client.state?.enabled, true)
        XCTAssertEqual(client.state?.override, .onUntilNextTransition)

        // Same custom mode, so macOS keeps that change; 22:00-07:00 must still be off at 14:00.
        XCTAssertNil(nightShift.applySchedule(.custom, customSchedule: .defaultSchedule))
        XCTAssertEqual(client.state?.schedule, .defaultSchedule)
        XCTAssertEqual(client.state?.enabled, false)
        XCTAssertEqual(client.state?.override, .offUntilNextTransition)
    }

    func testEditingCustomTimesKeepsAManualChange() {
        let clock = TestClock(date(hour: 14))
        var state = makeState(active: true, enabled: true, mode: .custom, schedule: .defaultSchedule)
        state.override = .onUntilNextTransition
        let client = FakeNightShiftClient(state: state, clock: clock)
        let nightShift = makeSwitch(client, clock: clock)
        let edited = NightShiftScheduleState(start: .init(hour: 21, minute: 0), end: .init(hour: 6, minute: 0))

        XCTAssertNil(nightShift.applySchedule(.custom, customSchedule: edited))
        XCTAssertEqual(client.operations, [.setSchedule(edited)])
        XCTAssertEqual(client.state?.enabled, true, "Only leaving Always On hands over to the schedule")
    }

    func testTheSwitchStaysAsSetUnderAlwaysOn() throws {
        let clock = TestClock(date(hour: 23))
        let alwaysOn = NightShiftAlwaysOn.schedule(resumingAt: NightShiftAlwaysOn.defaultResumeTime)
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: true, mode: .custom, schedule: alwaysOn),
            clock: clock
        )
        let nightShift = makeSwitch(client, clock: clock)

        XCTAssertNil(nightShift.setEnabled(false))
        let off = try XCTUnwrap(client.state)
        XCTAssertEqual(off.scheduleMode, .off, "With the schedule off, macOS has no time at which it turns Night Shift back on")
        XCTAssertEqual(off.schedule, alwaysOn)
        XCTAssertFalse(off.enabled)
        XCTAssertNil(NightShiftSchedulePlanner.until(for: off, now: clock.date, calendar: utcCalendar))
        XCTAssertNil(nightShift.snapshot().subtitle)
        XCTAssertFalse(nightShift.snapshot().isOn)
        XCTAssertEqual(NightShiftSchedulePreset.current(mode: off.scheduleMode, schedule: off.schedule), .alwaysOn)
        XCTAssertNil(nightShift.scheduleBackup)

        clock.date = date(day: 28, hour: 9)
        XCTAssertNil(nightShift.setEnabled(true))
        let on = try XCTUnwrap(client.state)
        XCTAssertTrue(NightShiftAlwaysOn.isActive(on))
        XCTAssertTrue(on.enabled)
        XCTAssertEqual(nightShift.snapshot().subtitle, "Always on")
    }

    func testSwitchingOffInsideTheDailyGapStillTurnsTheScheduleOff() {
        // 04:59, the one minute the full-day schedule leaves out: macOS already reports it off.
        let clock = TestClock(date(hour: 4, minute: 59))
        let alwaysOn = NightShiftAlwaysOn.schedule(resumingAt: NightShiftAlwaysOn.defaultResumeTime)
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: false, mode: .custom, schedule: alwaysOn),
            clock: clock
        )
        let nightShift = makeSwitch(client, clock: clock)

        XCTAssertNil(nightShift.setEnabled(false))
        XCTAssertEqual(client.state?.scheduleMode, .off)
        XCTAssertEqual(client.state?.enabled, false)
    }

    func testChoosingOffAfterSwitchingAlwaysOnOffPutsOrdinaryTimesBack() {
        let clock = TestClock(date(hour: 14))
        let previous = NightShiftScheduleState(start: .init(hour: 21, minute: 0), end: .init(hour: 6, minute: 30))
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: false, mode: .custom, schedule: previous),
            clock: clock
        )
        let nightShift = makeSwitch(client, clock: clock)
        XCTAssertNil(nightShift.applySchedule(.alwaysOn, customSchedule: previous))
        XCTAssertNil(nightShift.setEnabled(false))
        XCTAssertEqual(nightShift.restoredCustomSchedule, previous)

        // Choosing Always On again while it is switched off turns it back on.
        XCTAssertNil(nightShift.applySchedule(.alwaysOn, customSchedule: previous))
        XCTAssertEqual(client.state?.scheduleMode, .custom)
        XCTAssertEqual(client.state?.enabled, true)
        XCTAssertEqual(nightShift.restoredCustomSchedule, previous)

        XCTAssertNil(nightShift.setEnabled(false))
        XCTAssertNil(nightShift.applySchedule(.off, customSchedule: previous))
        XCTAssertEqual(client.state?.scheduleMode, .off)
        XCTAssertEqual(client.state?.schedule, previous, "The stored times also end a manual on, so the full-day ones must go")
        XCTAssertEqual(NightShiftSchedulePreset.current(mode: .off, schedule: previous), .off)
        XCTAssertNil(nightShift.scheduleBackup)

        // With the schedule off and ordinary times, the switch is temporary again.
        client.operations.removeAll()
        XCTAssertNil(nightShift.setEnabled(true))
        XCTAssertEqual(client.operations, [.setEnabled(true)])
        XCTAssertEqual(client.state?.scheduleMode, .off)
    }

    func testAScheduleTurnedOffElsewhereUnderAlwaysOnStillReturnsToAlwaysOn() {
        let alwaysOn = NightShiftAlwaysOn.schedule(resumingAt: .init(hour: 3, minute: 30))
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: false, mode: .off, schedule: alwaysOn),
            clock: TestClock(date(hour: 14))
        )
        let nightShift = makeSwitch(client)

        XCTAssertNil(nightShift.setEnabled(true))
        XCTAssertEqual(client.operations, [.setScheduleMode(.custom)], "Existing full-day times are kept")
        XCTAssertEqual(client.state?.schedule, alwaysOn)
        XCTAssertEqual(client.state?.enabled, true)
    }

    func testTheSwitchCarriesOverKeepTheSwitchAsSetOnce() throws {
        let defaults = InMemoryUserDefaults()
        defaults.set(true, forKey: NightShiftPreferenceKey.legacyKeepsSwitchState)
        let clock = TestClock(date(hour: 23))
        let calendar = utcCalendar
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: true, mode: .custom, schedule: .defaultSchedule),
            clock: clock
        )
        let nightShift = NightShiftSwitch(client: client, defaults: defaults, now: { clock.date }, calendar: { calendar })

        XCTAssertNil(nightShift.setEnabled(false))
        let off = try XCTUnwrap(client.state)
        XCTAssertEqual(off.scheduleMode, .off)
        XCTAssertFalse(off.enabled)
        XCTAssertTrue(NightShiftAlwaysOn.isChosen(off), "The old option kept the switch as set; Always On now does")
        XCTAssertEqual(nightShift.scheduleBackup, NightShiftScheduleBackup(mode: .custom, schedule: .defaultSchedule))
        XCTAssertNil(defaults.object(forKey: NightShiftPreferenceKey.legacyKeepsSwitchState))

        XCTAssertNil(nightShift.setEnabled(true))
        XCTAssertTrue(NightShiftAlwaysOn.isActive(try XCTUnwrap(client.state)))
        XCTAssertEqual(nightShift.restoredCustomSchedule, .defaultSchedule)
    }

    func testTheDefaultSwitchUsesTemporarySystemChanges() {
        let client = FakeNightShiftClient(state: makeState(active: true, enabled: true, mode: .sunsetToSunrise))
        let nightShift = makeSwitch(client)

        XCTAssertNil(nightShift.setEnabled(false))
        XCTAssertEqual(client.operations, [.setEnabled(false)])
        XCTAssertEqual(client.state?.scheduleMode, .sunsetToSunrise)
        XCTAssertNil(nightShift.scheduleBackup)
    }

    func testModeRestoreReturnsToTheScheduleInsteadOfAStaleState() throws {
        let clock = TestClock(date(hour: 22))
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: true, mode: .custom, schedule: .defaultSchedule),
            clock: clock
        )
        client.state?.override = NightShiftOverride.none
        let nightShift = makeSwitch(client, clock: clock)
        let point = try XCTUnwrap(nightShift.captureRestorePoint())
        XCTAssertTrue(point.followsSchedule)

        XCTAssertNil(nightShift.hold(false))
        XCTAssertEqual(client.state?.scheduleMode, .off)

        clock.date = date(day: 28, hour: 9)
        XCTAssertNil(nightShift.restore(point))
        XCTAssertEqual(client.state?.scheduleMode, .custom)
        XCTAssertEqual(client.state?.schedule, .defaultSchedule)
        XCTAssertEqual(client.state?.enabled, false, "Daytime restore must follow the schedule, not the captured on state")
    }

    func testModeRestoreKeepsAManualChangeUntilItWouldHaveEnded() throws {
        let clock = TestClock(date(hour: 15))
        var captured = makeState(active: true, enabled: true, mode: .custom, schedule: .defaultSchedule)
        captured.override = .onUntilNextTransition
        let point = try XCTUnwrap(NightShiftRestorePoint(state: captured, now: clock.date, calendar: utcCalendar))
        XCTAssertFalse(point.followsSchedule)
        XCTAssertEqual(point.overrideExpiry, date(day: 28, hour: 7))

        XCTAssertTrue(point.desiredState(sunTimes: nil, at: date(hour: 16), calendar: utcCalendar))
        XCTAssertFalse(point.desiredState(sunTimes: nil, at: date(day: 28, hour: 8), calendar: utcCalendar))
    }

    func testRestorePointsDecodeAndRoundTrip() throws {
        let point = NightShiftRestorePoint(
            enabled: true,
            mode: .sunsetToSunrise,
            schedule: .defaultSchedule,
            followsSchedule: false,
            overrideExpiry: date(hour: 7)
        )
        let decoded = try JSONDecoder().decode(NightShiftRestorePoint.self, from: JSONEncoder().encode(point))
        XCTAssertEqual(decoded, point)
    }

    func testChangeClassifierExplainsWhoChangedNightShift() {
        let before = makeState(active: true, enabled: true, mode: .sunsetToSunrise)
        var after = before
        after.enabled = false

        XCTAssertEqual(NightShiftChangeClassifier.cause(from: before, to: after, initiatedByMacSwitch: true), .macSwitch)
        XCTAssertEqual(NightShiftChangeClassifier.cause(from: before, to: after, initiatedByMacSwitch: false), .schedule)

        var manual = after
        manual.override = .offUntilNextTransition
        XCTAssertEqual(NightShiftChangeClassifier.cause(from: before, to: manual, initiatedByMacSwitch: false), .manualElsewhere)

        var overridden = before
        overridden.override = .onUntilNextTransition
        var resumed = after
        resumed.override = NightShiftOverride.none
        XCTAssertEqual(NightShiftChangeClassifier.cause(from: overridden, to: resumed, initiatedByMacSwitch: false), .overrideEnded)

        var modeChanged = before
        modeChanged.scheduleMode = .off
        XCTAssertEqual(NightShiftChangeClassifier.cause(from: before, to: modeChanged, initiatedByMacSwitch: false), .scheduleSettings)

        var locationChanged = modeChanged
        locationChanged.sunSchedulePermitted = false
        XCTAssertEqual(NightShiftChangeClassifier.cause(from: before, to: locationChanged, initiatedByMacSwitch: false), .sunSchedulePermission)

        var unavailable = before
        unavailable.available = false
        XCTAssertEqual(NightShiftChangeClassifier.cause(from: before, to: unavailable, initiatedByMacSwitch: false), .availability)

        var strengthOnly = before
        strengthOnly.strength = 0.9
        XCTAssertNil(NightShiftChangeClassifier.cause(from: before, to: strengthOnly, initiatedByMacSwitch: false))
    }

    func testMutationPolicyCoversEveryActiveEnabledCombination() {
        XCTAssertEqual(
            NightShiftStatePolicy.mutations(toReach: true, from: makeState(active: true, enabled: true)),
            []
        )
        XCTAssertEqual(
            NightShiftStatePolicy.mutations(toReach: true, from: makeState(active: true, enabled: false)),
            [.setEnabled(true)]
        )
        XCTAssertEqual(
            NightShiftStatePolicy.mutations(toReach: true, from: makeState(active: false, enabled: true)),
            [.setActive(true), .setEnabled(true)]
        )
        XCTAssertEqual(
            NightShiftStatePolicy.mutations(toReach: true, from: makeState(active: false, enabled: false)),
            [.setActive(true), .setEnabled(true)]
        )
        XCTAssertEqual(
            NightShiftStatePolicy.mutations(toReach: false, from: makeState(active: true, enabled: true)),
            [.setEnabled(false)]
        )
        XCTAssertEqual(
            NightShiftStatePolicy.mutations(toReach: false, from: makeState(active: false, enabled: false)),
            []
        )
    }

    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(day: Int = 27, hour: Int, minute: Int = 0) -> Date {
        utcCalendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))!
    }

    private func subtitle(_ state: NightShiftState, at now: Date, _ calendar: Calendar) -> String? {
        NightShiftSchedulePlanner.subtitle(for: state, now: now, calendar: calendar)
    }

    private func makeSwitch(_ client: FakeNightShiftClient, clock: TestClock? = nil) -> NightShiftSwitch {
        let calendar = utcCalendar
        let clock = clock ?? TestClock(date(hour: 12))
        return NightShiftSwitch(
            client: client,
            defaults: InMemoryUserDefaults(),
            now: { clock.date },
            calendar: { calendar }
        )
    }

    private func makeState(
        active: Bool,
        enabled: Bool,
        mode: NightShiftScheduleMode = .off,
        schedule: NightShiftScheduleState = .defaultSchedule
    ) -> NightShiftState {
        NightShiftState(
            active: active,
            enabled: enabled,
            sunSchedulePermitted: true,
            scheduleMode: mode,
            schedule: schedule,
            disableFlags: 0,
            available: true,
            supported: true,
            strength: 0.5,
            correlatedColorTemperature: 4_100
        )
    }
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ date: Date) {
        current = date
    }

    var date: Date {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
}

private final class FakeNightShiftClient: NightShiftClientProtocol, @unchecked Sendable {
    enum Operation: Equatable {
        case setActive(Bool)
        case setEnabled(Bool)
        case setScheduleMode(NightShiftScheduleMode)
        case setSchedule(NightShiftScheduleState)
    }

    var onStatusChange: (@Sendable () -> Void)?
    var state: NightShiftState?
    var operations: [Operation] = []
    var rejectsModeChanges = false
    var rejectsEnabledChanges = false
    var rejectedSchedule: NightShiftScheduleState?
    // With a clock, the fake follows corebrightnessd: a manual change is an override,
    // and changing the mode clears it so the schedule decides again.
    private let clock: TestClock?
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    init(state: NightShiftState?, clock: TestClock? = nil) {
        self.state = state
        self.clock = clock
    }

    func readState() -> NightShiftState? {
        state
    }

    func setActive(_ active: Bool) -> Bool {
        operations.append(.setActive(active))
        state?.active = active
        onStatusChange?()
        return true
    }

    func setEnabled(_ enabled: Bool) -> Bool {
        operations.append(.setEnabled(enabled))
        if rejectsEnabledChanges { return false }
        state?.enabled = enabled
        if clock != nil, let mode = state?.scheduleMode {
            state?.override = mode == .off && !enabled
                ? NightShiftOverride.none
                : (enabled ? .onUntilNextTransition : .offUntilNextTransition)
        }
        onStatusChange?()
        return true
    }

    func setScheduleMode(_ mode: NightShiftScheduleMode) -> Bool {
        operations.append(.setScheduleMode(mode))
        if rejectsModeChanges { return false }
        let changed = state?.scheduleMode != mode
        state?.scheduleMode = mode
        if changed {
            followSchedule()
        }
        onStatusChange?()
        return true
    }

    func setSchedule(_ schedule: NightShiftScheduleState) -> Bool {
        operations.append(.setSchedule(schedule))
        if rejectedSchedule == schedule { return false }
        state?.schedule = schedule
        if state?.override == NightShiftOverride.none {
            followSchedule()
        }
        onStatusChange?()
        return true
    }

    private func followSchedule() {
        guard let clock, let current = state else { return }
        state?.override = NightShiftOverride.none
        state?.enabled = NightShiftSchedulePlanner.scheduledState(
            mode: current.scheduleMode,
            schedule: current.schedule,
            sunTimes: current.sunTimes,
            at: clock.date,
            calendar: calendar
        ) ?? current.enabled
    }
}

extension NightShiftBehaviorTests {
    func testFailedRollbackPersistsRecoveryAndExplicitRetryFinishesItAfterRelaunch() throws {
        let defaults = InMemoryUserDefaults(), clock = TestClock(date(hour: 12))
        let calendar = utcCalendar
        let client = FakeNightShiftClient(state: makeState(active: true, enabled: false, mode: .off), clock: clock)
        let subject = NightShiftSwitch(client: client, defaults: defaults, now: { clock.date }, calendar: { calendar })
        client.rejectsModeChanges = true
        client.rejectedSchedule = .defaultSchedule
        XCTAssertNotNil(subject.applySchedule(.alwaysOn, customSchedule: .defaultSchedule))
        XCTAssertNotNil(defaults.data(forKey: NightShiftPreferenceKey.pendingRecovery))
        XCTAssertNotEqual(client.state?.schedule, .defaultSchedule)
        let restarted = NightShiftSwitch(client: client, defaults: defaults, now: { clock.date }, calendar: { calendar })
        let operations = client.operations
        XCTAssertNotNil(restarted.snapshot().warning)
        XCTAssertEqual(client.operations, operations, "Passive refresh must not touch an unfinished transaction")
        client.rejectsModeChanges = false
        client.rejectedSchedule = nil
        XCTAssertNil(restarted.applySchedule(.off, customSchedule: .defaultSchedule))
        XCTAssertEqual(client.state?.schedule, .defaultSchedule)
        XCTAssertEqual(client.state?.scheduleMode, .off)
        XCTAssertNil(defaults.data(forKey: NightShiftPreferenceKey.pendingRecovery))
    }

    func testFailedSwitchOffUnderAlwaysOnRestoresAlwaysOn() throws {
        let defaults = InMemoryUserDefaults(), clock = TestClock(date(hour: 12))
        let calendar = utcCalendar
        let alwaysOn = NightShiftAlwaysOn.schedule(resumingAt: NightShiftAlwaysOn.defaultResumeTime)
        let client = FakeNightShiftClient(state: makeState(active: true, enabled: true, mode: .custom, schedule: alwaysOn), clock: clock)
        let subject = NightShiftSwitch(client: client, defaults: defaults, now: { clock.date }, calendar: { calendar })
        client.rejectsModeChanges = true
        XCTAssertNotNil(subject.setEnabled(false))
        let state = try XCTUnwrap(client.state)
        XCTAssertTrue(NightShiftAlwaysOn.isActive(state))
        XCTAssertTrue(state.enabled)
        XCTAssertNil(defaults.data(forKey: NightShiftPreferenceKey.pendingRecovery))
    }

    func testAFailedCarryOverKeepsTheOldChoiceForTheNextTry() {
        let defaults = InMemoryUserDefaults()
        defaults.set(true, forKey: NightShiftPreferenceKey.legacyKeepsSwitchState)
        let clock = TestClock(date(hour: 23))
        let calendar = utcCalendar
        let client = FakeNightShiftClient(state: makeState(active: true, enabled: true, mode: .custom), clock: clock)
        let subject = NightShiftSwitch(client: client, defaults: defaults, now: { clock.date }, calendar: { calendar })
        client.rejectsModeChanges = true
        XCTAssertNotNil(subject.setEnabled(false))
        XCTAssertEqual(client.state?.schedule, .defaultSchedule)
        XCTAssertEqual(client.state?.scheduleMode, .custom)
        XCTAssertNil(subject.scheduleBackup)
        XCTAssertTrue(defaults.bool(forKey: NightShiftPreferenceKey.legacyKeepsSwitchState))
    }

    func testFailedScheduleChangeMustRetainScheduleBackupForRetry() throws {
        let clock = TestClock(date(hour: 12))
        let previous = NightShiftScheduleState(start: .init(hour: 21, minute: 0), end: .init(hour: 6, minute: 30))
        let client = FakeNightShiftClient(state: makeState(active: true, enabled: false, mode: .custom, schedule: previous), clock: clock)
        let subject = makeSwitch(client, clock: clock)
        XCTAssertNil(subject.applySchedule(.alwaysOn, customSchedule: previous))
        let saved = try XCTUnwrap(subject.scheduleBackup)
        client.rejectedSchedule = previous
        XCTAssertNotNil(subject.applySchedule(.custom, customSchedule: previous))
        XCTAssertEqual(subject.scheduleBackup, saved, "A failed change erased the only copy of the user's own times")
        XCTAssertTrue(NightShiftAlwaysOn.isActive(try XCTUnwrap(client.state)))
        client.rejectedSchedule = nil
        XCTAssertNil(subject.applySchedule(.custom, customSchedule: previous))
        XCTAssertEqual(client.state?.schedule, previous)
        XCTAssertNil(subject.scheduleBackup)
    }

    func testAFailureAfterTheScheduleIsOffPutsAlwaysOnBack() throws {
        let defaults = InMemoryUserDefaults(), clock = TestClock(date(hour: 12))
        let calendar = utcCalendar
        let alwaysOn = NightShiftAlwaysOn.schedule(resumingAt: NightShiftAlwaysOn.defaultResumeTime)
        // Without a clock the fake leaves Night Shift on after the mode change, as a slow daemon would.
        let client = FakeNightShiftClient(state: makeState(active: true, enabled: true, mode: .custom, schedule: alwaysOn))
        let subject = NightShiftSwitch(client: client, defaults: defaults, now: { clock.date }, calendar: { calendar })
        client.rejectsEnabledChanges = true
        XCTAssertNotNil(subject.setEnabled(false))
        XCTAssertEqual(client.operations, [.setScheduleMode(.off), .setEnabled(false), .setScheduleMode(.custom)])
        let state = try XCTUnwrap(client.state)
        XCTAssertTrue(NightShiftAlwaysOn.isActive(state))
        XCTAssertTrue(state.enabled)
        XCTAssertNil(defaults.data(forKey: NightShiftPreferenceKey.pendingRecovery))
    }

    func testSwitchingOnInsideTheDailyGapKeepsAlwaysOn() {
        let clock = TestClock(date(hour: 4, minute: 59))
        let alwaysOn = NightShiftAlwaysOn.schedule(resumingAt: NightShiftAlwaysOn.defaultResumeTime)
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: false, mode: .custom, schedule: alwaysOn),
            clock: clock
        )
        let nightShift = makeSwitch(client, clock: clock)

        XCTAssertNil(nightShift.setEnabled(true))
        XCTAssertEqual(client.operations, [.setEnabled(true)])
        XCTAssertEqual(client.state?.scheduleMode, .custom)
        XCTAssertEqual(client.state?.enabled, true)
    }

    func testModesHoldAndRestoreAlwaysOnInEitherSwitchState() throws {
        let clock = TestClock(date(hour: 14))
        let alwaysOn = NightShiftAlwaysOn.schedule(resumingAt: NightShiftAlwaysOn.defaultResumeTime)
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: true, mode: .custom, schedule: alwaysOn),
            clock: clock
        )
        client.state?.override = NightShiftOverride.none
        let nightShift = makeSwitch(client, clock: clock)

        let on = try XCTUnwrap(nightShift.captureRestorePoint())
        XCTAssertNil(nightShift.hold(false))
        XCTAssertEqual(client.state?.scheduleMode, .off)
        XCTAssertEqual(client.state?.enabled, false)
        XCTAssertNil(nightShift.restore(on))
        XCTAssertTrue(NightShiftAlwaysOn.isActive(try XCTUnwrap(client.state)))
        XCTAssertEqual(client.state?.enabled, true)

        XCTAssertNil(nightShift.setEnabled(false))
        let off = try XCTUnwrap(nightShift.captureRestorePoint())
        XCTAssertNil(nightShift.hold(true))
        XCTAssertEqual(client.state?.enabled, true)
        XCTAssertNil(nightShift.restore(off))
        let restored = try XCTUnwrap(client.state)
        XCTAssertEqual(restored.scheduleMode, .off)
        XCTAssertEqual(restored.schedule, alwaysOn)
        XCTAssertFalse(restored.enabled, "A Mode must hand back Always On switched off, not on")
    }

    func testChoosingAScheduleAfterSwitchingAlwaysOnOffUsesTheSavedTimes() {
        let clock = TestClock(date(hour: 14))
        let previous = NightShiftScheduleState(start: .init(hour: 21, minute: 0), end: .init(hour: 6, minute: 30))
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: false, mode: .custom, schedule: previous),
            clock: clock
        )
        let nightShift = makeSwitch(client, clock: clock)
        XCTAssertNil(nightShift.applySchedule(.alwaysOn, customSchedule: previous))
        XCTAssertNil(nightShift.setEnabled(false))

        XCTAssertNil(nightShift.applySchedule(.sunsetToSunrise, customSchedule: previous))
        XCTAssertEqual(client.state?.scheduleMode, .sunsetToSunrise)
        XCTAssertEqual(client.state?.schedule, previous)
        XCTAssertNil(nightShift.scheduleBackup)
    }

    func testAlwaysOnRemembersTheNewestCustomTimes() {
        let clock = TestClock(date(hour: 14))
        let first = NightShiftScheduleState(start: .init(hour: 21, minute: 0), end: .init(hour: 6, minute: 30))
        let second = NightShiftScheduleState(start: .init(hour: 20, minute: 0), end: .init(hour: 6, minute: 0))
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: false, mode: .custom, schedule: first),
            clock: clock
        )
        let nightShift = makeSwitch(client, clock: clock)
        XCTAssertNil(nightShift.applySchedule(.alwaysOn, customSchedule: first))
        XCTAssertEqual(nightShift.restoredCustomSchedule, first)

        // Times changed in System Settings, then Always On chosen again.
        client.state?.schedule = second
        XCTAssertNil(nightShift.applySchedule(.alwaysOn, customSchedule: second))
        XCTAssertEqual(nightShift.restoredCustomSchedule, second)
    }

    func testLeavingAlwaysOnReleasesASessionOverrideLeftByAnOlderVersion() {
        let clock = TestClock(date(hour: 23))
        let alwaysOn = NightShiftAlwaysOn.schedule(resumingAt: NightShiftAlwaysOn.defaultResumeTime)
        var state = makeState(active: true, enabled: true, mode: .custom, schedule: alwaysOn)
        state.override = .onForSession
        let client = FakeNightShiftClient(state: state, clock: clock)
        let nightShift = makeSwitch(client, clock: clock)

        // 22:00-07:00 is on at 23:00 as well, so only the override itself has to go.
        XCTAssertNil(nightShift.applySchedule(.custom, customSchedule: .defaultSchedule))
        XCTAssertEqual(client.operations, [.setSchedule(.defaultSchedule), .setEnabled(true)])
        XCTAssertEqual(client.state?.override, .onUntilNextTransition)
    }

    func testAnExplicitScheduleChoiceEndsTheCarryOver() {
        let defaults = InMemoryUserDefaults()
        defaults.set(true, forKey: NightShiftPreferenceKey.legacyKeepsSwitchState)
        let clock = TestClock(date(hour: 23))
        let calendar = utcCalendar
        let client = FakeNightShiftClient(
            state: makeState(active: true, enabled: true, mode: .custom, schedule: .defaultSchedule),
            clock: clock
        )
        let nightShift = NightShiftSwitch(client: client, defaults: defaults, now: { clock.date }, calendar: { calendar })

        XCTAssertNil(nightShift.applySchedule(.sunsetToSunrise, customSchedule: .defaultSchedule))
        XCTAssertNil(defaults.object(forKey: NightShiftPreferenceKey.legacyKeepsSwitchState))
        client.state?.enabled = true
        client.operations.removeAll()
        XCTAssertNil(nightShift.setEnabled(false))
        XCTAssertEqual(client.operations, [.setEnabled(false)])
        XCTAssertEqual(client.state?.scheduleMode, .sunsetToSunrise, "The schedule just chosen must survive the switch")
    }

    func testTheCarryOverAlsoWorksWhenSwitchingOn() throws {
        let defaults = InMemoryUserDefaults()
        defaults.set(true, forKey: NightShiftPreferenceKey.legacyKeepsSwitchState)
        let clock = TestClock(date(hour: 12))
        let calendar = utcCalendar
        // The removed option held Night Shift off by turning the schedule off, with ordinary times stored.
        let client = FakeNightShiftClient(state: makeState(active: true, enabled: false, mode: .off), clock: clock)
        let nightShift = NightShiftSwitch(client: client, defaults: defaults, now: { clock.date }, calendar: { calendar })

        XCTAssertNil(nightShift.setEnabled(true))
        let on = try XCTUnwrap(client.state)
        XCTAssertTrue(NightShiftAlwaysOn.isActive(on))
        XCTAssertTrue(on.enabled)
        XCTAssertEqual(nightShift.restoredCustomSchedule, .defaultSchedule)
        XCTAssertNil(defaults.object(forKey: NightShiftPreferenceKey.legacyKeepsSwitchState))
    }

    func testRecoveryRecordsSavedByOlderVersionsStillDecode() throws {
        let point = NightShiftRestorePoint(enabled: true, mode: .custom, schedule: .defaultSchedule, followsSchedule: true, overrideExpiry: nil)
        let current = try JSONEncoder().encode(NightShiftTransactionRecovery(point: point, active: true, backup: nil))
        var record = try XCTUnwrap(JSONSerialization.jsonObject(with: current) as? [String: Any])
        record["override"] = 2
        record["keepsSwitchState"] = true
        let older = try JSONSerialization.data(withJSONObject: record)
        let decoded = try JSONDecoder().decode(NightShiftTransactionRecovery.self, from: older)
        XCTAssertEqual(decoded.point, point)
        XCTAssertTrue(decoded.active)
    }

    func testFailedScheduleChangeMustUndoItsEarlierTimeWrite() {
        let client = FakeNightShiftClient(state: makeState(active: true, enabled: false, mode: .off))
        let subject = makeSwitch(client)
        let old = client.state?.schedule
        client.rejectsModeChanges = true
        XCTAssertNotNil(subject.applySchedule(.alwaysOn, customSchedule: .defaultSchedule))
        XCTAssertEqual(client.state?.schedule, old, "Failed transaction left full-day times installed despite reporting failure")
    }
}
