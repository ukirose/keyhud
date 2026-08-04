import XCTest
@testable import KeyHUDCore

/// The part of the trigger that `HoldMachine` deliberately cannot cover.
///
/// `HoldMachine` is a pure value type precisely so the hold decision can be tested without
/// a keyboard, and everything it decides is tested there. What it cannot see is the world:
/// whether the tap is being fed at all. A hidden keyboard is exactly that case, and it is
/// reachable here only by pushing a real `CGEvent` through the real callback path.
final class TriggerTests: XCTestCase {
    /// A modifier press as the tap would deliver it.
    ///
    /// `flagsChanged` is the type that keeps arriving while the keyboard is hidden —
    /// measured, see SecureInput.swift — so a hold arms there exactly as it does normally.
    /// Nothing about the panel's absence is a consequence of the tap going quiet.
    private func command(down: Bool) -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil,
                            virtualKey: CGKeyCode(Trigger.Modifier.leftCommand.rawValue),
                            keyDown: true)!
        event.type = .flagsChanged
        event.flags = down ? .maskCommand : []
        return event
    }

    /// The gesture, as the tap would deliver it: down, straight back up, then down again
    /// and held. A bare hold asks for nothing — see `HoldMachineTests`, where that rule and
    /// the measurements behind it live.
    private func tapThenHold(_ trigger: Trigger) {
        trigger.handle(.flagsChanged, command(down: true))
        trigger.handle(.flagsChanged, command(down: false))
        trigger.handle(.flagsChanged, command(down: true))
    }

    private var hidden = false

    /// Holds ⌘ and never lets go, reporting whether a panel was raised and whether it then
    /// came down within `timeout`. No release is ever sent: everything that would normally
    /// end this hold travels on `keyDown`, which is what a hidden keyboard withholds.
    ///
    /// The waits are expectations rather than sleeps so the run loop actually turns — both
    /// the hold and its dismissal come from `DispatchQueue.main.asyncAfter`, which never
    /// runs if the test blocks the main thread they are scheduled on.
    private func holdCommand(expectPanel: Bool, thenDismissed: Bool, timeout: TimeInterval)
        -> (raised: Bool, dismissed: Bool) {
        let trigger = Trigger()
        trigger.holdThreshold = 0.02
        trigger.blindPanelBudget = 0.1
        trigger.secureInput = { self.hidden }

        let up = expectation(description: "panel raised")
        up.isInverted = !expectPanel
        var raised = false
        trigger.onHold = { raised = true; up.fulfill() }

        let down = expectation(description: "panel dismissed")
        down.isInverted = !thenDismissed
        var dismissed = false
        trigger.onRelease = { dismissed = true; down.fulfill() }

        tapThenHold(trigger)
        wait(for: [up], timeout: expectPanel ? 1.0 : 0.3)
        wait(for: [down], timeout: timeout)
        return (raised, dismissed)
    }

    /// No panel where the keys cannot be read.
    ///
    /// Everything that makes the panel unobtrusive — dismissing on the first chord, the
    /// post-chord grace window, and the recall-versus-lookup score it exists to feed — is
    /// built on seeing keys. Without them what is left is not a lesser version of this tool
    /// but a different one: a cheat sheet that sits over the app for as long as a modifier
    /// is held, feeding a score that cannot move.
    ///
    /// This is per app in practice even though the flag is not. TN2150 requires an app to
    /// release secure input as it loses keyboard focus and Ghostty's implementation does, so
    /// the app in front is the app hiding the keyboard, and a hold only ever happens in the
    /// app in front.
    func testAHiddenKeyboardWithholdsThePanel() {
        hidden = true
        XCTAssertFalse(holdCommand(expectPanel: false, thenDismissed: false, timeout: 0.3).raised)
    }

    /// Without which the case above proves nothing: a trigger that never fires at all would
    /// satisfy it perfectly.
    func testAVisibleKeyboardRaisesThePanelAndKeepsIt() {
        hidden = false
        let result = holdCommand(expectPanel: true, thenDismissed: false, timeout: 0.5)
        XCTAssertTrue(result.raised)
        XCTAssertFalse(result.dismissed)
    }

    /// The remaining gap: the keyboard goes dark under a modifier that is already held.
    ///
    /// A password field appearing mid-hold does this. The panel is already up and legitimate
    /// — it was raised while the keys were readable — but from that moment the chord that
    /// should dismiss it can no longer be seen, so it is stood in for. This is the only path
    /// on which the blind dismissal now fires.
    func testAKeyboardHiddenMidHoldStillLetsThePanelGo() {
        hidden = false
        let trigger = Trigger()
        trigger.holdThreshold = 0.02
        trigger.blindPanelBudget = 0.15
        trigger.secureInput = { self.hidden }

        let up = expectation(description: "panel raised")
        trigger.onHold = { up.fulfill() }
        let down = expectation(description: "panel dismissed")
        trigger.onRelease = { down.fulfill() }

        tapThenHold(trigger)
        wait(for: [up], timeout: 1.0)
        hidden = true                       // the password field appears, keys go dark
        wait(for: [down], timeout: 1.0)
    }
}
