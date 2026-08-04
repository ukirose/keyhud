import XCTest
@testable import KeyHUDCore

/// The counting that a per-app rule will be built on.
///
/// Nothing is gated on these numbers yet — the threshold is meant to be read off a day of
/// real use rather than guessed — but the counting itself is what that reading will be
/// made from, so a miscount would corrupt the measurement before anyone looked at it.
final class SecureInputWatchTests: XCTestCase {
    private var hidden = false
    private var app: String? = "terminal"
    private lazy var watch = SecureInputWatch(isActive: { self.hidden },
                                              frontmost: { self.app })

    private func sample(_ times: Int = 1) { for _ in 0..<times { watch.sample() } }

    /// The shape a terminal makes: focused, and hidden every time anyone looks.
    func testConsecutiveHiddenSamplesAccumulate() {
        hidden = true
        sample(5)
        XCTAssertEqual(watch.run(for: "terminal"), 5)
    }

    /// The shape a password field makes: a run, and then the app goes back to normal.
    ///
    /// One visible sample is enough, and deliberately so — it is what lets a terminal whose
    /// setting has just been turned off stop being treated as a special case without the
    /// user restarting anything.
    func testOneVisibleSampleClearsTheRun() {
        hidden = true
        sample(20)
        hidden = false
        sample()
        XCTAssertEqual(watch.run(for: "terminal"), 0)
    }

    /// The run is a claim about the app, not about this visit to it.
    ///
    /// Switching to a browser for a moment and back must not restart the count, or an app
    /// used in short bursts could never reach any threshold however reliably it hides the
    /// keyboard.
    func testTheRunSurvivesSwitchingAwayAndBack() {
        hidden = true
        sample(3)
        app = "browser"
        hidden = false
        sample(10)
        app = "terminal"
        hidden = true
        sample(2)
        XCTAssertEqual(watch.run(for: "terminal"), 5)
        XCTAssertEqual(watch.run(for: "browser"), 0)
    }

    /// Only the frontmost app's entry moves.
    ///
    /// Secure input is a property of the whole session, so every app is "hidden" at once
    /// while it is on. Counting that against apps the user is not typing into would make
    /// every app look like a terminal — which is exactly the mistake this replaces.
    func testABackgroundAppDoesNotAccumulate() {
        hidden = true
        sample(4)
        app = "browser"
        sample(1)
        XCTAssertEqual(watch.run(for: "terminal"), 4)
        XCTAssertEqual(watch.run(for: "browser"), 1)
    }
}
