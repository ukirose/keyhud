import XCTest
@testable import KeyHUDCore
import ServiceManagement

/// The part of the settings window that is not a view.
///
/// SwiftUI's own machinery is not worth testing — a `Toggle` bound to a property is the
/// framework's problem, and that it cannot drift out of alignment with its own hit region
/// is the reason the window is written this way. What is worth testing is everything on
/// either side of the binding: that a change reaches the store, and that reading the store
/// back does not count as a change.
final class SettingsModelTests: XCTestCase {
    private var stored = LearningStore.Settings()
    private var writes = 0

    private func makeModel() -> SettingsModel {
        SettingsModel(actions: AppActions(
            settings: { self.stored },
            updateSettings: { self.stored = $0; self.writes += 1 },
            themeName: { "" },
            weeklyCounts: { [] },
            trend: { "" },
            writeDigest: {},
            openDataFolder: {},
            hiddenKeyboard: { nil }))
    }

    func testAChangeReachesTheStore() {
        let model = makeModel()
        model.settings.themeSource = "phosphor"
        XCTAssertEqual(stored.themeSource, "phosphor")
        XCTAssertEqual(writes, 1)
    }

    /// Refreshing the window must not write.
    ///
    /// `settings` saves on `didSet`, which is what stops any one control from forgetting
    /// to — but `reload()` assigns to the very same property. Without the guard, opening
    /// the window writes the settings file, and every open of a window that changed nothing
    /// is an entry in the save queue and a rewrite of the store.
    func testReloadingDoesNotWriteBackWhatItJustRead() {
        let model = makeModel()
        stored.uiScale = 2.0
        model.reload()
        XCTAssertEqual(model.settings.uiScale, 2.0, "the window should show what was stored")
        XCTAssertEqual(writes, 0, "and reading it should not have written anything")
    }

    /// The window restyles itself from whichever palette is chosen, so this lookup is on
    /// the path of every redraw.
    func testTheModelResolvesItsOwnTheme() {
        let model = makeModel()
        model.settings.themeSource = "phosphor"
        XCTAssertEqual(model.theme.name, Theme.phosphor.name)
    }
}

/// The one part of a bar chart that can be wrong.
final class BarsTests: XCTestCase {
    func testBarsAreFractionsOfTheTallest() {
        XCTAssertEqual(Bars.heights([5, 10, 0]), [0.5, 1, 0])
    }

    /// A fresh install has a week of zeroes, and the obvious implementation divides by the
    /// maximum without checking it.
    func testAllZeroesDoesNotDivideByZero() {
        XCTAssertEqual(Bars.heights([0, 0, 0]), [0, 0, 0])
    }

    /// Equal counts are a flat row of full bars, not an empty chart. Normalising against
    /// the range rather than the maximum would draw nothing here, and "the same every week"
    /// is a real and readable answer.
    func testEqualCountsDrawFull() {
        XCTAssertEqual(Bars.heights([7, 7, 7]), [1, 1, 1])
    }

    func testNoWeeksAtAll() {
        XCTAssertEqual(Bars.heights([]), [])
    }
}

/// Starting at login — the setting that decides whether the app exists tomorrow.
final class LoginItemTests: XCTestCase {
    /// A stand-in for the system, so the suite never registers the test runner's own
    /// machine as launching KeyHUD at login. A test that changes the user's login items
    /// on its way to passing has cost more than it proved.
    private final class Fake: LoginItemService {
        var status: SMAppService.Status = .notRegistered
        var refuse: Error?
        func register() throws {
            if let refuse { throw refuse }
            status = .enabled
        }
        func unregister() throws {
            if let refuse { throw refuse }
            status = .notRegistered
        }
    }

    private var fake = Fake()
    override func setUp() { super.setUp(); fake = Fake(); LoginItem.service = fake }
    override func tearDown() { LoginItem.service = SystemLoginItem(); super.tearDown() }

    func testTurningItOnAndOff() {
        XCTAssertFalse(LoginItem.isEnabled)
        XCTAssertNil(LoginItem.setEnabled(true))
        XCTAssertTrue(LoginItem.isEnabled)
        XCTAssertNil(LoginItem.setEnabled(false))
        XCTAssertFalse(LoginItem.isEnabled)
    }

    /// The system can refuse — an unsigned build, a quarantined copy. The refusal has to
    /// reach the surface rather than being swallowed into a checkbox that snaps back.
    func testARefusalIsReported() {
        fake.refuse = NSError(domain: "test", code: 1)
        XCTAssertNotNil(LoginItem.setEnabled(true))
        XCTAssertFalse(LoginItem.isEnabled, "and the state still reflects reality")
    }

    /// The window shows what happened, not what was asked for.
    func testTheModelReadsTheStateBackFromTheSystem() {
        var stored = LearningStore.Settings()
        let model = SettingsModel(actions: AppActions(
            settings: { stored }, updateSettings: { stored = $0 }, themeName: { "" },
            weeklyCounts: { [] }, trend: { "" }, writeDigest: {}, openDataFolder: {},
            hiddenKeyboard: { nil }))

        model.setLaunchAtLogin(true)
        XCTAssertTrue(model.launchesAtLogin)
        XCTAssertNil(model.loginItemFailure)

        fake.refuse = NSError(domain: "test", code: 1)
        model.setLaunchAtLogin(false)
        XCTAssertTrue(model.launchesAtLogin, "the system refused, so it is still on")
        XCTAssertNotNil(model.loginItemFailure)
    }
}
