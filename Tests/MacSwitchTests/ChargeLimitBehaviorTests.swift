import Foundation
import Security
import ServiceManagement
import XCTest
@testable import SleepHelperCore
@testable import MacSwitch

final class ChargeLimitBehaviorTests: XCTestCase, @unchecked Sendable {
    // MARK: Policy

    func testOnlyFiftyThroughNinetyNineAndReleaseAreAccepted() {
        for percent in [50, 51, 73, 80, 99, 100] { XCTAssertTrue(ChargeLimitPolicy.isValid(percent), "\(percent)") }
        for percent in [-1, 0, 1, 30, 49, 101, 255, Int.max, Int.min] { XCTAssertFalse(ChargeLimitPolicy.isValid(percent), "\(percent)") }
        XCTAssertEqual(ChargeLimitPolicy.clamped(12), 50)
        XCTAssertEqual(ChargeLimitPolicy.clamped(100), 99)
        XCTAssertEqual(ChargeLimitPolicy.clamped(67), 67)
    }

    func testSwitchIsOfferedOnlyOnAppleSiliconNotebooksRunningTheCheckedSystem() {
        XCTAssertTrue(ChargeLimitPolicy.isSupportedSystem(majorVersion: 27, isAppleSilicon: true, hasInternalBattery: true))
        XCTAssertFalse(ChargeLimitPolicy.isSupportedSystem(majorVersion: 26, isAppleSilicon: true, hasInternalBattery: true))
        XCTAssertFalse(ChargeLimitPolicy.isSupportedSystem(majorVersion: 28, isAppleSilicon: true, hasInternalBattery: true))
        XCTAssertFalse(ChargeLimitPolicy.isSupportedSystem(majorVersion: 27, isAppleSilicon: false, hasInternalBattery: true))
        XCTAssertFalse(ChargeLimitPolicy.isSupportedSystem(majorVersion: 27, isAppleSilicon: true, hasInternalBattery: false))
    }

    // MARK: Registration

    func testParsesTheLimitsPowerdReports() throws {
        // Captured from `pmset -g battlimit` on macOS 27.2.1.
        let output = """
        Battery level limits:
        (
                {
                Terminated = 0;
                chargeSocLimitDrain = 1;
                chargeSocLimitIsEOC = 1;
                chargeSocLimitNoChargeToFull = 0;
                chargeSocLimitOwner = 468;
                chargeSocLimitReason = manualChargeLimit;
                chargeSocLimitSoc = 80;
            },
                {
                Terminated = 0;
                chargeSocLimitDrain = 1;
                chargeSocLimitIsEOC = 1;
                chargeSocLimitNoChargeToFull = 0;
                chargeSocLimitOwner = 0;
                chargeSocLimitReason = manualChargeLimit;
                chargeSocLimitSoc = 80;
            }
        )
        """
        let registration = try XCTUnwrap(ChargeLimitRegistration.parse(output))
        XCTAssertEqual(registration.manualLimits, [80, 80])
        XCTAssertEqual(registration.confirmedManualLimit, 80)
        XCTAssertNil(registration.optimizedChargingLimit)
    }

    func testNoLimitsAndAnEmptyListMeanNoRegistration() {
        XCTAssertEqual(ChargeLimitRegistration.parse("No battery level limits set\n"), ChargeLimitRegistration.none)
        XCTAssertEqual(ChargeLimitRegistration.parse("Battery level limits:\n(\n)\n"), ChargeLimitRegistration.none)
        XCTAssertNil(ChargeLimitRegistration.none.confirmedManualLimit)
        XCTAssertFalse(ChargeLimitRegistration.none.hasManualEntry)
    }

    func testOptimizedChargingAndTerminatedEntriesAreNotTheUsersLimit() throws {
        let output = """
        Battery level limits:
        (
            { Terminated = 0; chargeSocLimitReason = optimizedBatteryCharging; chargeSocLimitSoc = 80; },
            { Terminated = 0; chargeSocLimitReason = "manualChargeLimit"; chargeSocLimitSoc = 40; },
            { Terminated = 1; chargeSocLimitReason = manualChargeLimit; chargeSocLimitSoc = 65; }
        )
        """
        let registration = try XCTUnwrap(ChargeLimitRegistration.parse(output))
        XCTAssertEqual(registration.manualLimits, [40])
        XCTAssertEqual(registration.confirmedManualLimit, 40)
        XCTAssertEqual(registration.optimizedChargingLimit, 80)
        XCTAssertTrue(registration.hasManualEntry)
    }

    func testDisagreeingEntriesConfirmNothing() throws {
        let output = "Battery level limits:\n({ Terminated = 0; chargeSocLimitReason = manualChargeLimit; chargeSocLimitSoc = 60; },{ Terminated = 0; chargeSocLimitReason = manualChargeLimit; chargeSocLimitSoc = 80; })"
        XCTAssertNil(try XCTUnwrap(ChargeLimitRegistration.parse(output)).confirmedManualLimit)
    }

    func testUnfamiliarOutputIsUnknownRatherThanNoLimit() {
        for output in [
            "",
            "pmset: unknown option",
            "Battery level limits:",
            "Battery level limits:\n(\n  garbage\n)",
            "Battery level limits:\n({ chargeSocLimitReason = manualChargeLimit; })",
            "Battery level limits:\n({ chargeSocLimitSoc = 80; })",
            "Battery level limits:\n({ Terminated = 2; chargeSocLimitReason = manualChargeLimit; chargeSocLimitSoc = 80; })",
            "Battery level limits:\n({ chargeSocLimitReason = manualChargeLimit; chargeSocLimitSoc = 0; })",
            "Battery level limits:\n({ chargeSocLimitReason = manualChargeLimit; chargeSocLimitSoc = 180; })",
            "Battery level limits:\n({ chargeSocLimitReason = manualChargeLimit; chargeSocLimitSoc = 80; } trailing)",
            "Battery level limits:\n({ chargeSocLimitReason = manualChargeLimit; chargeSocLimitSoc = 80; },)",
            String(repeating: "x", count: 70_000)
        ] {
            XCTAssertNil(ChargeLimitRegistration.parse(output), output.prefix(60).description)
        }
    }

    // MARK: Helper controller

    func testSettingALimitWritesTheTargetOnceAndConfirmsItAgainstPowerd() throws {
        let system = FakeChargeSystem(enabled: true, limit: 80)
        XCTAssertEqual(try system.controller().setLimit(52), .applied)
        XCTAssertEqual(system.events, ["write 52"])
        XCTAssertEqual(system.registered, [52])
    }

    func testEnablingWritesTheTargetBeforeAndAfterSoTheDefaultNeverTakesHold() throws {
        let system = FakeChargeSystem(enabled: false, limit: 80)
        XCTAssertEqual(try system.controller().setLimit(60), .applied)
        XCTAssertEqual(system.events, ["write 60", "enable", "write 60"])
    }

    func testATargetMacOSHasNotRegisteredYetIsPendingAndIsNotWrittenAgain() throws {
        let system = FakeChargeSystem(enabled: true, limit: 80)
        system.registersWrites = false
        XCTAssertEqual(try system.controller().setLimit(55), .pending)
        XCTAssertEqual(system.events, ["write 55"], "A slow adoption must not start a write loop")
    }

    func testOutOfRangeRequestsNeverReachTheSystem() {
        let system = FakeChargeSystem(enabled: true, limit: 80)
        for percent in [0, 1, 49, 101, -20, 1000] {
            XCTAssertThrowsError(try system.controller().setLimit(percent)) {
                XCTAssertEqual($0 as? ChargeLimitFailure, .invalidLimit)
            }
        }
        XCTAssertTrue(system.events.isEmpty)
    }

    func testUnsupportedSystemsAreRefusedBeforeAnyWrite() {
        let unsupportedSystem = FakeChargeSystem(enabled: true, limit: 80)
        XCTAssertThrowsError(try unsupportedSystem.controller(supported: false).setLimit(60)) {
            XCTAssertEqual($0 as? ChargeLimitFailure, .unsupported)
        }
        let unsupportedAgent = FakeChargeSystem(enabled: true, limit: 80)
        unsupportedAgent.agentSupported = false
        XCTAssertThrowsError(try unsupportedAgent.controller().setLimit(60)) {
            XCTAssertEqual($0 as? ChargeLimitFailure, .unsupported)
        }
        XCTAssertTrue(unsupportedSystem.events.isEmpty)
        XCTAssertTrue(unsupportedAgent.events.isEmpty)
    }

    func testATargetMacOSDoesNotTakeIsAFailureAndTheEarlierLimitIsPutBack() {
        // A macOS that stopped reading the preference: the number is saved, the agent keeps its own.
        let system = FakeChargeSystem(enabled: true, limit: 80)
        system.ignoresTargetWrites = true
        XCTAssertThrowsError(try system.controller().setLimit(60)) {
            XCTAssertEqual($0 as? ChargeLimitFailure, .notAdopted)
        }
        XCTAssertEqual(system.events, ["write 60", "write 80"])
        XCTAssertEqual(system.storedLimit, 80, "The saved number and the agent agree again")
        XCTAssertTrue(system.enabled, "A limit the user already had is left on")
    }

    func testALimitThatWasOffIsNotLeftOnAtADefaultNobodyChose() {
        let system = FakeChargeSystem(enabled: false, limit: 80)
        system.ignoresTargetWrites = true
        XCTAssertThrowsError(try system.controller().setLimit(60)) {
            XCTAssertEqual($0 as? ChargeLimitFailure, .notAdopted)
        }
        XCTAssertEqual(system.events, ["write 60", "enable", "write 60", "disable", "store 80"])
        XCTAssertFalse(system.enabled)
        XCTAssertTrue(system.registered.isEmpty)
    }

