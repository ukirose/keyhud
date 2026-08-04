import Foundation

/// Decides whether a modifier is being *held* rather than *used*.
///
/// This lived inside the event-tap callback, which meant the only way to exercise it was
/// to press keys on a real keyboard and watch. Two bugs survived there for exactly that
/// reason, and an adversarial review found both in one pass while the test suite — which
/// covers layout, decoding and scoring — had nothing to say:
///
/// - the 250ms timer stayed keyed to the *first* key pressed, so rolling from ⌘ to ⌃ mid
///   chord fired the panel after 10ms of ⌃, defeating the one constant the design is
///   built around;
/// - "do not re-arm until every modifier is released" was enforced only for the same
///   physical key, so typing ⌘A and then resting a finger on ⌃ — with ⌘ still down —
///   armed a fresh hold and popped a panel mid-edit.
///
/// So the decision is a value type with no timers, no AppKit and no I/O. `Trigger` keeps
/// the tap, the clock and the callbacks; everything that can be wrong about *when* a panel
/// should appear is here, where a test can drive it one event at a time.
struct HoldMachine {
    /// What arrived.
    enum Event: Equatable {
        /// A modifier went down or up. `mods`/`sides` are the whole state afterwards, not
        /// a delta — that is what the event carries.
        case modifiers(Shortcut.Mods, Shortcut.Sides)
        /// A non-modifier key went down.
        case key(Shortcut.Mods)
    }

    /// What the owner should do about it.
    enum Action: Equatable {
        case nothing
        /// Start the hold timer over. Always start it over: an armed timer that outlives
        /// the key it was armed for is the first bug above.
        case arm
        /// The panel is up and what is held changed.
        case refine
        /// Take the panel down.
        case dismiss
    }

    /// Everything currently held, and which side of the board each came from.
    private(set) var mods: Shortcut.Mods = []
    private(set) var sides: Shortcut.Sides = .unknown
    /// True between `hold()` and the next dismissal.
    private(set) var firing = false
    private(set) var armed = false
    /// Latched when a chord is typed and cleared only when every trigger modifier is up.
    ///
    /// A plain "cancel" is not enough: it clears the armed key, and the next modifier
    /// press then looks like the start of a fresh hold even though the user never let go.
    private(set) var suppressed = false
    /// Bumped on every `.arm`, so a timer can tell whether it is still the current one.
    private(set) var generation = 0

    /// When the press that is happening now began, so that letting go can be told from
    /// holding on.
    private var pressBegan = -Double.infinity
    /// The last tap: when it ended and what was held for it.
    private var tappedAt = -Double.infinity
    private var tappedMods: Shortcut.Mods = []

    /// A press this short, with nothing typed during it, is a tap.
    ///
    /// Measured on this machine, elsewhere in this project: a physical tap of ⌘ lasts 46ms
    /// with Karabiner's rules active and 133ms without them. This clears the slower of
    /// those by about 2.6x, which is the same margin the 250ms hold threshold was given.
    static let tapMaxDuration: TimeInterval = 0.35

    /// How long a tap stays valid as the first half of the gesture.
    ///
    /// Not measured on anyone — the conventional feel of a double click, chosen as a
    /// starting point. The system's own double-click setting was considered and rejected:
    /// `com.apple.mouse.doubleClickThreshold` reads as `5` here, which is a slider notch
    /// rather than a duration, and a number whose units are unknown is worse than an
    /// admitted guess.
    static let doubleTapWindow: TimeInterval = 0.5

