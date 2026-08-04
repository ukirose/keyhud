import Cocoa

/// Everything the interface is allowed to ask of the rest of the app.
///
/// A struct of closures rather than a reference to `AppDelegate`, so that adding an entry
/// to the menu or a control to the settings window does not add a dependency on the object
/// that owns the event tap, the scrape cache and the learning store. It also makes both of
/// them drivable from a test without an application being alive at all.
///
/// This lived inside `StatusMenu` while the menu was the only interface. It is now shared
/// with `SettingsWindow`, and belongs to neither.
struct AppActions {
    var settings: () -> LearningStore.Settings
    var updateSettings: (LearningStore.Settings) -> Void
    var themeName: () -> String
    var weeklyCounts: () -> [(label: String, count: Int)]
    var trend: () -> String
    var writeDigest: () -> Void
    var openDataFolder: () -> Void
    /// The app whose keyboard macOS is hiding, and whether it does so as a rule. Asked
    /// rather than worked out at the point of display: the answer is sampled at a moment
    /// the interface is not present for, because opening a status menu or a window can
    /// change which app is frontmost.
    var hiddenKeyboard: () -> (app: String, always: Bool)?
}

/// The heights of a small bar chart, as fractions of its tallest bar.
///
/// A free function with no view attached because it is the one part of a chart that can be
/// wrong: an empty week divides by zero, and a week where every count is equal should draw
/// as a flat row of full bars rather than as nothing.
enum Bars {
    static func heights(_ counts: [Int]) -> [Double] {
        guard let tallest = counts.max(), tallest > 0 else { return counts.map { _ in 0 } }
        return counts.map { Double($0) / Double(tallest) }
    }
}