    func testAFailedEnableDoesNotLeaveATargetSystemSettingsCannotShow() {
        let system = FakeChargeSystem(enabled: false, limit: 80)
        system.failsEnable = true
        XCTAssertThrowsError(try system.controller().setLimit(60)) {
            XCTAssertEqual($0 as? ChargeLimitFailure, .notEnabled)
        }
        XCTAssertEqual(system.events, ["write 60", "enable", "store 80"])
        XCTAssertEqual(system.storedLimit, 80, "If the limit comes on later, it is not at a level nobody confirmed")
    }

    func testOnBatteryTheTargetIsNotJudgedBecauseItHasOnlyBeenObservedOnWallPower() throws {
        let system = FakeChargeSystem(enabled: true, limit: 80)
        system.ignoresTargetWrites = true
        XCTAssertEqual(try system.controller(onExternalPower: false).setLimit(60), .pending)
        XCTAssertEqual(system.events, ["write 60"])
    }

    func testAnAgentThatStopsAnsweringIsNotTakenAsARefusal() throws {
        let system = FakeChargeSystem(enabled: true, limit: 80)
        system.ignoresTargetWrites = true
        system.readsBeforeGoingSilent = 1
        XCTAssertEqual(try system.controller().setLimit(60), .pending)
        XCTAssertEqual(system.events, ["write 60"], "No evidence either way, so nothing is undone")
    }

    func testAnAgentThatDoesNotAnswerIsNotReportedAsUnsupported() {
        let system = FakeChargeSystem(enabled: true, limit: 80)
        system.supportAnswer = .some(nil)
        XCTAssertThrowsError(try system.controller().setLimit(60)) {
            XCTAssertEqual($0 as? ChargeLimitFailure, .unreadable)
        }
        XCTAssertTrue(system.events.isEmpty)
    }

    func testALimitSetBeforeAMacOSUpgradeCanStillBeTurnedOff() throws {
        XCTAssertTrue(ChargeLimitPolicy.canRelease(majorVersion: 27, isAppleSilicon: true, hasInternalBattery: true))
        XCTAssertTrue(ChargeLimitPolicy.canRelease(majorVersion: 28, isAppleSilicon: true, hasInternalBattery: true))
        XCTAssertFalse(ChargeLimitPolicy.canRelease(majorVersion: 26, isAppleSilicon: true, hasInternalBattery: true))
        XCTAssertFalse(ChargeLimitPolicy.canRelease(majorVersion: 28, isAppleSilicon: false, hasInternalBattery: true))
        XCTAssertFalse(ChargeLimitPolicy.canRelease(majorVersion: 28, isAppleSilicon: true, hasInternalBattery: false))
        XCTAssertFalse(ChargeLimitPolicy.isSupportedSystem(majorVersion: 28, isAppleSilicon: true, hasInternalBattery: true))

        let system = FakeChargeSystem(enabled: true, limit: 60)
        system.registered = [60]
        let later = system.controller(supported: false, canRelease: true)
        XCTAssertThrowsError(try later.setLimit(70)) { XCTAssertEqual($0 as? ChargeLimitFailure, .unsupported) }
        XCTAssertTrue(system.events.isEmpty, "Nothing is set on a macOS that has not been checked")
        XCTAssertEqual(try later.setLimit(100), .applied)
        XCTAssertEqual(system.events, ["disable", "store 80"])
        XCTAssertFalse(system.enabled)

        let elsewhere = FakeChargeSystem(enabled: true, limit: 60)
        XCTAssertThrowsError(try elsewhere.controller(supported: false, canRelease: false).setLimit(100)) {
            XCTAssertEqual($0 as? ChargeLimitFailure, .unsupported)
        }
        XCTAssertTrue(elsewhere.events.isEmpty)
    }

    func testATargetThatDidNotPersistIsReportedAsAFailure() {
        let system = FakeChargeSystem(enabled: true, limit: 80)
        system.dropsWrites = true
        XCTAssertThrowsError(try system.controller().setLimit(60)) {
            XCTAssertEqual($0 as? ChargeLimitFailure, .notSaved)
        }
    }

    func testReleasingDisablesThroughTheAgentAndRestoresADisplayableStoredTarget() throws {
        let system = FakeChargeSystem(enabled: true, limit: 52)
        system.registered = [52]
        XCTAssertEqual(try system.controller().setLimit(100), .applied)
        XCTAssertEqual(system.events, ["disable", "store 80"])
        XCTAssertFalse(system.enabled)
        XCTAssertTrue(system.registered.isEmpty)
    }

    func testReleasingKeepsAStoredTargetSystemSettingsCanShow() throws {
        let system = FakeChargeSystem(enabled: true, limit: 85)
        system.registered = [85]
        XCTAssertEqual(try system.controller().setLimit(100), .applied)
        XCTAssertEqual(system.events, ["disable"])
    }

    func testAnAgentThatIsOffIsEnabledFirstSoItWithdrawsALeftoverRegistration() throws {
        let system = FakeChargeSystem(enabled: false, limit: 80)
        system.registered = [80]
        XCTAssertEqual(try system.controller().setLimit(100), .applied)
        XCTAssertEqual(system.events, ["enable", "disable"])
    }

    func testReleasingWhenNothingIsSetTouchesNothing() throws {
        let system = FakeChargeSystem(enabled: false, limit: 80)
        system.featureStored = false
        XCTAssertEqual(try system.controller().setLimit(100), .applied)
        XCTAssertTrue(system.events.isEmpty)
    }

    func testALimitMacOSKeepsEnforcingIsReportedRatherThanAssumedReleased() {
        let system = FakeChargeSystem(enabled: true, limit: 60)
        system.ignoresDisable = true
        XCTAssertThrowsError(try system.controller().setLimit(100)) {
            XCTAssertEqual($0 as? ChargeLimitFailure, .notReleased)
        }
    }

    // MARK: Status

    func testStatusDescribesWhatMacOSIsDoing() {
        func subtitle(percent: Int, charging: Bool, external: Bool = true, registered: [Int]? = [60], toFull: Bool = false) -> String? {
            let registration = registered.map { limits in
                ChargeLimitRegistration(entries: limits.map { .init(limit: $0, reason: ChargeLimitRegistration.manualReason, terminated: false) })
            }
            return ChargeLimitStatus.snapshot(for: ChargeLimitReading(
                isSupported: true,
                agent: ChargeAgentState(limit: 60, enabled: true),
                battery: BatteryPowerSource(percent: percent, isCharging: charging, isOnExternalPower: external),
                registration: registration,
                isChargingToFull: toFull
            )).subtitle
        }
        XCTAssertEqual(subtitle(percent: 40, charging: true), "Charging to 60%")
        XCTAssertEqual(subtitle(percent: 78, charging: false), "Draining to 60%")
        XCTAssertEqual(subtitle(percent: 60, charging: false), "Holding at 60%")
        XCTAssertEqual(subtitle(percent: 57, charging: false), "Holding at 60%")
        XCTAssertEqual(subtitle(percent: 30, charging: false), "Limited to 60%")
        XCTAssertEqual(subtitle(percent: 70, charging: false, registered: []), "Waiting for macOS to apply 60%")
        XCTAssertEqual(subtitle(percent: 70, charging: false, registered: [80]), "Waiting for macOS to apply 60%")
        XCTAssertEqual(subtitle(percent: 70, charging: false, registered: nil), "Limited to 60%")
        XCTAssertEqual(subtitle(percent: 70, charging: false, external: false, registered: []), "Limited to 60%")
        XCTAssertEqual(subtitle(percent: 70, charging: true, toFull: true), ChargeLimitStatus.chargingToFull)
        XCTAssertEqual(subtitle(percent: 75, charging: true), ChargeLimitStatus.chargingToFull)
        // Charging past a limit powerd does not enforce is not calibration: the limit was just
        // lowered and not taken yet, or it is not in force at all.
        XCTAssertEqual(subtitle(percent: 85, charging: true, registered: [90]), "Waiting for macOS to apply 60%")
        XCTAssertEqual(subtitle(percent: 85, charging: true, registered: []), "Waiting for macOS to apply 60%")
        XCTAssertEqual(subtitle(percent: 85, charging: true, registered: nil), "Limited to 60%", "Unknown is not described as calibration")
    }

