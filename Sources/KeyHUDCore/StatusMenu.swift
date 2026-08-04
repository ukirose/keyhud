import Cocoa

/// The menu-bar item and everything under it.
///
/// This was ~140 lines inside AppDelegate, which also owned permissions, the trigger, the
/// scrape cache and the preview exporter. Menu construction has nothing to do with any of
/// those; separating it leaves the delegate as wiring, and lets the menu be changed
/// without touching the code that decides when a panel appears.
///
/// It talks to the rest of the app through `Actions` rather than by reaching into it, so
/// adding an entry does not mean adding a dependency.
final class StatusMenu: NSObject, NSMenuDelegate {

    private var item: NSStatusItem?
    private let actions: AppActions
    private let openSettings: () -> Void

    init(actions: AppActions, openSettings: @escaping () -> Void) {
        self.actions = actions
        self.openSettings = openSettings
        super.init()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.item = item
        showSecureInputState()
        // Polled rather than observed: macOS publishes no notification for this, and a
        // terminal can turn it on mid-session the moment a password prompt appears. Two
        // seconds is far below the time it takes to wonder why nothing is happening, and
        // the call is a single boolean read.
        secureInputWatch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) {
            [weak self] _ in self?.showSecureInputState()
        }
    }

    private var secureInputWatch: Timer?
    private var lastHidden: String??

    /// The menu bar carries this because nothing else can. The panel is the thing that has
    /// gone missing, so it cannot be the place that says why — and a tool that silently
    /// stops appearing is indistinguishable from a broken one, which is exactly how the
    /// first version of this was experienced.
    private func showSecureInputState() {
        let hidden = actions.hiddenKeyboard()?.app
        // Double optional on purpose: the state has three values here, and the one that
        // matters is "not looked at yet". Collapsing it meant the very first sample, which
        // is almost always "not hidden", counted as no change and left the title unset.
        guard lastHidden == nil || lastHidden! != hidden else { return }
        lastHidden = .some(hidden)
        debugLog("keyboard hidden in: \(hidden ?? "nothing")")
        guard let button = item?.button else { return }
        // Set explicitly rather than left to the menu bar's default. ⌘ is a wide, open
        // glyph with a lot of enclosed white, and at the text size it sat noticeably
        // smaller than the symbol icons on either side of it — the one icon in the row
        // that looked like it was apologising.
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 16, weight: .regular),
            // Nudged down to sit on the same optical line as its neighbours; a larger
            // glyph in a fixed-height bar rides high without it.
            .baselineOffset: -1,
        ]
        if hidden != nil {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attributes[.strikethroughColor] = NSColor.systemRed
        }
        button.attributedTitle = NSAttributedString(string: "⌘", attributes: attributes)
        button.toolTip = hidden.map { "\(name(of: $0)) では macOS が打鍵を隠しています。パネルは出ません。" }
    }

    /// A bundle identifier is what the sampler keys on, because it is stable. It is not what
    /// anyone should be shown.
    private func name(of bundleID: String) -> String {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first?.localizedName ?? bundleID
    }

    /// Rebuilt on open so the state line is current.
    ///
    /// This was twenty-odd items and did three unrelated jobs: it reported state, it held
    /// every setting the app has, and it rendered a table of weekly counts as greyed-out
    /// rows. Only the first and the commands belong in a menu. A menu is a list of things
    /// to do — it cannot show a colour, and it is a poor container for a number. The rest
    /// moved to `SettingsWindow`.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if let hidden = actions.hiddenKeyboard() {
            menu.addItem(disabled("⚠︎ \(name(of: hidden.app)) では使えません"))
            menu.addItem(disabled(hidden.always
                ? "　このアプリが Secure Input で打鍵を隠しています"
                : "　パスワード入力中は打鍵が隠されます"))
            menu.addItem(.separator())
        }
        menu.addItem(disabled("⌘ / ⌃ / ⌥ を 2 回叩いて、2 回目を押したままにする"))
        menu.addItem(.separator())
        menu.addItem(action("設定…", #selector(showSettings)))
        menu.addItem(.separator())
        menu.addItem(withTitle: "KeyHUD を終了",
                     action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    // MARK: - handlers

    @objc private func showSettings() { openSettings() }

    // MARK: - item builders

    private func disabled(_ title: String) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        mi.isEnabled = false
        return mi
    }

    private func action(_ title: String, _ sel: Selector) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        mi.target = self
        return mi
    }

}
