import XCTest
@testable import KeyHUDCore

/// The hold decision, driven one event at a time.
///
/// Before this file there was no test of any kind over the trigger — layout, decoding,
/// scoring and chord matching all had suites and the thing that decides whether a panel
/// appears had none. An adversarial review then found two bugs in it in one pass. Both are
/// pinned below as the first two cases.
final class HoldMachineTests: XCTestCase {
    private var m = HoldMachine()

    /// A hand-wound clock. Starts well past zero so the very first press is not sitting
    /// inside the post-chord grace window by accident.
    private var now: TimeInterval = 1_000
    private func wait(_ seconds: TimeInterval) { now += seconds }

    private func press(_ mods: Shortcut.Mods, _ sides: Shortcut.Sides = .unknown) -> HoldMachine.Action {
        m.step(.modifiers(mods, sides), at: now)
    }
    private func type(_ mods: Shortcut.Mods) -> HoldMachine.Action { m.step(.key(mods), at: now) }
    private func release() -> HoldMachine.Action { m.step(.modifiers([], .unknown), at: now) }
    /// The 250ms timer arming this generation fires.
    @discardableResult private func timer() -> Bool { m.hold(generation: m.generation) }

    /// The first half of the gesture: down and straight back up, nothing typed.
    ///
    /// Almost every case here needs one, because a bare hold no longer asks for anything.
    /// That is the point of the change, and `testABareHoldAsksForNothing` is what stops
    /// this helper from quietly becoming the only thing under test.
    @discardableResult private func tap(_ mods: Shortcut.Mods,
                                        _ sides: Shortcut.Sides = .unknown) -> HoldMachine.Action {
        _ = press(mods, sides)
        wait(0.05)
        let a = release()
        wait(0.05)
        return a
    }

    // MARK: - the gesture, and the defect it was measured against

    /// The change itself. Holding a modifier asks for nothing at all.
    ///
    /// Every other case in this file makes the gesture first, so without this one they
    /// would all still pass against a machine that armed on any press whatsoever — the
    /// helper would be decorative and nothing would test what it is for.
    func testABareHoldAsksForNothing() {
        XCTAssertEqual(press([.command]), .nothing)
        XCTAssertFalse(m.armed)
        wait(2)
        XCTAssertEqual(press([.command, .shift]), .nothing, "however long it is held")
    }

    /// ⌘⇥, and ⌃→ to change Spaces. The reason the gesture changed.
    ///
    /// Measured over 831 real chords: 35% of every panel ever shown lived under 0.6
    /// seconds, taken down by the chord the user had been reaching for the whole time.
    /// ⌃→ and ⌃← alone accounted for 44 of them. The panel was not being read, it was
    /// being got out of the way — which is the same complaint CheatSheet carries about
    /// ⌘⇥ and never resolved.
    func testReachingForAppSwitcherOrSpacesShowsNothing() {
        for (label, mods) in [("⌘⇥", Shortcut.Mods.command), ("⌃→", .control)] {
            m = HoldMachine()
            XCTAssertEqual(press(mods), .nothing, "\(label): pressing the modifier")
            wait(0.6)                                  // a pause before deciding
            XCTAssertEqual(type(mods), .nothing, "\(label): and then the key")
            XCTAssertFalse(m.firing, "\(label) must never have raised a panel")
        }
    }

    /// The gesture goes stale, so a tap that was part of something else does not arm a
    /// hold made much later.
    func testATapGoesStale() {
        tap([.command])
        wait(HoldMachine.doubleTapWindow)
        XCTAssertEqual(press([.command]), .nothing)
    }

    /// A press long enough to be a hold is not a tap, so hold-release-hold is not the
    /// gesture. Otherwise ⌘⇥ twice in a row — hold, switch, hold again — would arm.
    func testALongPressIsNotATap() {
        _ = press([.command])
        wait(HoldMachine.tapMaxDuration + 0.01)
        _ = release()
        XCTAssertEqual(press([.command]), .nothing)
    }

    /// Nor is a press that had a chord in it, however brief. Typing ⌘C and immediately
    /// pressing ⌘ again is not a request for help.
    func testAChordMeansThePressWasNotATap() {
        _ = press([.command])
        _ = type([.command])
        _ = release()
        XCTAssertEqual(press([.command]), .nothing)
    }

    /// The gesture is per modifier: tapping ⌘ does not arm a hold of ⌃.
    func testTheTapAndTheHoldMustBeTheSameModifier() {
        tap([.command])
        XCTAssertEqual(press([.control]), .nothing)
    }

    // MARK: - the two bugs the review found