    /// There is deliberately no cooldown after a chord.
    ///
    /// There was one, of a second, and it is why using a shortcut and then immediately
    /// reaching for the panel to find the next one did nothing. It existed to protect the
    /// score rather than the display: a panel that flashed between chords marked everything
    /// it listed as looked-up, which held whole layers at zero. That was a real, measured
    /// harm, but the defence was applied at the wrong layer — the display was degraded to
    /// keep a number honest.
    ///
    /// The number is now kept honest where it lives: `AppDelegate.readTime` withholds the
    /// consultation until the panel has been up long enough to have been read, so a flash
    /// records nothing and needs no suppressing. which-key, the most-used implementation of
    /// this same interaction, works this way for the simpler reason that it has no score to
    /// protect: a 200ms delay before the popup, and nothing at all afterwards.
    ///
    /// What remains is `suppressed`, which is a different claim — the modifier never came
    /// up, so this is still the same gesture rather than a new request.
    mutating func step(_ event: Event, at now: TimeInterval) -> Action {
        switch event {
        case .key(let held):
            let action = stop()
            // Only a chord suppresses. A bare keystroke with no modifier down is just
            // typing, and the next ⌘ press after it is a legitimate hold.
            if !held.intersection(.triggers).isEmpty { suppressed = true }
            return action

        case .modifiers(let newMods, let newSides):
            guard !newMods.intersection(.triggers).isEmpty else {
                // Every trigger modifier is up: this is the release, whatever came before.
                // Whether it was a *tap* is decided here, while what was held is still
                // known — `stop()` is about to clear it.
                //
                // Nothing checks for a chord during the press, and nothing needs to: a
                // chord runs `stop()` too, so by the time the release arrives `mods` is
                // already empty and the tap it records matches no later press. A field
                // was added for it, and deliberately breaking that field changed no
                // outcome at all — which is how it was found to be doing nothing.
                let wasTap = now - pressBegan <= Self.tapMaxDuration
                tappedAt = wasTap ? now : -.infinity
                tappedMods = wasTap ? mods : []
                suppressed = false
                return stop()
            }
            // A press with nothing already down starts a new one; a change of which
            // modifiers are held does not.
            if mods.intersection(.triggers).isEmpty { pressBegan = now }
            let changed = newMods != mods || newSides != sides
            mods = newMods
            sides = newSides

            if firing { return changed ? .refine : .nothing }
            guard !suppressed else { return .nothing }
            // The gesture is tap, then press and hold — the same modifier both times.
            //
            // A bare hold used to be enough, and it collided with the two things a
            // modifier is most often held for. Measured over 831 real chords on this
            // machine: 35% of every panel ever shown lasted under 0.6 seconds, killed by
            // the chord the user was reaching for all along — ⌃→ and ⌃← to change Spaces,
            // 44 times between them, and ⌘⇥ to change application. The panel was not being
            // consulted, it was being got out of the way.
            //
            // It is the same failure the predecessors in this space hit and then designed
            // around: CheatSheet kept the bare hold, made the delay adjustable, and is
            // still described as popping up during ⌘⇥; KeyClu asks for two taps and a
            // hold; ShowMeYourHotKeys asks for three taps. Nobody holds ⌘ twice by
            // accident on the way to ⌘⇥.
            guard now - tappedAt <= Self.doubleTapWindow,
                  !tappedMods.intersection(newMods).isEmpty else { return .nothing }
            guard changed || !armed else { return .nothing }
            armed = true
            generation += 1
            return .arm
        }
    }

    /// The timer fired. Returns whether the panel should be shown — false when the arming
    /// it belonged to has already been superseded or cancelled.
    mutating func hold(generation: Int) -> Bool {
        guard armed, generation == self.generation else { return false }
        firing = true
        return true
    }

    /// Forget everything, as if the keyboard had gone quiet. Used when the event stream
    /// itself is interrupted — a tap disabled mid-hold loses the release event, and
    /// without this the panel stays up until some unrelated modifier is pressed.
    mutating func reset() -> Action {
        suppressed = false
        tappedAt = -.infinity
        tappedMods = []
        return stop()
    }

    private mutating func stop() -> Action {
        let wasFiring = firing
        firing = false
        armed = false
        generation += 1
        mods = []
        sides = .unknown
        return wasFiring ? .dismiss : .nothing
    }
}

extension Shortcut.Mods {
    /// The modifiers a hold can start with.
    ///
    /// ⇧ is excluded on purpose: it is held constantly while typing capitals, and no
    /// shortcut anywhere is ⇧ plus a key alone, so a panel for it would fire dozens of
    /// times a day with nothing to show. It can still *refine* a hold that is already up.
    ///
    /// fn is excluded because this keyboard cannot send it — measured, five presses, zero
    /// events. It is resolved in the HHKB's firmware and the host is never told.
    static let triggers: Shortcut.Mods = [.command, .control, .option]
}
