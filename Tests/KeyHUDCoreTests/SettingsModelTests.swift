import XCTest
@testable import KeyHUDCore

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
