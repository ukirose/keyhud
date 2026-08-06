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
        button.image = barIcon(struck: hidden != nil)
        button.imagePosition = .imageOnly
        button.toolTip = hidden.map { "\(name(of: $0)) では macOS が打鍵を隠しています。パネルは出ません。" }
    }

    /// The bar's mark, as an image rather than as text.
    ///
    /// It was an attributed string, and a string in the menu bar is laid out on a text
    /// baseline in a bar sized for icons — so ⌘, which is wide and mostly enclosed white,
    /// came out visibly smaller than the symbols on either side of it however the point
    /// size was nudged. An image is stated in pixels and has no baseline to negotiate.
    ///
    /// Template only when nothing is wrong. A template image is recoloured by the system,
    /// which is what makes it behave in dark mode and while the menu is open — and which
    /// would also throw away the one colour the warning state depends on.
    private func barIcon(struck: Bool) -> NSImage {
        // Drawn inside the bar's own appearance, because `labelColor` is dynamic and this
        // bitmap has no view to resolve it against. Left to itself it baked white — right
        // on a dark menu bar and invisible on a light one, where the warning state would
        // have shown a red line struck through nothing at all. It went unnoticed because
        // the template flag hides the mistake in the normal state: a template image is
        // recoloured by the system and its own colours never reach the screen.
        let appearance = item?.button?.effectiveAppearance ?? NSApp.effectiveAppearance
        var image = NSImage()
        appearance.performAsCurrentDrawingAppearance {
            // 18 of the 22 points the bar gives an icon, which is where the system's own
            // symbols sit; the remainder is the breathing room they leave around them.
            image = AppIcon.mark(px: 22, ink: 18, colour: .labelColor, struckThrough: struck)
        }
        // Only the warning keeps its own colours; red is the whole point of it.
        image.isTemplate = !struck
        return image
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