    func testALimitMacOSNeverAppliesBecomesAWarningInsteadOfWaitingForever() {
        func reading(limit: Int = 60, registered: [Int]? = [], external: Bool = true, enabled: Bool = true, toFull: Bool = false) -> ChargeLimitReading {
            ChargeLimitReading(
                isSupported: true,
                agent: ChargeAgentState(limit: limit, enabled: enabled),
                battery: BatteryPowerSource(percent: 85, isCharging: true, isOnExternalPower: external),
                registration: registered.map { limits in
                    ChargeLimitRegistration(entries: limits.map { .init(limit: $0, reason: ChargeLimitRegistration.manualReason, terminated: false) })
                },
                isChargingToFull: toFull
            )
        }
        XCTAssertEqual(ChargeLimitStatus.confirmation(of: reading()), .waiting(limit: 60))
        XCTAssertEqual(ChargeLimitStatus.confirmation(of: reading(registered: [60])), .settled)
        XCTAssertEqual(ChargeLimitStatus.confirmation(of: reading(external: false)), .settled, "Nothing is enforced on battery")
        XCTAssertEqual(ChargeLimitStatus.confirmation(of: reading(enabled: false)), .settled)
        XCTAssertEqual(ChargeLimitStatus.confirmation(of: reading(toFull: true)), .settled, "Calibration is macOS's own override")
        XCTAssertEqual(ChargeLimitStatus.confirmation(of: reading(registered: nil)), .unknown)
        var unreadable = reading(external: false)
        unreadable.agent = nil
        XCTAssertEqual(ChargeLimitStatus.confirmation(of: unreadable), .settled, "On battery is settled even when the agent did not answer")
        unreadable.battery = nil
        XCTAssertEqual(ChargeLimitStatus.confirmation(of: unreadable), .unknown, "No battery reading says nothing either way")

        let source = MutableReader(reading())
        let clock = TestClock()
        let limiter = ChargeLimitSwitch(reader: source, requester: RecordingRequester(), mode: .full, now: { clock.now })

        XCTAssertEqual(limiter.snapshot().subtitle, "Waiting for macOS to apply 60%")
        XCTAssertNil(limiter.snapshot().warning, "Seconds to a couple of minutes is normal")
        clock.advance(ChargeLimitStatus.notAppliedDelay - 1)
        XCTAssertNil(limiter.snapshot().warning)
        clock.advance(2)
        XCTAssertEqual(limiter.snapshot().warning, ChargeLimitStatus.notAppliedWarning)

        // One unreadable moment neither shows the warning nor restarts the clock.
        source.set(reading(registered: nil))
        XCTAssertNil(limiter.snapshot().warning)
        source.set(reading())
        XCTAssertEqual(limiter.snapshot().warning, ChargeLimitStatus.notAppliedWarning)

        // Once macOS enforces it the warning goes, and a later lapse starts counting afresh.
        source.set(reading(registered: [60]))
        XCTAssertNil(limiter.snapshot().warning)
        source.set(reading())
        XCTAssertNil(limiter.snapshot().warning)

        // A different level, or time on battery, also starts over.
        clock.advance(ChargeLimitStatus.notAppliedDelay + 1)
        XCTAssertEqual(limiter.snapshot().warning, ChargeLimitStatus.notAppliedWarning)
        source.set(reading(limit: 70))
        XCTAssertNil(limiter.snapshot().warning)
        clock.advance(ChargeLimitStatus.notAppliedDelay + 1)
        XCTAssertEqual(limiter.snapshot().warning, ChargeLimitStatus.notAppliedWarning)
        source.set(reading(limit: 70, external: false))
        XCTAssertNil(limiter.snapshot().warning)
        source.set(reading(limit: 70))
        XCTAssertNil(limiter.snapshot().warning)

        // Power connected or removed without a snapshot in between (the unplug read failed):
        // the wait is counted from the change, so plugging in again does not warn at once.
        clock.advance(ChargeLimitStatus.notAppliedDelay + 1)
        XCTAssertEqual(limiter.snapshot().warning, ChargeLimitStatus.notAppliedWarning)
        limiter.powerSourceChanged()
        XCTAssertNil(limiter.snapshot().warning)

        // Calibration starting in the middle of a wait is macOS's own override, not a failure.
        clock.advance(ChargeLimitStatus.notAppliedDelay + 1)
        source.set(reading(limit: 70, toFull: true))
        let calibrating = limiter.snapshot()
        XCTAssertNil(calibrating.warning)
        XCTAssertEqual(calibrating.subtitle, ChargeLimitStatus.chargingToFull)
    }

    func testEnforcementIsNotJudgedOnAMacOSThatHasNotBeenChecked() {
        let waiting = ChargeLimitReading(
            isSupported: true,
            agent: ChargeAgentState(limit: 60, enabled: true),
            battery: BatteryPowerSource(percent: 85, isCharging: true, isOnExternalPower: true),
            registration: ChargeLimitRegistration.none
        )
        let clock = TestClock()
        let limiter = ChargeLimitSwitch(reader: StubReader(reading: waiting), requester: RecordingRequester(), mode: .releaseOnly, now: { clock.now })
        _ = limiter.snapshot()
        clock.advance(ChargeLimitStatus.notAppliedDelay * 10)
        XCTAssertEqual(limiter.snapshot().warning, ChargeLimitStatus.uncheckedSystemWarning,
                       "powerd's output may mean something else there, so no claim is made about it")
    }

    func testAFailedCallToTheMacOSAgentOpensAFreshConnectionNextTime() throws {
        let script = AgentClientScript()
        let agent = PowerUIChargeAgent(timeout: 2) { script.makeClient() }
        XCTAssertEqual(try agent.limitState(), ChargeAgentState(limit: 70, enabled: true))
        XCTAssertEqual(try agent.limitState().limit, 70)
        XCTAssertEqual(script.clientsMade, 1, "A working client is kept")

        script.failsReads = true
        XCTAssertThrowsError(try agent.limitState())
        script.failsReads = false
        XCTAssertEqual(try agent.limitState().limit, 70)
        XCTAssertEqual(script.clientsMade, 2, "After a failed call the next one starts from a fresh client")

        script.failsEnable = true
        XCTAssertThrowsError(try agent.enable())
        script.failsEnable = false
        XCTAssertNoThrow(try agent.enable())
        XCTAssertEqual(script.clientsMade, 3)

        script.failsDisable = true
        XCTAssertThrowsError(try agent.disable())
        script.failsDisable = false
        XCTAssertNoThrow(try agent.disable())
        XCTAssertEqual(script.clientsMade, 4)

        // "Not supported" cannot be told from a dead connection, so it is asked afresh each time
        // and a restarted agent's "yes" gets through.
        script.supported = false
        XCTAssertEqual(agent.supportState(), false)
        script.supported = true
        XCTAssertEqual(agent.supportState(), true)
        XCTAssertEqual(agent.supportState(), true)
        XCTAssertEqual(script.clientsMade, 5)

        // The private class missing altogether is "unsupported", and is looked for again later.
        script.failsReads = true
        XCTAssertThrowsError(try agent.limitState())
        script.failsReads = false
        script.clientAvailable = false
        XCTAssertEqual(agent.supportState(), false)
        XCTAssertThrowsError(try agent.limitState())
        script.clientAvailable = true
        XCTAssertEqual(try agent.limitState().limit, 70)
    }

    func testUndoingAFailedEnableTalksToMacOSThroughAFreshConnection() {
        let script = AgentClientScript()
        script.enabled = false
        script.failsEnable = true
        let system = FakeChargeSystem(enabled: false, limit: 80)
        let controller = ChargeLimitController(
            agent: PowerUIChargeAgent(timeout: 2) { script.makeClient() },
            preferences: system, registration: system,
            isSupportedSystem: { true }, isOnExternalPower: { true }, sleep: { _ in }
        )
        XCTAssertThrowsError(try controller.setLimit(60)) {
            XCTAssertEqual($0 as? ChargeLimitFailure, .notEnabled)
        }
        XCTAssertEqual(script.clientsMade, 2, "The read that decides the undo does not reuse the client whose call failed")
        XCTAssertEqual(system.events, ["write 60", "store 80"])
    }

    func testACallWhoseCallerGaveUpIsNotRunLate() throws {
        let script = AgentClientScript()
        let stall = DispatchSemaphore(value: 0)
        script.stallReads = stall
        let agent = PowerUIChargeAgent(timeout: 0.2) { script.makeClient() }
        XCTAssertThrowsError(try agent.limitState()) // Stalls inside macOS and times out.
        XCTAssertThrowsError(try agent.enable())     // Still queued behind it when its caller gives up.
        stall.signal()
        let deadline = Date().addingTimeInterval(3)
        while agent.isBusy, Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
        XCTAssertFalse(agent.isBusy)
        XCTAssertEqual(script.enableCalls, 0, "The limit must not come on after the request was reported failed")
    }

    func testStatusCarriesTheSystemLimitAndReportsOffUnknownAndUnsupported() {
        let on = ChargeLimitStatus.snapshot(for: ChargeLimitReading(isSupported: true, agent: ChargeAgentState(limit: 73, enabled: true)))
        XCTAssertTrue(on.isOn)
        XCTAssertEqual(on.level, 73)
        XCTAssertEqual(on.subtitle, "Limited to 73%")

        let off = ChargeLimitStatus.snapshot(for: ChargeLimitReading(isSupported: true, agent: ChargeAgentState(limit: 80, enabled: false)))
        XCTAssertEqual(off, SwitchSnapshot.off)

        let unknown = ChargeLimitStatus.snapshot(for: ChargeLimitReading(isSupported: nil))
        XCTAssertFalse(unknown.isOn)
        XCTAssertTrue(unknown.isAvailable, "A slow answer from macOS is not the same as no support")
        XCTAssertEqual(unknown.warning, ChargeLimitStatus.unavailableMessage)

        let unsupported = ChargeLimitStatus.snapshot(for: ChargeLimitReading(isSupported: false))
        XCTAssertFalse(unsupported.isAvailable)
        XCTAssertEqual(unsupported.warning, ChargeLimitStatus.unsupportedMessage)
    }

    func testOptimizedChargingPauseIsNamedWhenItHoldsBelowTheLimit() {
        let reading = ChargeLimitReading(
            isSupported: true,
            agent: ChargeAgentState(limit: 90, enabled: true),
            battery: BatteryPowerSource(percent: 80, isCharging: false, isOnExternalPower: true),
            registration: ChargeLimitRegistration(entries: [
                .init(limit: 90, reason: ChargeLimitRegistration.manualReason, terminated: false),
                .init(limit: 80, reason: ChargeLimitRegistration.optimizedChargingReason, terminated: false)
            ])
        )
        XCTAssertEqual(ChargeLimitStatus.snapshot(for: reading).subtitle, ChargeLimitStatus.optimizedChargingPause)
    }

    func testALimitMacOSStillEnforcesAfterItWasTurnedOffIsShownAsOn() {
        let held = ChargeLimitRegistration(entries: [.init(limit: 70, reason: ChargeLimitRegistration.manualReason, terminated: false)])
        var reading = ChargeLimitReading(
            isSupported: true,
            agent: ChargeAgentState(limit: 80, enabled: false),
            battery: BatteryPowerSource(percent: 70, isCharging: false, isOnExternalPower: true),
            registration: held
        )
        let snapshot = ChargeLimitStatus.snapshot(for: reading)
        XCTAssertTrue(snapshot.isOn, "Shown as on, so turning it off sends the release that withdraws it")
        XCTAssertEqual(snapshot.level, 70)
        XCTAssertEqual(snapshot.warning, ChargeLimitStatus.leftoverWarning)

        // A withdrawn entry, another feature's entry, or battery power is not a leftover limit.
        reading.registration = ChargeLimitRegistration(entries: [
            .init(limit: 70, reason: ChargeLimitRegistration.manualReason, terminated: true),
            .init(limit: 80, reason: ChargeLimitRegistration.optimizedChargingReason, terminated: false)
        ])
        XCTAssertEqual(ChargeLimitStatus.snapshot(for: reading), .off)
        reading.registration = held
        reading.battery = BatteryPowerSource(percent: 70, isCharging: false, isOnExternalPower: false)
        XCTAssertEqual(ChargeLimitStatus.snapshot(for: reading), .off)
    }