    /// Roll from ⌘ to ⌃ before the threshold and the panel used to appear almost at once:
    /// the pending timer stayed keyed to ⌘, so it fired on schedule for a key that had
    /// already been let go, showing the ⌃ page after 10ms of ⌃. The threshold is the one
    /// constant the whole design rests on, and this walked straight past it.
    func testChangingWhatIsHeldRestartsTheClock() {
        tap([.command])
        XCTAssertEqual(press([.command]), .arm)
        let first = m.generation
        XCTAssertEqual(press([.command, .control]), .arm, "a new key means a new hold")
        XCTAssertNotEqual(m.generation, first)

        // The timer from the ⌘ arming is stale and must do nothing.
        XCTAssertFalse(m.hold(generation: first))
        XCTAssertFalse(m.firing)
        XCTAssertTrue(timer(), "the current arming still fires on time")
    }

    /// Rolling off the modifier that was tapped ends the request.
    ///
    /// Tap ⌘, hold ⌘, add ⌃, then let ⌘ go: what is held is now ⌃, and nobody asked for
    /// the ⌃ page. This only applies before the panel is up — once it is, the same roll is
    /// a `.refine` and narrows what is shown, which is the whole reason refining exists.
    func testRollingOffTheTappedModifierStopsAsking() {
        tap([.command])
        XCTAssertEqual(press([.command]), .arm)
        XCTAssertEqual(press([.command, .control]), .arm, "⌘ is still in it")
        XCTAssertEqual(press([.control]), .nothing, "⌘ is not")
    }

    /// "Do not re-arm until every modifier is released" was enforced only for the key that
    /// was already down — and that key emits no further events while held, so the rule was
    /// enforced by accident. Type ⌘A, keep ⌘ down, touch ⌃: a panel appeared mid-edit.
    func testAChordSuppressesUntilEverythingIsReleased() {
        tap([.command])
        _ = press([.command])
        _ = type([.command])                                  // ⌘A
        XCTAssertEqual(press([.command, .control]), .nothing, "still mid-chord")
        XCTAssertEqual(press([.command]), .nothing)
        XCTAssertFalse(m.armed)

        _ = release()
        tap([.command])
        XCTAssertEqual(press([.command]), .arm, "letting go ends the gesture; this is a new one")
    }

    // MARK: - letting go ends the gesture, and nothing outlives it

    /// ^A ^E ^K with Control let go between them — how the Emacs layer is actually typed.
    ///
    /// Every press here arms, and that is the intended behaviour now. It did not used to be:
    /// a one-second cooldown after each chord kept the panel away, because a panel that
    /// flashed between chords marked everything it listed as looked-up and held whole layers
    /// at zero. The harm was real and measured, but the cure was applied to the display to
    /// protect a number, and the cost was that using one shortcut and immediately reaching
    /// for the panel to find the next one did nothing at all.
    ///
    /// Arming is not showing. The 250ms threshold `Trigger` holds these against is what a
    /// fast run never reaches, so the flash the cooldown was aimed at does not happen here
    /// either — and if it does, `AppDelegate.readTime` now declines to record it, which is
    /// where a scoring rule belongs.
    func testEveryFreshPressAfterAReleaseArms() {
        for chord in 1...5 {
            tap([.control])
            XCTAssertEqual(press([.control]), .arm, "chord \(chord) of the run")
            _ = type([.control])
            _ = release()
            wait(0.2)                                         // the pace of a fast run
        }
    }

    /// The rule that does survive, and the one the cooldown was mistaken for.
    ///
    /// A chord typed with the modifier still down is the same gesture continuing, so nothing
    /// re-arms however the other modifiers move. Only lifting every trigger key ends it.
    func testAChordDoesNotReArmWhileTheModifierStaysDown() {
        tap([.control])
        _ = press([.control])
        _ = type([.control])
        XCTAssertEqual(press([.control, .shift]), .nothing, "adding ⇧ is still the same gesture")
        XCTAssertEqual(press([.control]), .nothing, "and so is taking it away again")
        _ = release()
        tap([.control])
        XCTAssertEqual(press([.control]), .arm)
    }

    /// Plain typing is not a chord and must not suppress anything, or a paragraph of prose
    /// would leave the next ⌘ press unable to ask for help.
    func testTypingWithoutModifiersSuppressesNothing() {
        _ = type([])
        tap([.command])
        XCTAssertEqual(press([.command]), .arm)
    }

    // MARK: - the ordinary path

    func testHoldingThenReleasing() {
        tap([.command])
        XCTAssertEqual(press([.command]), .arm)
        XCTAssertTrue(timer())
        XCTAssertTrue(m.firing)
        XCTAssertEqual(release(), .dismiss)
        XCTAssertFalse(m.firing)
    }

    func testReleasingBeforeTheThresholdShowsNothing() {
        tap([.command])
        XCTAssertEqual(press([.command]), .arm)
        XCTAssertEqual(release(), .nothing, "nothing was showing, so nothing is dismissed")
        XCTAssertFalse(timer(), "and the timer that is now in flight must not fire")
    }

