import CoreGraphics
import XCTest
@testable import MacSwitch

final class InputLockTests: XCTestCase {
    private let esc = InputLockPolicy.escapeKeyCode

    // MARK: Holding Esc

    func testHoldingEscAloneForThreeSecondsEndsTheSession() {
        var tracker = EscapeHoldTracker()
        XCTAssertTrue(tracker.keyDown(esc, isRepeat: false, at: 10))
        XCTAssertFalse(tracker.isComplete(at: 12.9))
        XCTAssertTrue(tracker.isComplete(at: 13))
    }

    func testKeyRepeatKeepsTheOriginalStart() {
        var tracker = EscapeHoldTracker()
        XCTAssertTrue(tracker.keyDown(esc, isRepeat: false, at: 10))
        XCTAssertFalse(tracker.keyDown(esc, isRepeat: true, at: 11))
        XCTAssertFalse(tracker.keyDown(esc, isRepeat: true, at: 12))
        XCTAssertTrue(tracker.isComplete(at: 13))
    }

    func testReleasingEscEarlyStartsOver() {
        var tracker = EscapeHoldTracker()
        _ = tracker.keyDown(esc, isRepeat: false, at: 10)
        tracker.keyUp(esc)
        XCTAssertFalse(tracker.isComplete(at: 20))
        XCTAssertTrue(tracker.keyDown(esc, isRepeat: false, at: 20))
        XCTAssertFalse(tracker.isComplete(at: 22))
        XCTAssertTrue(tracker.isComplete(at: 23))
    }

    func testANewPressStartsOverEvenIfTheLastReleaseWasMissed() {
        var tracker = EscapeHoldTracker()
        _ = tracker.keyDown(esc, isRepeat: false, at: 10)
        XCTAssertTrue(tracker.keyDown(esc, isRepeat: false, at: 20))
        XCTAssertFalse(tracker.isComplete(at: 22))
        XCTAssertTrue(tracker.isComplete(at: 23))
    }

    func testFirstRepeatOfAnEscHeldBeforeTheLockStartsAHold() {
        var tracker = EscapeHoldTracker()
        XCTAssertTrue(tracker.keyDown(esc, isRepeat: true, at: 10))
        XCTAssertTrue(tracker.isComplete(at: 13))
    }

    func testAnotherKeyDuringTheHoldSpoilsItUntilEscIsReleased() {
        var tracker = EscapeHoldTracker()
        _ = tracker.keyDown(esc, isRepeat: false, at: 10)
        _ = tracker.keyDown(0, isRepeat: false, at: 11)
        tracker.keyUp(0)
        XCTAssertFalse(tracker.isComplete(at: 20))
        tracker.keyUp(esc)
        XCTAssertTrue(tracker.keyDown(esc, isRepeat: false, at: 21))
        XCTAssertTrue(tracker.isComplete(at: 24))
    }

    func testEscPressedWhileAnotherKeyIsHeldDoesNotCount() {
        var tracker = EscapeHoldTracker()
        _ = tracker.keyDown(0, isRepeat: false, at: 9)
        XCTAssertFalse(tracker.keyDown(esc, isRepeat: false, at: 10))
        XCTAssertFalse(tracker.isComplete(at: 20))
        tracker.keyUp(0)
        tracker.keyUp(esc)
        XCTAssertTrue(tracker.keyDown(esc, isRepeat: false, at: 21))
        XCTAssertTrue(tracker.isComplete(at: 24))
    }

    func testAKeyWhoseReleaseWasMissedIsForgotten() {
        var tracker = EscapeHoldTracker()
        _ = tracker.keyDown(0, isRepeat: false, at: 9)
        _ = tracker.keyDown(1, isRepeat: false, at: 9)
        tracker.keepOnly(pressed: [1])
        XCTAssertEqual(tracker.otherKeysDown, [1])
        tracker.keepOnly(pressed: [])
        XCTAssertTrue(tracker.keyDown(esc, isRepeat: false, at: 10))
        XCTAssertTrue(tracker.isComplete(at: 13))
    }

    func testModifiersSpoilTheHold() {
        var tracker = EscapeHoldTracker()
        tracker.modifiersChanged(anyDown: true)
        XCTAssertFalse(tracker.keyDown(esc, isRepeat: false, at: 10))
        XCTAssertFalse(tracker.isComplete(at: 20))

        var during = EscapeHoldTracker()
        _ = during.keyDown(esc, isRepeat: false, at: 10)
        during.modifiersChanged(anyDown: true)
        during.modifiersChanged(anyDown: false)
        XCTAssertFalse(during.isComplete(at: 20))
    }

    // MARK: Policy

    func testOnlyScreenCleaningEndsOnADesktopSwitch() {
        XCTAssertTrue(InputLockMode.screenClean.endsOnSpaceChange)
        XCTAssertFalse(InputLockMode.keyboardOnly.endsOnSpaceChange)
    }

    func testAStalledAppKeepsKeysBlockedUnderTheBlackScreenUntilItQuits() {
        XCTAssertEqual(InputLockPolicy.stallAction(silence: 1, showsOverlay: true), .none)
        XCTAssertEqual(InputLockPolicy.stallAction(silence: 5, showsOverlay: true), .none)
        XCTAssertEqual(InputLockPolicy.stallAction(silence: 9.9, showsOverlay: true), .none)
        XCTAssertEqual(InputLockPolicy.stallAction(silence: 10, showsOverlay: true), .terminate)
    }

    func testAStalledAppReleasesLockKeyboardAfterThreeSeconds() {
        XCTAssertEqual(InputLockPolicy.stallAction(silence: 2.9, showsOverlay: false), .none)
        XCTAssertEqual(InputLockPolicy.stallAction(silence: 3, showsOverlay: false), .release)
        // Lock Keyboard has no black screen, so it never quits the app.
        XCTAssertEqual(InputLockPolicy.stallAction(silence: 60, showsOverlay: false), .release)
    }

    func testMediaAndBrightnessKeysAreBlockedButThePowerKeyIsNot() {
        func key(_ type: Int) -> Int { type << 16 }
        XCTAssertTrue(InputLockPolicy.blocksSystemKey(subtype: 8, data1: key(0)))   // volume up
        XCTAssertTrue(InputLockPolicy.blocksSystemKey(subtype: 8, data1: key(3)))   // brightness down
        XCTAssertTrue(InputLockPolicy.blocksSystemKey(subtype: 8, data1: key(16)))  // play
        XCTAssertTrue(InputLockPolicy.blocksSystemKey(subtype: 8, data1: key(22)))  // keyboard light down
        XCTAssertFalse(InputLockPolicy.blocksSystemKey(subtype: 8, data1: key(6)))  // power
        XCTAssertFalse(InputLockPolicy.blocksSystemKey(subtype: 7, data1: 1))       // mouse buttons
    }

    func testOnlyDisabledTapsForceAnExit() {
        XCTAssertTrue(ScreenCleanExitPolicy.requiresFailSafeExit(type: .tapDisabledByTimeout))
        XCTAssertTrue(ScreenCleanExitPolicy.requiresFailSafeExit(type: .tapDisabledByUserInput))
        XCTAssertFalse(ScreenCleanExitPolicy.requiresFailSafeExit(type: .leftMouseDown))
        XCTAssertFalse(ScreenCleanExitPolicy.requiresFailSafeExit(type: .keyDown))
    }
}