    func testOnALaterMacOSTheRowStaysOnlyForSomeoneWhoUsedItAndOnlyTurnsOff() {
        typealias Support = ChargeLimitSupport
        XCTAssertEqual(Support.mode(majorVersion: 27, isAppleSilicon: true, hasInternalBattery: true, hasBeenUsed: false), .full)
        XCTAssertEqual(Support.mode(majorVersion: 28, isAppleSilicon: true, hasInternalBattery: true, hasBeenUsed: true), .releaseOnly)
        XCTAssertEqual(Support.mode(majorVersion: 28, isAppleSilicon: true, hasInternalBattery: true, hasBeenUsed: false), .unavailable)
        XCTAssertEqual(Support.mode(majorVersion: 26, isAppleSilicon: true, hasInternalBattery: true, hasBeenUsed: true), .unavailable)
        XCTAssertEqual(Support.mode(majorVersion: 28, isAppleSilicon: true, hasInternalBattery: false, hasBeenUsed: true), .unavailable)

        let requester = RecordingRequester()
        let on = ChargeLimitReading(isSupported: true, agent: ChargeAgentState(limit: 60, enabled: true))
        let limiter = ChargeLimitSwitch(reader: StubReader(reading: on), requester: requester, mode: .releaseOnly)
        XCTAssertFalse(limiter.acceptsLevels)
        let snapshot = limiter.snapshot()
        XCTAssertTrue(snapshot.isOn)
        XCTAssertTrue(snapshot.isAvailable, "The limit set before the upgrade can be turned off")
        XCTAssertEqual(snapshot.level, 60)
        XCTAssertEqual(snapshot.warning, ChargeLimitStatus.uncheckedSystemWarning)
        XCTAssertEqual(limiter.setLimit(70), ChargeLimitStatus.releaseOnlyExplanation)
        XCTAssertTrue(requester.requests.isEmpty, "No level is sent on a macOS that has not been checked")
        XCTAssertNil(limiter.setLimit(nil))
        XCTAssertEqual(requester.requests, [100])

        let off = ChargeLimitReading(isSupported: true, agent: ChargeAgentState(limit: 80, enabled: false))
        let idle = ChargeLimitSwitch(reader: StubReader(reading: off), requester: requester, mode: .releaseOnly)
        XCTAssertFalse(idle.snapshot().isAvailable, "With no limit on there is nothing to offer")
        XCTAssertFalse(idle.snapshot().isOn)
    }

    func testAFailedHelperUpdateIsReportedAndAnOlderAppIsNot() {
        typealias Client = SleepHelperClient
        XCTAssertEqual(Client.updateOutcome(transportError: nil, helperError: nil, replaced: true, installedMatchesBundled: true), .updated)
        XCTAssertEqual(Client.updateOutcome(transportError: nil, helperError: nil, replaced: false, installedMatchesBundled: false), .notNeeded)
        XCTAssertEqual(Client.updateOutcome(transportError: "no answer", helperError: nil, replaced: false, installedMatchesBundled: false), .failed("no answer"))
        XCTAssertEqual(
            Client.updateOutcome(transportError: "no answer", helperError: nil, replaced: false, installedMatchesBundled: true), .updated,
            "The helper restarts right after replying; the installed file is the evidence"
        )
        XCTAssertEqual(
            Client.updateOutcome(transportError: nil, helperError: HelperMaintenanceFailure.notOurs.message, replaced: false, installedMatchesBundled: false),
            .failed(HelperMaintenanceFailure.notOurs.message)
        )
        XCTAssertEqual(
            Client.updateOutcome(transportError: nil, helperError: HelperMaintenanceFailure.older.message, replaced: false, installedMatchesBundled: false),
            .notNeeded, "A newer helper than this app is kept, not treated as a fault"
        )
        if case .failed = Client.updateOutcome(transportError: nil, helperError: nil, replaced: true, installedMatchesBundled: false) {} else {
            XCTFail("A reply of success is checked against the file that is actually installed")
        }
    }

    // MARK: Switch and preferences

    func testSwitchClampsTheLevelAndReleasesWithOneHundred() {
        let requester = RecordingRequester()
        let limiter = ChargeLimitSwitch(reader: FixedReader(), requester: requester, mode: .full)
        XCTAssertNil(limiter.setLimit(63))
        XCTAssertNil(limiter.setLimit(12))
        XCTAssertNil(limiter.setLimit(400))
        XCTAssertNil(limiter.setLimit(nil))
        XCTAssertEqual(requester.requests, [63, 50, 99, 100])
        requester.result = .failure("macOS did not save the charge limit.")
        XCTAssertEqual(limiter.setLimit(60), "macOS did not save the charge limit.")
    }

    func testSwitchDoesNothingWhereItIsNotOffered() {
        let requester = RecordingRequester()
        let limiter = ChargeLimitSwitch(reader: FixedReader(), requester: requester, mode: .unavailable)
        XCTAssertEqual(limiter.setLimit(60), ChargeLimitFailure.unsupported.message)
        XCTAssertFalse(limiter.snapshot().isAvailable)
        XCTAssertTrue(requester.requests.isEmpty)
    }

    func testStoredLevelDefaultsToEightyAndStaysInRange() {
        let defaults = InMemoryUserDefaults()
        XCTAssertEqual(ChargeLimitPreferences.storedLevel(in: defaults), 80)
        ChargeLimitPreferences.store(52, in: defaults)
        XCTAssertEqual(ChargeLimitPreferences.storedLevel(in: defaults), 52)
        defaults.set(5, forKey: ChargeLimitPreferences.levelKey)
        XCTAssertEqual(ChargeLimitPreferences.storedLevel(in: defaults), 50)
        defaults.set(100, forKey: ChargeLimitPreferences.levelKey)
        XCTAssertEqual(ChargeLimitPreferences.storedLevel(in: defaults), 99)
    }

    // MARK: Store

    @MainActor
    func testChoosingALevelAppliesItAndTurningOffReleasesIt() async throws {
        let controller = ChargeStoreController()
        let defaults = InMemoryUserDefaults()
        let store = SwitchStore(controller: controller, defaults: defaults, enableRuntimeServices: false)
        XCTAssertEqual(store.chargeLimitLevel, 80)

        store.setChargeLimitLevel(52)
        try await waitUntil { controller.requests.count == 1 && !store.isActionBusy(.chargeLimit) }
        XCTAssertEqual(controller.requests, [52])
        XCTAssertEqual(store.chargeLimitLevel, 52)
        XCTAssertEqual(ChargeLimitPreferences.storedLevel(in: defaults), 52)
        XCTAssertEqual(store.snapshots[.chargeLimit]?.isOn, true)

        store.set(.chargeLimit, enabled: false)
        try await waitUntil { controller.requests.count == 2 && !store.isActionBusy(.chargeLimit) }
        XCTAssertEqual(controller.requests, [52, nil])
        XCTAssertEqual(store.snapshots[.chargeLimit]?.isOn, false)
        XCTAssertEqual(store.chargeLimitLevel, 52, "Turning the limit off keeps the chosen level")
    }

    @MainActor
    func testARunOfStepperChangesSendsOnlyTheLastLevel() async throws {
        let controller = ChargeStoreController()
        let store = SwitchStore(controller: controller, defaults: InMemoryUserDefaults(), enableRuntimeServices: false)
        for level in [61, 62, 63, 64] { store.setChargeLimitLevel(level, debounced: true) }
        XCTAssertEqual(store.chargeLimitLevel, 64)
        XCTAssertTrue(controller.requests.isEmpty)
        try await waitUntil(timeout: 4) { controller.requests.count == 1 && !store.isActionBusy(.chargeLimit) }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(controller.requests, [64])
    }

    @MainActor
    func testALimitChangedInSystemSettingsBecomesTheLevelShown() async throws {
        let controller = ChargeStoreController()
        let defaults = InMemoryUserDefaults()
        let store = SwitchStore(controller: controller, defaults: defaults, enableRuntimeServices: false)
        controller.setSystem(limit: 85, enabled: true)
        store.refreshAsync(.chargeLimit)
        try await waitUntil { store.chargeLimitLevel == 85 }
        XCTAssertEqual(ChargeLimitPreferences.storedLevel(in: defaults), 85)
        XCTAssertTrue(controller.requests.isEmpty, "Mac Switch reads the system setting; it never writes its own back")

        // A limit another tool set outside the offered range is shown but not adopted.
        controller.setSystem(limit: 30, enabled: true)
        store.refreshAsync(.chargeLimit)
        try await waitUntil { store.snapshots[.chargeLimit]?.level == 30 }
        XCTAssertEqual(store.chargeLimitLevel, 85)
    }

    @MainActor
    func testHidingTheRowReleasesTheLimitOnlyWhenMacSwitchMayChangeIt() async throws {
        let allowed = ChargeStoreController()
        allowed.setSystem(limit: 60, enabled: true)
        let store = SwitchStore(controller: allowed, defaults: InMemoryUserDefaults(), enableRuntimeServices: false)
        store.setEnabled(.chargeLimit, true)
        try await waitUntil { store.snapshots[.chargeLimit]?.isOn == true }
        store.setEnabled(.chargeLimit, false)
        try await waitUntil { !store.enabledKinds.contains(.chargeLimit) }
        XCTAssertEqual(allowed.requests, [nil], "Hiding follows the app convention and turns the switch off")

        // Never authorized: a limit chosen in System Settings is left alone and hiding is not blocked.
        let unauthorized = ChargeStoreController()
        unauthorized.canChange = false
        unauthorized.setSystem(limit: 80, enabled: true)
        let other = SwitchStore(controller: unauthorized, defaults: InMemoryUserDefaults(), enableRuntimeServices: false)
        other.setEnabled(.chargeLimit, true)
        try await waitUntil { other.snapshots[.chargeLimit]?.isOn == true }
        other.setEnabled(.chargeLimit, false)
        XCTAssertFalse(other.enabledKinds.contains(.chargeLimit))
        XCTAssertTrue(unauthorized.requests.isEmpty)
    }