    /// ⇧ cannot start a hold — it is down constantly while typing capitals — but it
    /// refines one that is already up.
    func testShiftRefinesButNeverStarts() {
        XCTAssertEqual(press([.shift]), .nothing)
        XCTAssertFalse(m.armed)

        tap([.command])
        _ = press([.command])
        timer()
        XCTAssertEqual(press([.command, .shift]), .refine)
        XCTAssertEqual(m.mods, [.command, .shift])
    }

    func testFnAloneCannotStartAHold() {
        XCTAssertEqual(press([.function]), .nothing)
    }

    /// A repeat of the same state is not a change, and repainting for it would be waste on
    /// the one path that has to stay instant.
    func testAnUnchangedFlagsEventDoesNothing() {
        tap([.command])
        _ = press([.command])
        timer()
        XCTAssertEqual(press([.command]), .nothing)
    }

    /// Pressing the other ⌘ leaves the mask identical — it is still just Command — so a
    /// mask-only comparison left the board lighting the first key while a second was
    /// plainly down.
    func testTheOtherSideOfTheSameModifierCountsAsAChange() {
        var left = Shortcut.Sides(); left.command = .left
        var both = Shortcut.Sides(); both.command = .both

        tap([.command], left)
        _ = press([.command], left)
        timer()
        XCTAssertEqual(press([.command], both), .refine)
        XCTAssertEqual(m.sides.command, .both)
    }

    /// Typing with no modifier down is not a chord, and must not lock out the next hold.
    func testPlainTypingDoesNotSuppress() {
        XCTAssertEqual(type([]), .nothing)
        tap([.command])
        XCTAssertEqual(press([.command]), .arm)
    }

    /// A chord typed while the panel is up takes it down.
    func testAChordWhileShowingDismisses() {
        tap([.command])
        _ = press([.command])
        timer()
        XCTAssertEqual(type([.command]), .dismiss)
        XCTAssertFalse(m.firing)
    }

    /// A tap disabled mid-hold loses whatever arrived during the gap, and that may be the
    /// release. Without a way to throw the hold away the panel stays up until some
    /// unrelated modifier is pressed.
    func testResetTakesDownAStrandedPanel() {
        tap([.command])
        _ = press([.command])
        timer()
        XCTAssertEqual(m.reset(), .dismiss)
        XCTAssertFalse(m.firing)
        XCTAssertEqual(m.mods, [])
        tap([.command])
        XCTAssertEqual(press([.command]), .arm, "and the next hold works normally")
    }

    /// State does not leak from one hold into the next.
    func testReleaseClearsEverything() {
        var left = Shortcut.Sides(); left.command = .left
        tap([.command, .option], left)
        _ = press([.command, .option], left)
        timer()
        _ = release()
        XCTAssertEqual(m.mods, [])
        XCTAssertEqual(m.sides, .unknown)
        XCTAssertFalse(m.armed)
        XCTAssertFalse(m.suppressed)
    }
}

/// The fn modifier's availability, which is a property of the keyboard in hand.
final class FunctionModifierMemoryTests: XCTestCase {
    private var trigger: Trigger!

    override func setUp() {
        super.setUp()
        trigger = Trigger()
        Clock.override = Date(timeIntervalSince1970: 1_800_000_000)
    }
    override func tearDown() { Clock.override = nil; super.tearDown() }

    func testUnseenMeansUnavailable() {
        XCTAssertFalse(trigger.sawFunctionModifier)
    }

    /// This used to be a one-way latch. On a laptop with a second keyboard attached that
    /// is wrong in the worst direction: press fn once on the built-in board and the panel
    /// advertises the whole macOS tiling block forever after, on a keyboard that cannot
    /// send fn at all. "Forever" for a menu-bar agent means weeks.
    func testItExpiresSoAnotherKeyboardDoesNotPoisonTheSession() {
        trigger.lastFunctionModifier = Clock.now()
        XCTAssertTrue(trigger.sawFunctionModifier)

        Clock.override = Clock.now().addingTimeInterval(trigger.functionModifierMemory - 1)
        XCTAssertTrue(trigger.sawFunctionModifier, "still the same keyboard")

        Clock.override = Clock.now().addingTimeInterval(2)
        XCTAssertFalse(trigger.sawFunctionModifier,
                       "long enough without it means the board in hand does not have one")
    }

    /// A keyboard that does have fn keeps it, because using it renews the memory.
    func testUsingFnKeepsItAvailable() {
        for _ in 0..<5 {
            trigger.lastFunctionModifier = Clock.now()
            Clock.override = Clock.now().addingTimeInterval(trigger.functionModifierMemory / 2)
            XCTAssertTrue(trigger.sawFunctionModifier)
        }
    }
}
