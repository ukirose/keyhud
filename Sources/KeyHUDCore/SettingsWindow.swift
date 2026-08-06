import Cocoa
import SwiftUI

/// The settings and statistics window.
///
/// These were menu items. A menu is a list of commands, and three of the things in there
/// were not commands: a set of exclusive choices, four toggles, and a small table of
/// numbers rendered as greyed-out rows. The theme picker was the clearest case — it had
/// grown to hundreds of entries bucketed by initial letter, which is a scroll rather than
/// a choice, and it asked you to pick a colour without showing you one.
///
/// **Why this one is SwiftUI when the panel is not.** The panel is a picture: its geometry
/// is already a framework-independent value type (`PanelLayout`), and the AppKit left in it
/// is a thirty-line `draw`. Moving that would be churn. This window is the opposite — it is
/// almost entirely controls, and hand-drawing controls means computing each one's rectangle
/// twice, once to draw it and once to decide what a click hit. Those two copies drift, and
/// when they do the result is a button you can see and cannot press, which no test written
/// after the fact will catch. A SwiftUI `Toggle` is its own hit region. The rule the
/// codebase now follows is: if it takes input, SwiftUI; if it is a picture, whatever draws
/// it best.
///
/// The window itself is still AppKit, and would be either way: this is an `LSUIElement`
/// agent with no Dock icon, so it has to be created, centred and activated by hand.
///
/// Not annotated `@MainActor`, although everything in it runs there. Nothing else in this
/// codebase is, so marking only this would put an isolation boundary between it and the
/// delegate that owns it while leaving the same boundary absent everywhere else — a rule
/// that holds in one place is worse than no rule.
final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let actions: AppActions
    private let model: SettingsModel

    init(actions: AppActions) {
        self.actions = actions
        self.model = SettingsModel(actions: actions)
        super.init()
    }

    /// Built on first use rather than at launch. A menu-bar agent is normally run for weeks
    /// without this ever being opened, and a window that is never shown should not cost a
    /// view hierarchy.
    func show() {
        model.reload()
        // Becomes an ordinary application for as long as this window is up.
        //
        // The app ships as `LSUIElement`, which is right for something that lives in the
        // menu bar and owns no windows — but it was still `.accessory` while showing one,
        // and macOS treats a window belonging to a non-application differently. It gets no
        // Dock icon to click back to, no minimise button, no menu bar of its own, and it
        // does not take its turn in the ordering with everything else: clicking another
        // app leaves it sitting on top, because there is no application there to deactivate.
        //
        // Switching to `.regular` for the lifetime of the window buys all of that back, and
        // `windowWillClose` gives it up again, so the Dock is only occupied while there is
        // something to click on.
        NSApp.setActivationPolicy(.regular)
        if NSApp.mainMenu == nil { NSApp.mainMenu = Self.makeMainMenu() }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 470, height: 840),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable,
                                         .fullSizeContentView],
                             backing: .buffered, defer: false)
            // No title text. The content has its own heading, and with a transparent
            // titlebar the two sat one above the other saying the same word twice.
            w.title = ""
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false          // reopening a released window crashes
            w.delegate = self
            w.contentView = NSHostingView(rootView: SettingsView(model: model))
            w.center()
            window = w
        }
        // An agent is never the active application, so ordering the window front is not
        // enough on its own — without this it appears behind whatever the user was in.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Back to a menu-bar agent when the window goes away.
    ///
    /// Not on deactivate — the window is allowed to sit behind another app, which is the
    /// whole point of the policy change. Only closing it means there is nothing left to
    /// click a Dock icon for.
    func windowWillClose(_ notification: Notification) {
        let ok = NSApp.setActivationPolicy(.accessory)
        debugLog("settings closed: setActivationPolicy -> \(ok), policy now \(NSApp.activationPolicy().rawValue)")
    }

    /// The smallest menu bar that behaves like one.
    ///
    /// A `.regular` application has a menu bar whether or not it supplies one, and an empty
    /// menu bar is worse than no Dock icon was: ⌘W does not close, ⌘Q does not quit, and
    /// the app appears to have no commands at all. Two menus is what this window actually
    /// has to offer.
    private static func makeMainMenu() -> NSMenu {
        let bar = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "KeyHUD を隠す", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "KeyHUD を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        bar.addItem(appItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "ウインドウ")
        windowMenu.addItem(withTitle: "閉じる", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "しまう", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        bar.addItem(windowItem)

        return bar
    }
}