    @MainActor
    func testTheFirstUseInstallsTheHelperThenAppliesTheLevel() async throws {
        let controller = ChargeStoreController()
        controller.canChange = false
        let store = SwitchStore(controller: controller, defaults: InMemoryUserDefaults(), enableRuntimeServices: false)

        store.setChargeLimitLevel(60)
        // One password prompt, then the level that was chosen; nothing else to click.
        try await waitUntil { controller.requests == [60] && !store.isActionBusy(.chargeLimit) && !store.privilegedHelperInstalling }
        XCTAssertEqual(controller.installRequests, [.chargeLimit])
        XCTAssertNil(store.lastError, "Installing the helper is a step, not an error")
        XCTAssertNil(store.snapshots[.chargeLimit]?.warning)
        XCTAssertEqual(store.snapshots[.chargeLimit]?.isOn, true)
        XCTAssertFalse(controller.lastPrompt.isEmpty, "The password dialog explains why it is asking")
    }

    @MainActor
    func testTheLevelChosenBeforeSetupIsTheOneAppliedEvenWhenALimitIsAlreadyOn() async throws {
        let controller = ChargeStoreController()
        controller.canChange = false
        controller.setSystem(limit: 80, enabled: true) // Set earlier in System Settings.
        let store = SwitchStore(controller: controller, defaults: InMemoryUserDefaults(), enableRuntimeServices: false)
        store.refreshAsync(.chargeLimit)
        try await waitUntil { store.snapshots[.chargeLimit]?.level == 80 }

        store.setChargeLimitLevel(60)
        try await waitUntil { !controller.requests.isEmpty && !store.isActionBusy(.chargeLimit) && !store.privilegedHelperInstalling }
        XCTAssertEqual(controller.requests, [60], "Not the 80 macOS reported while the password dialog was open")
        XCTAssertEqual(store.chargeLimitLevel, 60)
    }

    @MainActor
    func testTheLastChoiceMadeWhileThePasswordDialogIsOpenIsTheOneApplied() async throws {
        for (second, expected) in [(Int?.some(62), [Int?.some(62)]), (nil, [Int?.none])] {
            let controller = ChargeStoreController()
            controller.canChange = false
            controller.setSystem(limit: 80, enabled: true)
            let gate = DispatchSemaphore(value: 0)
            controller.installGate = gate
            let store = SwitchStore(controller: controller, defaults: InMemoryUserDefaults(), enableRuntimeServices: false)
            store.refreshAsync(.chargeLimit)
            try await waitUntil { store.snapshots[.chargeLimit]?.isOn == true }

            store.setChargeLimitLevel(60)
            try await waitUntil { store.privilegedHelperInstalling && !store.isActionBusy(.chargeLimit) }
            if let second { store.setChargeLimitLevel(second) } else { store.set(.chargeLimit, enabled: false) }
            try await waitUntil { !store.isActionBusy(.chargeLimit) }
            gate.signal()
            try await waitUntil { !controller.requests.isEmpty && !store.isActionBusy(.chargeLimit) && !store.privilegedHelperInstalling }
            XCTAssertEqual(controller.requests, expected)
            XCTAssertEqual(controller.installRequests, [.chargeLimit], "One password dialog")
        }
    }

    @MainActor
    func testTurningTheSwitchOnIsRememberedSoTheRowSurvivesAMacOSUpgrade() async throws {
        let controller = ChargeStoreController()
        let defaults = InMemoryUserDefaults()
        let store = SwitchStore(controller: controller, defaults: defaults, enableRuntimeServices: false)
        XCTAssertNil(defaults.object(forKey: ChargeLimitPreferences.levelKey))
        store.set(.chargeLimit, enabled: true) // The switch alone, at the default level.
        try await waitUntil { controller.requests == [80] && !store.isActionBusy(.chargeLimit) }
        XCTAssertEqual(defaults.object(forKey: ChargeLimitPreferences.levelKey) as? Int, 80)
    }

    @MainActor
    func testTurningTheLimitOffCancelsALevelChangeStillWaitingToBeSent() async throws {
        let controller = ChargeStoreController()
        controller.setSystem(limit: 70, enabled: true)
        let store = SwitchStore(controller: controller, defaults: InMemoryUserDefaults(), enableRuntimeServices: false)
        store.refreshAsync(.chargeLimit)
        try await waitUntil { store.snapshots[.chargeLimit]?.isOn == true }

        store.setChargeLimitLevel(69, debounced: true) // A stepper tap, sent 0.9 s later.
        store.set(.chargeLimit, enabled: false)
        try await waitUntil { controller.requests == [nil] && !store.isActionBusy(.chargeLimit) }
        try await Task.sleep(for: .milliseconds(1300))
        XCTAssertEqual(controller.requests, [nil], "The limit must not come back on after it was turned off")
        XCTAssertEqual(store.snapshots[.chargeLimit]?.isOn, false)
    }

    @MainActor
    func testARequestMadeWhileThePasswordDialogIsOpenWaitsForTheSameAnswer() async throws {
        let controller = ChargeStoreController()
        controller.canChange = false
        let gate = DispatchSemaphore(value: 0)
        controller.installGate = gate
        let store = SwitchStore(controller: controller, defaults: InMemoryUserDefaults(), enableRuntimeServices: false)
        let answers = AnswerRecorder()
        store.installPrivilegedHelper(for: .keepAwake) { answers.record("first", $0) }
        store.installPrivilegedHelper(for: .chargeLimit) { answers.record("second", $0) }
        XCTAssertTrue(store.privilegedHelperInstalling)
        gate.signal()
        try await waitUntil { answers.values.count == 2 }
        XCTAssertEqual(answers.values, ["first true", "second true"])
        XCTAssertEqual(controller.installRequests, [.keepAwake], "One dialog, not two")
    }

    @MainActor
    func testAFailedHelperUpdateOffersThePasswordInstallAndClearsOnceItSucceeds() async throws {
        let controller = ChargeStoreController()
        let store = SwitchStore(controller: controller, defaults: InMemoryUserDefaults(), enableRuntimeServices: false)
        store.reportPrivilegedHelperUpdateFailed()
        XCTAssertTrue(store.privilegedHelperNeedsUpdate)
        XCTAssertEqual(store.lastError, SwitchStore.privilegedHelperUpdateFailedMessage)

        store.installPrivilegedHelper(for: .keepAwake)
        try await waitUntil { !store.privilegedHelperNeedsUpdate && !store.privilegedHelperInstalling }
        XCTAssertNil(store.lastError)
    }

    @MainActor
    func testClosingThePasswordDialogLeavesEverythingAsItWas() async throws {
        let controller = ChargeStoreController()
        controller.canChange = false
        controller.installResult = .canceled
        let store = SwitchStore(controller: controller, defaults: InMemoryUserDefaults(), enableRuntimeServices: false)
        store.setChargeLimitLevel(60)
        try await waitUntil { controller.installRequests.count == 1 && !store.privilegedHelperInstalling }
        try await waitUntil { !store.isActionBusy(.chargeLimit) }
        XCTAssertTrue(controller.requests.isEmpty)
        XCTAssertNil(store.lastError, "Closing the dialog is the user's choice, not a failure")
        XCTAssertNil(store.snapshots[.chargeLimit]?.warning)
    }

    @MainActor
    func testAFailedInstallIsReported() async throws {
        let controller = ChargeStoreController()
        controller.canChange = false
        controller.installResult = .failed(HelperFeature.chargeLimit.unsignedMessage)
        let store = SwitchStore(controller: controller, defaults: InMemoryUserDefaults(), enableRuntimeServices: false)
        store.setChargeLimitLevel(60)
        try await waitUntil { store.lastError == HelperFeature.chargeLimit.unsignedMessage }
        XCTAssertFalse(store.privilegedHelperInstalling)
        XCTAssertTrue(controller.requests.isEmpty)
        XCTAssertNil(store.snapshots[.chargeLimit]?.warning)
    }

    @MainActor
    func testLidClosedKeepAwakeInstallsTheHelperBeforeTurningOn() async throws {
        let controller = ChargeStoreController()
        controller.canChange = false
        controller.installResult = .canceled
        let store = SwitchStore(controller: controller, defaults: InMemoryUserDefaults(), enableRuntimeServices: false)
        let initial = store.keepAwakeWhenLidClosed
        if initial { store.setKeepAwakeWhenLidClosed(false) }

        store.setKeepAwakeWhenLidClosed(true)
        try await waitUntil { controller.installRequests == [.keepAwake] && !store.privilegedHelperInstalling }
        XCTAssertFalse(store.keepAwakeWhenLidClosed, "Without the helper the mode stays off")

        controller.installResult = .installed
        store.setKeepAwakeWhenLidClosed(true)
        try await waitUntil { store.keepAwakeWhenLidClosed }
        XCTAssertEqual(controller.installRequests, [.keepAwake, .keepAwake])

        // Installed now: later changes go straight through.
        store.setKeepAwakeWhenLidClosed(false)
        store.setKeepAwakeWhenLidClosed(true)
        try await waitUntil { store.keepAwakeWhenLidClosed }
        XCTAssertEqual(controller.installRequests.count, 2)
    }

    // MARK: Helper installation

