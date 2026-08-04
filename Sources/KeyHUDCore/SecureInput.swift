import Cocoa
import Carbon

/// Whether macOS is currently hiding keystrokes from event taps.
///
/// An application turns this on to keep a password out of reach of anything watching the
/// keyboard; a terminal turns it on whenever it believes one is being typed, and Ghostty
/// offers it as a permanent setting.
///
/// **What it blocks, measured rather than read.** TN2150 says only that "keyboard events
/// cannot be intercepted by a keyboard intercept process" and never distinguishes event
/// types, so the tap was instrumented to log its own type alongside this flag, both read
/// in the same statement. Over one session, with secure input on: 13 `flagsChanged` and
/// **0** `keyDown`. Off: 47 and 163. So the split is
///
/// - `flagsChanged` arrives — modifiers are not secret, and the panel does appear;
/// - `keyDown` does not — and every keystroke-driven behaviour dies with it.
///
/// **It is a property of the session, not of an app.** Over 21 hours of ordinary use the
/// tap saw 534 chords while this was off and 0 while it was on — none of them from the
/// terminal that had turned it on, and none from any other app either. It went on and off
/// in windows of 2 to 106 seconds, several times an hour.
///
/// That measurement retired the first attempt at handling this, which refused to raise the
/// panel at all while the flag was set. Because the flag is session-wide, a password field
/// in one app silently disabled the panel in every app, which from the outside reads as
/// the tool being broken rather than as a deliberate limitation. And it bought nothing:
/// the keystrokes were unreadable either way, so suppression removed the help without
/// improving a single score.
///
/// What actually breaks is narrower. Dismissing the panel on the first chord,
/// `HoldMachine.suppressed` and the recall-versus-lookup score are all built on
/// seeing keys, so under secure input a held modifier leaves the panel up with nothing
/// able to take it down. That one missing signal is stood in for directly — see
/// `Trigger.scheduleBlindDismissal`.
///
/// One recording path survives, because it never used the tap: a shortcut that also exists
/// as a menu item is still credited through `kAXMenuItemSelected`. In a terminal that
/// covers the ⌘ layer and not the ⌃ layer, whose bindings are control codes with no menu
/// item behind them.
///
/// From the outside a frozen score is indistinguishable from being broken, and it cost
/// several rounds of investigation before the cause was found. The state is one call away
/// and needs no permission, so there is no excuse for the app to stay silent about it; the
/// report goes on the menu bar, which does not depend on the tap.
///
/// Not something to work around. Reading keystrokes the system has deliberately hidden is
/// the one thing this feature exists to prevent.
enum SecureInput {
    static var isActive: Bool { IsSecureEventInputEnabled() }
}

/// Which app the hidden keyboard belongs to, so the panel's absence can be explained.
///
/// The flag itself belongs to the session, and for a while that looked like a reason not to
/// act on it: a password field in one app would take the panel away in all of them. The
/// platform says otherwise. TN2150 requires an app to disable secure input "when the process
/// detects that it is losing keyboard focus", and Ghostty's implementation does exactly that
/// — `onDidResignActive` calls `DisableSecureEventInput()` unconditionally, even with its
/// always-on setting enabled. So the app in front is the app doing the hiding, and since a
/// hold only ever happens in the app in front, gating on the session flag was already per
/// app. Measured here over ten minutes and eighteen app switches: `hidden=true` in the
/// terminal and nowhere else, never once in the browser, the editor or Notes.
///
/// What this exists for is therefore not the decision — `Trigger` reads the flag directly —
/// but the account of it. A panel that silently stops appearing is indistinguishable from a
/// broken tool, which is how the first attempt at this was experienced. Naming the app is
/// what makes it legible, and it is what the mature tools with this same problem do:
/// Keyboard Maestro detects and reports and states plainly that nothing can work around it;
/// Logitech's answer to the same symptom is to help you find the app and close it.
///
/// The run of consecutive hidden samples is kept because it separates the two shapes this
/// takes. A terminal is hidden every time anyone looks, for as long as it has focus. A
/// password field is hidden briefly and then is not. That distinction is what lets the
/// report say "this app always hides the keyboard" rather than "something happened once".
///
/// Known limitation, and it is the platform's rather than this code's: an app that enables
/// secure input while in the *background* is misattributed to whatever is in front — the
/// same defect that makes `kCGSSessionSecureInputPID` unreliable (rdar://48953777), and the
/// same one Keyboard Maestro documents. In that state every app looks hidden, which is
/// precisely when a legible report matters most.
final class SecureInputWatch {
    private let isActive: () -> Bool
    private let frontmost: () -> String?

    /// Consecutive samples, taken while that app was frontmost, in which the keyboard was
    /// hidden. Only the frontmost app's entry moves.
    private var runs: [String: Int] = [:]
    private var last: (app: String, hidden: Bool)?
    private var timer: Timer?

    /// The app whose keyboard was hidden at the most recent sample, if any.
    ///
    /// Held here rather than resolved when the menu opens, because opening a status menu can
    /// change which app is frontmost — the answer would then describe the wrong moment.
    private(set) var hiddenApp: String?

    init(isActive: @escaping () -> Bool = { SecureInput.isActive },
         frontmost: @escaping () -> String? = {
             NSWorkspace.shared.frontmostApplication.flatMap { $0.bundleIdentifier ?? $0.localizedName }
         }) {
        self.isActive = isActive
        self.frontmost = frontmost
    }

    /// Polled because macOS publishes no notification for this, and an app can claim the
    /// keyboard the moment a password field appears. The call is one boolean read.
    func start(interval: TimeInterval = 2) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) {
            [weak self] _ in self?.sample()
        }
    }

    /// One observation. Separate from the timer so a test can drive it a sample at a time,
    /// rather than by waiting out real seconds.
    func sample() {
        let hidden = isActive()
        guard let app = frontmost() else { return }
        if hidden { runs[app, default: 0] += 1 } else { runs[app] = 0 }
        hiddenApp = hidden ? app : nil

        // Only at a boundary. Every sample would be 1,800 lines an hour, and the shape being
        // recorded is the length of each run rather than the individual samples. The app
        // being left is named with the run it reached.
        guard last?.app != app || last?.hidden != hidden else { return }
        let leaving = last.map { "   (left \($0.app) at run \(runs[$0.app] ?? 0))" } ?? ""
        debugLog("secure  \(app)  hidden=\(hidden)  run=\(runs[app] ?? 0)\(leaving)")
        last = (app, hidden)
    }

    /// How many consecutive hidden samples this app has to its name.
    func run(for app: String) -> Int { runs[app] ?? 0 }

    /// Whether the hidden app hides the keyboard as a rule rather than for a moment.
    ///
    /// Separates a terminal, which is hidden for every sample it has focus for, from a
    /// password field, which is hidden for a few and then is not. Only the wording of the
    /// report depends on it; the panel is withheld either way, because either way the keys
    /// cannot be read.
    var hiddenAppAlwaysHides: Bool {
        guard let hiddenApp else { return false }
        return run(for: hiddenApp) >= 3
    }
}