/// What the window binds to.
///
/// The settings are a value type held in the learning store, so the window keeps its own
/// copy and writes it back on every change. `didSet` rather than explicit save calls at
/// each control: a control that forgets to save is indistinguishable from one that does
/// not work, and there is no reason for five controls to each remember.
final class SettingsModel: ObservableObject {
    @Published var settings: LearningStore.Settings {
        didSet {
            guard !reloading else { return }
            actions.updateSettings(settings)
        }
    }
    @Published private(set) var weekly: [(label: String, count: Int)] = []
    @Published private(set) var trend = ""
    @Published private(set) var hidden: (app: String, always: Bool)?
    /// Read when the window opens rather than on every redraw: `Theme.catalogue` touches
    /// the filesystem, and a SwiftUI body runs whenever anything at all changes.
    @Published private(set) var themes: [(id: String, theme: Theme)] = Theme.builtIn
    @Published private(set) var launchesAtLogin = false
    /// Shown when the system refuses. A checkbox that snaps back with no explanation is
    /// the worst of both — it looks broken and teaches nothing.
    @Published private(set) var loginItemFailure: String?

    private let actions: AppActions
    /// Set while `reload` overwrites `settings`, so refreshing the window does not write
    /// what it just read straight back to disk.
    private var reloading = false

    init(actions: AppActions) {
        self.actions = actions
        self.settings = actions.settings()
    }

    func reload() {
        reloading = true
        settings = actions.settings()
        reloading = false
        weekly = actions.weeklyCounts()
        trend = actions.trend()
        hidden = actions.hiddenKeyboard()
        themes = Theme.catalogue
        launchesAtLogin = LoginItem.isEnabled
    }

    func setLaunchAtLogin(_ on: Bool) {
        if let error = LoginItem.setEnabled(on) {
            loginItemFailure = "登録できませんでした: \(error.localizedDescription)"
        } else {
            loginItemFailure = nil
        }
        // Read back rather than assume. The system is the authority on whether this took,
        // and a checkbox that shows what was asked for instead of what happened is a
        // checkbox that lies the one time it matters.
        launchesAtLogin = LoginItem.isEnabled
    }

    var theme: Theme { Theme.load(source: settings.themeSource) }
    func writeDigest() { actions.writeDigest() }
    func openDataFolder() { actions.openDataFolder() }

    /// Creates the folder if it is not there, because a button that opens nothing is worse
    /// than no button — the user cannot tell "empty" from "broken".
    func openThemeFolder() {
        try? FileManager.default.createDirectory(at: ThemeFile.directory,
                                                 withIntermediateDirectories: true)
        ThemeFile.installSampleIfFolderIsNew()
        NSWorkspace.shared.open(ThemeFile.directory)
    }

    /// Bundle identifiers are what the sampler keys on because they are stable. They are
    /// not what anyone should be shown.
    func displayName(of bundleID: String) -> String {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first?.localizedName ?? bundleID
    }
}

// MARK: - the view

private struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    private var t: Theme { model.theme }
    private var radius: CGFloat { t.retro ? 0 : 6 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if let hidden = model.hidden { warning(hidden) }
                startup
                display
                themes
                toggles
                statistics
                buttons
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: t.background))
        // Segmented pickers and checkboxes draw themselves in the system accent, which is
        // whatever colour the user has set in System Settings and has nothing to do with
        // the palette they just chose here. Against Platinum's beige the default blue was
        // the only modern thing on screen. base0D is the slot base16 assigns to exactly
        // this — the "in progress / selected" colour — so every palette already has an
        // answer for it.
        .tint(Color(nsColor: t.learning))
        .animation(nil, value: model.settings.themeSource)
    }

    private var face: Font {
        t.fontFamily.map { Font.custom($0, size: 13) } ?? .system(size: 13)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("KeyHUD").font(t.fontFamily.map { Font.custom($0, size: 22) } ?? .system(size: 22))
                .foregroundStyle(Color(nsColor: t.text))
            Text("⌘ / ⌃ / ⌥ を 2 回叩いて、2 回目を押したままにする")
                .font(face).foregroundStyle(Color(nsColor: t.secondary))
        }
    }

    private func warning(_ hidden: (app: String, always: Bool)) -> some View {
        section("状態") {
            Text("⚠︎ \(model.displayName(of: hidden.app)) では使えません")
                .font(face).foregroundStyle(Color(nsColor: t.slot("base08", .systemRed)))
            Text(hidden.always
                 ? "このアプリが Secure Input で打鍵を隠しています"
                 : "パスワード入力中は打鍵が隠されます")
                .font(face).foregroundStyle(Color(nsColor: t.secondary))
        }
    }

    private var display: some View {
        section("表示") {
            Picker("", selection: $model.settings.layoutMode) {
                Text("リスト").tag("list")
                Text("キーマップ").tag("keymap")
            }
            .pickerStyle(.segmented).labelsHidden()

            Picker("", selection: $model.settings.uiScale) {
                Text("小").tag(1.0)
                Text("中").tag(1.3)
                Text("大").tag(1.6)
                Text("特大").tag(2.0)
            }
            .pickerStyle(.segmented).labelsHidden()
        }
    }

    /// The reason this window exists. A menu can name a palette; only this can show one.
    private var themes: some View {
        section("配色") {
            VStack(spacing: 6) {
                ForEach(model.themes, id: \.id) { entry in
                    swatch(entry)
                }
            }
            // The five that ship are a starting point, not the offer. Everything else is a
            // base16 file in a folder, which is why the folder needs a door.
            Button("テーマフォルダを開く（base16 形式の .yaml）") { model.openThemeFolder() }
                .font(face)
        }
    }

    private func swatch(_ entry: (id: String, theme: Theme)) -> some View {
        let chosen = model.settings.themeSource == entry.id
        return Button {
            model.settings.themeSource = entry.id
        } label: {
            HStack(spacing: 10) {
                // The palette drawn in its own colours, which is the whole point: the
                // background it will use, then the six stripes the progress meter spends.
                HStack(spacing: 0) {
                    ForEach(Array(entry.theme.rainbow.enumerated()), id: \.offset) { _, c in
                        Rectangle().fill(Color(nsColor: c)).frame(width: 9, height: 18)
                    }
                }
                .background(Color(nsColor: entry.theme.background))
                .overlay(Rectangle().stroke(Color(nsColor: entry.theme.dim), lineWidth: 1))

                Text(entry.theme.name).font(face)
                    .foregroundStyle(Color(nsColor: entry.theme.text))
                Spacer()
                if chosen { Text("✓").font(face).foregroundStyle(Color(nsColor: entry.theme.text)) }
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color(nsColor: entry.theme.background))
            .overlay(RoundedRectangle(cornerRadius: radius)
                .stroke(Color(nsColor: chosen ? entry.theme.text : entry.theme.dim),
                        lineWidth: chosen ? 2 : 1))
            .clipShape(RoundedRectangle(cornerRadius: radius))
        }
        .buttonStyle(.plain)
    }

    /// Separate from the display toggles because it is not a display toggle: it is the
    /// only setting here that changes whether the app exists tomorrow.
    private var startup: some View {
        section("起動") {
            Toggle("ログイン時に自動で起動", isOn: Binding(
                get: { model.launchesAtLogin },
                set: { model.setLaunchAtLogin($0) }))
            if let failure = model.loginItemFailure {
                Text(failure).font(face)
                    .foregroundStyle(Color(nsColor: t.slot("base08", .systemRed)))
            }
        }
        .font(face).foregroundStyle(Color(nsColor: t.text)).toggleStyle(.checkbox)
    }

    private var toggles: some View {
        section("表示設定") {
            Toggle("アプリ別進捗をヘッダーに表示", isOn: $model.settings.perAppProgress)
            Toggle("参照回数の推移を表示", isOn: $model.settings.inverseKPI)
            Toggle("週次ダイジェストを自動生成", isOn: $model.settings.weeklyDigest)
            Toggle("習得済みを完全に隠す", isOn: $model.settings.hideMastered)
        }
        .font(face).foregroundStyle(Color(nsColor: t.text)).toggleStyle(.checkbox)
    }

    private var statistics: some View {
        section("パネル参照回数（減るほど良い）") {
            if model.weekly.isEmpty {
                Text("まだデータがありません").font(face)
                    .foregroundStyle(Color(nsColor: t.secondary))
            } else {
                let heights = Bars.heights(model.weekly.map(\.count))
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(Array(model.weekly.enumerated()), id: \.offset) { i, week in
                        VStack(spacing: 4) {
                            Text("\(week.count)").font(face)
                                .foregroundStyle(Color(nsColor: t.secondary))
                            // One colour for every bar. The first version spent the six
                            // rainbow stripes along the week axis, which put a category
                            // error on screen: those stripes mean "how far along" and are
                            // used that way by the progress meter and every row gauge. A
                            // week number is not a position on that scale, and this figure
                            // does not even run the same direction — fewer is better here.
                            Rectangle().fill(Color(nsColor: t.learning))
                                .frame(height: max(2, 54 * heights[i]))
                            Text(week.label).font(face.monospacedDigit())
                                .foregroundStyle(Color(nsColor: t.dim))
                        }
                    }
                }
                if !model.trend.isEmpty {
                    Text(model.trend).font(face).foregroundStyle(Color(nsColor: t.secondary))
                }
            }
        }
    }

    private var buttons: some View {
        HStack {
            Button("今週のダイジェストを書き出す") { model.writeDigest() }
            Button("データフォルダを開く") { model.openDataFolder() }
        }
        .font(face)
    }

    /// A titled block, drawn in the idiom of whichever palette is selected — square and
    /// outlined for the old ones, rounded for the modern ones. Nothing about SwiftUI
    /// insists on rounded corners; that was the worry and it was unfounded.
    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(face).foregroundStyle(Color(nsColor: t.secondary))
            VStack(alignment: .leading, spacing: 8) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color(nsColor: t.surface))
                .overlay(RoundedRectangle(cornerRadius: radius)
                    .stroke(Color(nsColor: t.dim), lineWidth: t.retro ? 1 : 0))
                .clipShape(RoundedRectangle(cornerRadius: radius))
        }
    }
}

private extension Theme {
    /// Reaching a raw slot from the view. The semantic accessors cover what the panel
    /// draws; the warning colour is only wanted here.
    func slot(_ key: String, _ fallback: NSColor) -> NSColor { slots[key] ?? fallback }
}