    func testOnlyANewerSignedHelperReplacesTheInstalledOne() {
        let now = Date()
        XCTAssertEqual(HelperUpdateDecision(installed: now, candidate: now.addingTimeInterval(60)), .replace)
        XCTAssertEqual(HelperUpdateDecision(installed: now, candidate: now), .upToDate)
        XCTAssertEqual(HelperUpdateDecision(installed: now, candidate: now.addingTimeInterval(-60)), .refuse,
                       "An old app must not put an older helper back")
        XCTAssertEqual(HelperUpdateDecision(installed: nil, candidate: now), .refuse)
        XCTAssertEqual(HelperUpdateDecision(installed: now, candidate: nil), .refuse)
    }

    func testTheHelperOnlyCopiesFromInsideAnAppBundle() {
        XCTAssertTrue(HelperSourcePath.isAcceptable("/Applications/Mac Switch.app/Contents/Helpers/MacSwitchSleepHelper"))
        XCTAssertFalse(HelperSourcePath.isAcceptable("Mac Switch.app/Contents/Helpers/MacSwitchSleepHelper"))
        XCTAssertFalse(HelperSourcePath.isAcceptable("/tmp/MacSwitchSleepHelper"))
        XCTAssertFalse(HelperSourcePath.isAcceptable("/Applications/Mac Switch.app/Contents/Helpers/../../../../etc/MacSwitchSleepHelper"))
        XCTAssertFalse(HelperSourcePath.isAcceptable("/Applications/../tmp/X.app/Contents/Helpers/MacSwitchSleepHelper"))
    }

    func testTheInstallScriptChecksTheCopyBeforeInstallingIt() throws {
        let source = "/Applications/O'Brien's \"Mac Switch\".app/Contents/Helpers/MacSwitchSleepHelper"
        let requirement = try XCTUnwrap(HelperCodeCheck.requirement(team: "AW54C93V4H"))
        let script = PrivilegedHelperInstaller.script(source: source, requirement: requirement)

        // Valid /bin/sh, without running anything.
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/bin/sh")
        check.arguments = ["-n", "-c", script]
        try check.run()
        check.waitUntilExit()
        XCTAssertEqual(check.terminationStatus, 0)

        XCTAssertTrue(script.contains("SRC=" + PrivilegedHelperInstaller.shellQuoted(source)))
        let copy = try XCTUnwrap(script.range(of: "-m 700 \"$SRC\" \"$TMP\""))
        let verify = try XCTUnwrap(script.range(of: "/usr/bin/codesign --verify --strict -R \"=$REQ\" \"$TMP\""))
        let install = try XCTUnwrap(script.range(of: "/bin/mv -f \"$TMP\" \"$DEST\""))
        XCTAssertLessThan(copy.lowerBound, verify.lowerBound, "The root-only copy is what gets checked")
        XCTAssertLessThan(verify.lowerBound, install.lowerBound, "Nothing is installed before the check")
        XCTAssertTrue(script.hasPrefix("set -eu"), "Any failed step stops the install")
        XCTAssertTrue(script.contains("TMP=$(/usr/bin/mktemp "), "A fresh temp file, never one the helper's own update uses")
        XCTAssertTrue(script.contains("/bin/launchctl bootstrap system \"$PLIST\" || { /bin/rm -f \"$PLIST\" \"$DEST\"; exit 1; }"),
                      "A helper launchd will not load is taken out again, so it never looks installed")
        XCTAssertTrue(script.contains("<key>AssociatedBundleIdentifiers</key><array><string>com.maxyu.macswitch</string></array>"))
        XCTAssertTrue(script.contains("DIR=" + PrivilegedHelperInstaller.shellQuoted(SleepHelperIdentity.installDirectory)))
        XCTAssertTrue(script.contains("PLIST=" + PrivilegedHelperInstaller.shellQuoted(SleepHelperIdentity.launchDaemonPlistPath)))
        XCTAssertFalse(script.contains("\n"), "One line, so the AppleScript literal needs no newline escapes")
    }

