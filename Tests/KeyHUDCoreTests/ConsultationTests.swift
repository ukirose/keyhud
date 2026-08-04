import XCTest
@testable import KeyHUDCore

/// When a panel counts as having been looked at.
///
/// This is the rule that lets the display have no cooldown. The panel used to refuse to
/// appear for a second after any chord, purely so that a flash could not be mistaken for a
/// consultation — and the price was that using one shortcut and immediately reaching for
/// the panel to find the next one did nothing. Moving the rule here is only an improvement
/// if the rule is actually enforced, and when it first moved, setting `readTime` to zero
/// passed all 164 tests. That is what this file exists to prevent.
final class ConsultationTests: XCTestCase {
    private var dir: URL!
    private var usage: UsageLog!

    private let app = "com.apple.TextEdit"
    private let path = ["編集", "取り消す"]
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("keyhud-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Clock.override = start
        usage = UsageLog(learning: LearningStore(directory: dir))
    }

    override func tearDown() {
        Clock.override = nil
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    private func at(_ seconds: TimeInterval) { Clock.override = start.addingTimeInterval(seconds) }
    private func show() { usage.notePanelShown(app: app, paths: [path]) }
    private func assisted() -> Bool { usage.wasAssisted(app: app, path: path) }

    /// The case the whole rule is for. A panel that flashed between two chords used to mark
    /// everything it listed as looked-up, so the next press — made from memory, which is the
    /// only thing that earns anything here — scored as assisted. Whole layers sat at zero.
    func testAPanelSeenForAnInstantIsNotAConsultation() {
        show()
        at(0.1)
        XCTAssertFalse(assisted())
    }

    /// And the other side, without which the first is satisfied by never crediting anything.
    func testAPanelReadAndThenActedOnIsAConsultation() {
        show()
        at(2)
        XCTAssertTrue(assisted())
    }

    /// Time alone must not turn a glance into a consultation.
    ///
    /// The credit is not decided at the moment of the chord — `creditChordUse` waits 0.4s
    /// for the Accessibility layer to confirm or withdraw it — so "how long ago did the
    /// panel appear" and "how long was the panel up" are different questions, and only the
    /// second one is the one being asked. A panel shown for a tenth of a second does not
    /// become a lesson because five seconds then passed.
    func testAPanelDismissedEarlyStaysAGlanceHowLongAgoItWas() {
        show()
        at(0.1)
        usage.notePanelHidden()
        at(5)
        XCTAssertFalse(assisted())
    }

    /// Symmetrically: a panel that was read and then dismissed is still a consultation.
    func testAPanelReadAndThenDismissedIsStillAConsultation() {
        show()
        at(2)
        usage.notePanelHidden()
        at(3)
        XCTAssertTrue(assisted())
    }

    /// The existing bound at the far end, kept honest. A panel read ten seconds ago is no
    /// longer why you pressed anything.
    func testAConsultationExpires() {
        show()
        at(2)
        usage.notePanelHidden()
        at(11)
        XCTAssertFalse(assisted())
    }

    /// A consultation belongs to the app it was shown for. A single global timestamp used
    /// to credit it to whatever was pressed next, anywhere.
    func testAnotherAppsPressIsNotAssisted() {
        show()
        at(2)
        XCTAssertFalse(usage.wasAssisted(app: "com.google.Chrome", path: path))
    }
}