    func testTheAppleScriptLiteralCannotBeBrokenOutOf() {
        let literal = PrivilegedHelperInstaller.appleScriptLiteral(#"a "quoted" \ value"#)
        XCTAssertEqual(literal, #""a \"quoted\" \\ value""#)
        let script = PrivilegedHelperInstaller.appleScript(shellScript: "echo \"x\"", prompt: "p")
        XCTAssertEqual(script, #"do shell script "echo \"x\"" with prompt "p" with administrator privileges"#)
    }

    func testRemovalStopsTheHelperBeforeDeletingIt() throws {
        let script = PrivilegedHelperInstaller.removalScript
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/bin/sh")
        check.arguments = ["-n", "-c", script]
        try check.run()
        check.waitUntilExit()
        XCTAssertEqual(check.terminationStatus, 0)
        let bootout = try XCTUnwrap(script.range(of: "/bin/launchctl bootout \"system/$L\""))
        let delete = try XCTUnwrap(script.range(of: "/bin/rm -f \"$PLIST\" \"$DEST\""))
        XCTAssertLessThan(bootout.lowerBound, delete.lowerBound, "The helper gives lid sleep back before its files go")
        XCTAssertFalse(PrivilegedHelperInstaller.disabledInSettingsMessage.lowercased().contains("charge limit"),
                       "Its Fix button must open Login Items, not a feature's settings")
        XCTAssertTrue(PrivilegedHelperInstaller.disabledInSettingsMessage.lowercased().contains("login item"))
    }

    func testAnUpdateRestartsTheHelperOnlyAfterReplying() throws {
        let power = ChargeTestPower()
        let maintenance = FakeMaintenance()
        let exits = ExitRecorder()
        let server = SleepHelperServer(
            coordinator: try SleepLeaseCoordinator(power: power, recovery: ChargeTestRecovery()),
            requirement: try currentProcessRequirement(),
            maintenance: maintenance,
            terminate: { exits.record($0) }
        )
        let listener = ChargeTestListener(server: server)
        defer { listener.close() }
        let client = SleepHelperClient(connectionFactory: { listener.connect() }, serviceValidation: { nil })
        XCTAssertNil(client.setDisabled(true, until: nil))

        let proxy = try helperProxy(listener)
        let outcome = UpdateOutcome()
        proxy.connection.resume()
        defer { proxy.connection.invalidate() }
        proxy.helper.updateHelper(fromBundledExecutable: "/Applications/Mac Switch.app/Contents/Helpers/MacSwitchSleepHelper") { outcome.set($0, $1) }
        XCTAssertEqual(outcome.value?.replaced, true)
        XCTAssertTrue(exits.codes.isEmpty, "The reply leaves before the process ends")
        server.stopForUpdate() // Replacing the executable fires the watcher; the update decides when to exit.
        let deadline = Date().addingTimeInterval(3)
        while exits.codes.isEmpty, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(exits.codes, [0], "Exactly one exit, then launchd starts the new build")
        XCTAssertFalse(power.disabled, "Lid sleep goes back to macOS until the app reconnects")
    }

    private func helperProxy(_ listener: ChargeTestListener) throws -> (connection: NSXPCConnection, helper: any SleepHelperProtocol) {
        let connection = listener.connect()
        connection.remoteObjectInterface = NSXPCInterface(with: SleepHelperProtocol.self)
        let proxy = try XCTUnwrap(connection.synchronousRemoteObjectProxyWithErrorHandler { error in
            XCTFail("\(error)")
        } as? any SleepHelperProtocol)
        return (connection, proxy)
    }

    func testAnUpdateThatIsNotNeededKeepsTheHelperRunning() throws {
        let maintenance = FakeMaintenance()
        maintenance.replaceResult = .success(false)
        let exits = ExitRecorder()
        let server = SleepHelperServer(
            coordinator: try SleepLeaseCoordinator(power: ChargeTestPower(), recovery: ChargeTestRecovery()),
            requirement: try currentProcessRequirement(),
            maintenance: maintenance,
            terminate: { exits.record($0) }
        )
        let listener = ChargeTestListener(server: server)
        defer { listener.close() }
        let (connection, proxy) = try helperProxy(listener)
        connection.resume()
        defer { connection.invalidate() }
        let path = "/Applications/Mac Switch.app/Contents/Helpers/MacSwitchSleepHelper"

        let upToDate = UpdateOutcome()
        proxy.updateHelper(fromBundledExecutable: path) { upToDate.set($0, $1) }
        XCTAssertEqual(upToDate.value?.replaced, false)
        XCTAssertNil(upToDate.value?.error)

        maintenance.replaceResult = .failure(.older)
        let refused = UpdateOutcome()
        proxy.updateHelper(fromBundledExecutable: path) { refused.set($0, $1) }
        XCTAssertEqual(refused.value?.replaced, false)
        XCTAssertEqual(refused.value?.error, HelperMaintenanceFailure.older.message)

        // The watcher fires during normal operation again once the attempt is over.
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertTrue(exits.codes.isEmpty)
        server.stopForUpdate()
        let deadline = Date().addingTimeInterval(3)
        while exits.codes.isEmpty, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(exits.codes, [0])
    }

    // MARK: Helper transport

    func testChargeLimitRequestsTravelOverXPCWithoutDisturbingTheSleepLease() throws {
        let power = ChargeTestPower()
        let charge = ScriptedChargeController()
        let server = SleepHelperServer(
            coordinator: try SleepLeaseCoordinator(power: power, recovery: ChargeTestRecovery()),
            requirement: try currentProcessRequirement(),
            chargeLimit: charge
        )
        let listener = ChargeTestListener(server: server)
        defer { listener.close() }
        let client = SleepHelperClient(connectionFactory: { listener.connect() }, serviceValidation: { nil })

        XCTAssertNil(client.setDisabled(true, until: nil))
        XCTAssertEqual(client.setChargeLimit(60), .success(.applied))
        charge.script(.success(.pending))
        XCTAssertEqual(client.setChargeLimit(100), .success(.pending))
        charge.script(.failure(.notSaved))
        XCTAssertEqual(client.setChargeLimit(70), .failure(ChargeLimitFailure.notSaved.message))
        XCTAssertTrue(power.disabled, "A refused charge limit must not drop the Keep Awake lease")

        XCTAssertEqual(client.setChargeLimit(30), .failure(ChargeLimitFailure.invalidLimit.message))
        XCTAssertEqual(client.setChargeLimit(101), .failure(ChargeLimitFailure.invalidLimit.message))
        XCTAssertEqual(charge.requests, [60, 100, 70], "Out-of-range levels never leave the app")
        XCTAssertNil(client.setDisabled(false, until: nil))
    }

    func testAHelperWithoutChargeControlReportsItAsUnsupported() throws {
        let server = SleepHelperServer(
            coordinator: try SleepLeaseCoordinator(power: ChargeTestPower(), recovery: ChargeTestRecovery()),
            requirement: try currentProcessRequirement()
        )
        let listener = ChargeTestListener(server: server)
        defer { listener.close() }
        let client = SleepHelperClient(connectionFactory: { listener.connect() }, serviceValidation: { nil })
        XCTAssertEqual(client.setChargeLimit(60), .failure(ChargeLimitFailure.unsupported.message))
    }

    func testAMissingHelperPointsToChargeLimitSettings() {
        let client = SleepHelperClient(
            connectionFactory: { XCTFail("No connection is opened before authorization"); return NSXPCConnection() },
            serviceValidation: { SleepHelperClient.chargeLimitApprovalMessage }
        )
        XCTAssertEqual(client.setChargeLimit(60), .failure(SleepHelperClient.chargeLimitApprovalMessage))
        XCTAssertTrue(SleepHelperClient.chargeLimitApprovalMessage.lowercased().contains("charge limit"))
        XCTAssertFalse(SleepHelperClient.chargeLimitApprovalMessage.lowercased().contains("login item"),
                       "The fix button must open Charge Limit settings, where authorization starts")
    }

    // MARK: Localization

    func testEveryShippedLanguageLocalizesTheChargeLimitExperience() throws {
        var expectedKeys: Set<String> = [
            "Limited to %@", "Charging to %@", "Draining to %@", "Holding at %@", "Waiting for macOS to apply %@",
            ChargeLimitStatus.chargingToFull, ChargeLimitStatus.optimizedChargingPause,
            ChargeLimitStatus.unsupportedMessage, ChargeLimitStatus.unavailableMessage,
            SleepHelperClient.chargeLimitApprovalMessage,
            HelperFeature.chargeLimit.unsignedMessage, HelperFeature.chargeLimit.identityMessage,
            HelperFeature.chargeLimit.unavailableMessage, HelperFeature.chargeLimit.timeoutMessage,
            "Enable \"Charge Limit\" failed", "Disable \"Charge Limit\" failed", "Charge Limit is not available",
            "Open Charge Limit", "Charge Limit enabled", "Charge Limit available", "Charge Limit unavailable",
            "Charge Limit sets the macOS charge limit, including levels below the 80% that System Settings offers.",
            "Limit:", "Charge limit", "Decrease charge limit", "Increase charge limit",
            "Authorize Charge Limit", "Charge Limit access is ready",
            "Authorize Charge Limit once with your Mac password. Later changes and updates do not ask again.",
            "Authorize Keep Awake once with your Mac password. Later changes and updates do not ask again.",
            PrivilegedHelperInstaller.promptKey, PrivilegedHelperInstaller.removalPromptKey,
            PrivilegedHelperInstaller.disabledInSettingsMessage, "Remove Helper",
            "Removes the helper from this Mac. Charge Limit and lid-closed Keep Awake ask for your password again the next time they need it.",
            "Above the limit, the Mac runs on battery while plugged in until it reaches the limit.",
            "macOS occasionally charges to full to calibrate the battery, whatever the limit.",
            "Turn the switch off before removing Mac Switch. Otherwise the limit stays in macOS.",
            "System Settings may show 0% while the limit is below 80%.",
            "Choose charge limit", "Charge Limit options", "Enter your password to finish setup",
            ChargeLimitFailure.notAdopted.message, ChargeLimitStatus.leftoverWarning, ChargeLimitStatus.notAppliedWarning,
            ChargeLimitStatus.uncheckedSystemWarning, ChargeLimitStatus.releaseOnlyExplanation,
            "You can always change or remove the limit in System Settings > Battery > Charging.",
            SwitchStore.privilegedHelperUpdateFailedMessage, "Update Helper",
            "Use the Charge Limit options panel to choose the level macOS stops charging at."
        ]
        for failure in [ChargeLimitFailure.unsupported, .invalidLimit, .unreadable, .notSaved, .notEnabled, .notDisabled, .notReleased] {
            expectedKeys.insert(failure.message)
        }
        // "Limit:" is spelled the same in several languages.
        let sharedSpellings: Set<String> = ["Limit:"]
        for locale in ["en", "zh-Hans", "zh-Hant", "es", "ja", "ko", "de", "fr", "it", "pt"] {
            let localized = try strings(in: locale)
            for key in expectedKeys {
                let value = try XCTUnwrap(localized[key], "\(locale) is missing \(key)")
                XCTAssertEqual(value.contains("%@"), key.contains("%@"), "\(locale) changed the placeholder in \(key)")
                if locale != "en", !sharedSpellings.contains(key) {
                    XCTAssertNotEqual(value, key, "\(locale) did not translate \(key)")
                }
            }
        }
        for language in AppLanguage.allCases where language != .english && language != .system {
            XCTAssertNotEqual(L10n.switchTitle(.chargeLimit, language: language), "Charge Limit", "\(language) has no switch title")
        }
    }

    func testChargeLimitSubtitlesLocalizeWithTheirLevel() throws {
        let match = try XCTUnwrap(L10n.runtimeTemplateMatch(for: "Waiting for macOS to apply 52%"))
        XCTAssertEqual(match.template, "Waiting for macOS to apply %@")
        XCTAssertEqual(match.argument, "52%")
        XCTAssertEqual(L10n.runtimeTemplateMatch(for: "Holding at 60%")?.template, "Holding at %@")
        XCTAssertEqual(L10n.runtimeTemplateMatch(for: "Limited to 73%")?.argument, "73%")
        let catalog = try strings(in: "zh-Hans")
        let template = try XCTUnwrap(catalog["Draining to %@"])
        XCTAssertEqual(template.replacingOccurrences(of: "%@", with: "50%"), "正在放电至 50%")
    }

    // MARK: Helpers

    private func strings(in locale: String) throws -> [String: String] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/\(locale).lproj/Localizable.strings")
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: try Data(contentsOf: url), format: nil) as? [String: String])
    }

    @MainActor
    private func waitUntil(timeout: TimeInterval = 3, _ condition: @MainActor () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), "Condition was not met within \(timeout)s")
    }

    private func currentProcessRequirement() throws -> String {
        var dynamic: SecCode?, code: SecStaticCode?, requirement: SecRequirement?, text: CFString?
        XCTAssertEqual(SecCodeCopySelf([], &dynamic), errSecSuccess)
        XCTAssertEqual(SecCodeCopyStaticCode(try XCTUnwrap(dynamic), [], &code), errSecSuccess)
        XCTAssertEqual(SecCodeCopyDesignatedRequirement(try XCTUnwrap(code), [], &requirement), errSecSuccess)
        XCTAssertEqual(SecRequirementCopyString(try XCTUnwrap(requirement), [], &text), errSecSuccess)
        return try XCTUnwrap(text) as String
    }
}

/// macOS as the helper sees it: the agent, its preferences, and powerd's registrations.
private final class FakeChargeSystem: ChargeAgentControlling, ChargePreferenceStoring, ChargeRegistrationReading, @unchecked Sendable {
    var enabled: Bool
    var agentLimit: Int
    var featureStored: Bool?
    var storedLimit: Int?
    var registered: [Int] = []
    var agentSupported = true
    var registersWrites = true
    var dropsWrites = false
    var ignoresDisable = false
    /// The number is saved, but the agent keeps its own target: a macOS that stopped reading it.
    var ignoresTargetWrites = false
    var failsEnable = false
    /// After this many reads the agent stops answering. nil: it always answers.
    var readsBeforeGoingSilent: Int?
    /// `.some(nil)`: the agent does not say whether the limit is supported.
    var supportAnswer: Bool?? = nil
    private var reads = 0
    private(set) var events: [String] = []

    init(enabled: Bool, limit: Int) {
        self.enabled = enabled
        agentLimit = limit
        featureStored = enabled
        storedLimit = limit
    }

    func controller(supported: Bool = true, canRelease: Bool? = nil, onExternalPower: Bool = true) -> ChargeLimitController {
        let releasable = canRelease ?? supported
        return ChargeLimitController(
            agent: self, preferences: self, registration: self,
            isSupportedSystem: { supported },
            canReleaseOnThisSystem: { releasable },
            isOnExternalPower: { onExternalPower },
            sleep: { _ in }
        )
    }

    func isSupported() -> Bool { agentSupported }
    func supportState() -> Bool? { supportAnswer ?? agentSupported }
    func limitState() throws -> ChargeAgentState {
        if let readsBeforeGoingSilent, reads >= readsBeforeGoingSilent { throw ChargeLimitFailure.unreadable }
        reads += 1
        return ChargeAgentState(limit: agentLimit, enabled: enabled)
    }
    func enable() throws {
        events.append("enable")
        if failsEnable { throw ChargeLimitFailure.notEnabled }
        enabled = true
        featureStored = true
        if let storedLimit, registersWrites { registered = [storedLimit] }
    }
    func disable() throws {
        events.append("disable")
        guard !ignoresDisable else { return }
        enabled = false
        featureStored = false
        registered = []
    }
    func read() throws -> ChargePreferenceState { ChargePreferenceState(featureEnabled: featureStored, limit: storedLimit) }
    func write(limit: Int) throws {
        events.append("write \(limit)")
        guard !dropsWrites else { return }
        featureStored = true
        storedLimit = limit
        if enabled, !ignoresTargetWrites {
            agentLimit = limit
            if registersWrites { registered = [limit] }
        }
    }
    func writeStoredLimit(_ limit: Int) throws {
        events.append("store \(limit)")
        storedLimit = limit
    }
    func registration() throws -> ChargeLimitRegistration {
        ChargeLimitRegistration(entries: registered.map { .init(limit: $0, reason: ChargeLimitRegistration.manualReason, terminated: false) })
    }
}

private final class MutableReader: ChargeLimitStateReading, @unchecked Sendable {
    private let lock = NSLock()
    private var reading: ChargeLimitReading
    init(_ reading: ChargeLimitReading) { self.reading = reading }
    func set(_ reading: ChargeLimitReading) { lock.withLock { self.reading = reading } }
    func read() -> ChargeLimitReading { lock.withLock { reading } }
}

/// Time awake, as `ProcessInfo.systemUptime` counts it.
private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: TimeInterval = 1_000
    var now: TimeInterval { lock.withLock { current } }
    func advance(_ seconds: TimeInterval) { lock.withLock { current += seconds } }
}

/// What the fake macOS agent client does, shared by every client the wrapper creates.
private final class AgentClientScript: @unchecked Sendable {
    private let lock = NSLock()
    private var made = 0
    private var enables = 0
    private var readsFail = false
    private var enableFails = false
    private var isSupported = true
    private var disableFails = false
    private var available = true
    private var isEnabled = true
    private var stall: DispatchSemaphore?
    var clientsMade: Int { lock.withLock { made } }
    var enableCalls: Int { lock.withLock { enables } }
    var failsReads: Bool { get { lock.withLock { readsFail } } set { lock.withLock { readsFail = newValue } } }
    var failsEnable: Bool { get { lock.withLock { enableFails } } set { lock.withLock { enableFails = newValue } } }
    var supported: Bool { get { lock.withLock { isSupported } } set { lock.withLock { isSupported = newValue } } }
    var failsDisable: Bool { get { lock.withLock { disableFails } } set { lock.withLock { disableFails = newValue } } }
    var clientAvailable: Bool { get { lock.withLock { available } } set { lock.withLock { available = newValue } } }
    var enabled: Bool { get { lock.withLock { isEnabled } } set { lock.withLock { isEnabled = newValue } } }
    var stallReads: DispatchSemaphore? { get { lock.withLock { stall } } set { lock.withLock { stall = newValue } } }
    func makeClient() -> (any ChargeLimitClientCalling)? {
        guard clientAvailable else { return nil }
        lock.withLock { made += 1 }
        return FakeAgentClient(script: self)
    }
    func noteEnable() { lock.withLock { enables += 1 } }
}

private struct FakeAgentClient: ChargeLimitClientCalling {
    let script: AgentClientScript
    func isChargeLimitSupported() -> Bool { script.supported }
    func readLimit(_ limit: UnsafeMutablePointer<Int>, enabled: UnsafeMutablePointer<ObjCBool>) throws {
        script.stallReads?.wait()
        if script.failsReads { throw ChargeLimitFailure.unreadable }
        limit.pointee = 70
        enabled.pointee = ObjCBool(script.enabled)
    }
    func enableLimit() throws {
        script.noteEnable()
        if script.failsEnable { throw ChargeLimitFailure.notEnabled }
    }
    func disableLimit() throws {
        if script.failsDisable { throw ChargeLimitFailure.notDisabled }
    }
    func optimizedChargingState() -> Int { 1 }
}

private struct StubReader: ChargeLimitStateReading {
    let reading: ChargeLimitReading
    func read() -> ChargeLimitReading { reading }
}

private final class AnswerRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    var values: [String] { lock.withLock { recorded } }
    func record(_ name: String, _ installed: Bool) { lock.withLock { recorded.append("\(name) \(installed)") } }
}

private struct FixedReader: ChargeLimitStateReading {
    func read() -> ChargeLimitReading { ChargeLimitReading(isSupported: true, agent: ChargeAgentState(limit: 80, enabled: false)) }
}

private final class RecordingRequester: ChargeLimitRequesting, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Int] = []
    private var stored = ChargeLimitRequestResult.success(.applied)
    var requests: [Int] { lock.withLock { recorded } }
    var result: ChargeLimitRequestResult {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
    func setChargeLimit(_ percent: Int) -> ChargeLimitRequestResult {
        lock.withLock { recorded.append(percent); return stored }
    }
}

private final class ChargeStoreController: SystemSwitchControlling, @unchecked Sendable {
    var onExternalChange: (@Sendable (SwitchKind) -> Void)?
    private let lock = NSLock()
    private var recorded: [Int?] = []
    private var system = ChargeAgentState(limit: 80, enabled: false)

    private var allowed = true
    private var installs: [HelperFeature] = []
    private var nextInstall = HelperInstallResult.installed
    private var prompt = ""
    var canChange: Bool {
        get { lock.withLock { allowed } }
        set { lock.withLock { allowed = newValue } }
    }
    var installResult: HelperInstallResult {
        get { lock.withLock { nextInstall } }
        set { lock.withLock { nextInstall = newValue } }
    }
    var installRequests: [HelperFeature] { lock.withLock { installs } }
    /// When set, the password dialog stays open until it is signalled.
    var installGate: DispatchSemaphore?
    var lastPrompt: String { lock.withLock { prompt } }
    var isPrivilegedHelperReady: Bool { canChange }
    func installPrivilegedHelper(for feature: HelperFeature, prompt: String) -> HelperInstallResult {
        installGate?.wait()
        return lock.withLock {
            installs.append(feature)
            self.prompt = prompt
            if nextInstall == .installed { allowed = true }
            return nextInstall
        }
    }
    var requests: [Int?] { lock.withLock { recorded } }
    func setSystem(limit: Int, enabled: Bool) { lock.withLock { system = ChargeAgentState(limit: limit, enabled: enabled) } }

    func snapshot(for kind: SwitchKind, keepAwakeDuration: KeepAwakeDuration) -> SwitchSnapshot {
        guard kind == .chargeLimit else { return .off }
        let state = lock.withLock { system }
        guard state.enabled else { return .off }
        return SwitchSnapshot(isOn: true, isAvailable: true, subtitle: "Limited to \(state.limit)%", warning: nil, level: state.limit)
    }
    func set(_ kind: SwitchKind, enabled: Bool, keepAwakeDuration: KeepAwakeDuration) -> SwitchOperationResult {
        SwitchOperationResult(snapshot: snapshot(for: kind, keepAwakeDuration: keepAwakeDuration), error: nil)
    }
    func setChargeLimit(_ level: Int?) -> SwitchOperationResult {
        guard canChange else {
            return SwitchOperationResult(
                snapshot: snapshot(for: .chargeLimit, keepAwakeDuration: .indefinitely),
                error: SleepHelperClient.chargeLimitApprovalMessage,
                needsAuthorization: true
            )
        }
        lock.withLock {
            recorded.append(level)
            system = ChargeAgentState(limit: level ?? system.limit, enabled: level != nil)
        }
        return SwitchOperationResult(snapshot: snapshot(for: .chargeLimit, keepAwakeDuration: .indefinitely), error: nil)
    }
    func setKeepAwake(enabled: Bool, duration: TimeInterval?, defaultDuration: KeepAwakeDuration) -> SwitchOperationResult {
        SwitchOperationResult(snapshot: .off, error: nil)
    }
    func performXcodeClean(progress: @escaping @Sendable (Double) -> Void) -> SwitchOperationResult {
        SwitchOperationResult(snapshot: .off, error: nil)
    }
    func prepareForTermination() {}
}

private final class FakeMaintenance: HelperMaintaining, @unchecked Sendable {
    private let lock = NSLock()
    private var nextReplace: Result<Bool, HelperMaintenanceFailure> = .success(true)
    var replaceResult: Result<Bool, HelperMaintenanceFailure> {
        get { lock.withLock { nextReplace } }
        set { lock.withLock { nextReplace = newValue } }
    }
    func replace(withBundledExecutable path: String) throws -> Bool { try lock.withLock { nextReplace }.get() }
}

private final class UpdateOutcome: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: (replaced: Bool, error: String?)?
    var value: (replaced: Bool, error: String?)? { lock.withLock { stored } }
    func set(_ replaced: Bool, _ error: String?) { lock.withLock { stored = (replaced, error) } }
}

private final class ExitRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Int32] = []
    var codes: [Int32] { lock.withLock { recorded } }
    func record(_ code: Int32) { lock.withLock { recorded.append(code) } }
}

private final class ScriptedChargeController: ChargeLimitControlling, @unchecked Sendable {
    enum Step { case success(ChargeLimitOutcome), failure(ChargeLimitFailure) }
    private let lock = NSLock()
    private var recorded: [Int] = []
    private var next = Step.success(.applied)
    var requests: [Int] { lock.withLock { recorded } }
    func script(_ step: Step) { lock.withLock { next = step } }
    func setLimit(_ percent: Int) throws -> ChargeLimitOutcome {
        let step = lock.withLock { () -> Step in recorded.append(percent); return next }
        switch step {
        case .success(let outcome): return outcome
        case .failure(let failure): throw failure
        }
    }
}

private final class ChargeTestListener: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    private let server: SleepHelperServer
    private let listener = NSXPCListener.anonymous()
    init(server: SleepHelperServer) {
        self.server = server
        super.init()
        listener.delegate = self
        listener.resume()
    }
    func connect() -> NSXPCConnection { NSXPCConnection(listenerEndpoint: listener.endpoint) }
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        server.listener(listener, shouldAcceptNewConnection: connection)
    }
    func close() { listener.invalidate() }
}

private final class ChargeTestPower: SleepPowerControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var state = false
    var disabled: Bool { lock.withLock { state } }
    func isSleepDisabled() throws -> Bool { disabled }
    func setSleepDisabled(_ disabled: Bool) throws { lock.withLock { state = disabled } }
}

private final class ChargeTestRecovery: SleepRecoveryStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var state = false
    func needsRecovery() throws -> Bool { lock.withLock { state } }
    func setNeedsRecovery(_ value: Bool) throws { lock.withLock { state = value } }
}
