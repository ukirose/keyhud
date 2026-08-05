import Cocoa

/// The system-wide shortcut layer — Spaces, Mission Control, Spotlight, screenshots.
///
/// Measured need, not speculation: over one day of real use this machine typed 831
/// chords and 724 of them could not be identified. 387 of the misses — 56% of everything
/// unidentified — were ⌃← and ⌃→ switching Spaces, which are in no application's menu
/// and in no text-editing dictionary, so no table this app had could ever name them. The
/// most-pressed keys on the machine were invisible to a tool whose whole subject is what
/// the user presses.
///
/// **Where the data comes from.** `CGSGetSymbolicHotKeyValue` in SkyLight answers with
/// the *actual* current binding — including user customisation and the enabled flag —
/// which the defaults plist alone cannot do (it records only deviations from defaults).
/// It is a private API, so it is resolved with `dlsym` and its absence degrades to this
/// layer silently not existing rather than to a crash. Probed on this machine before
/// anything was built on it: 230 of 300 IDs answer, 171 enabled, and IDs 79/81 return
/// ⌃←/⌃→ exactly as the day's 634 presses predicted.
///
/// **Where the names come from.** The ID→name table is Apple's own: it ships in
/// `KeyboardSettings.appex` as `DefaultShortcutsTable.xml` with a Japanese `.loctable`
/// beside it, and the names below are that table's — 「左の操作スペースに移動」 is what
/// System Settings itself says, not a paraphrase. The names are compiled in rather than
/// read at runtime because the appex path is not a contract; the combos, which do change,
/// come from CGS live.
///
/// **Two quirks the probe surfaced, both handled here:**
/// - CGS sets the fn bit on every arrow/function-class hotkey — ⌃← reports as "fn⌃←".
///   That bit marks the *class of key*, not a held modifier, exactly as it does on the
///   CGEvents `Trigger` reads — and Trigger strips it from typed chords for the same
///   reason. Left in place it would make every arrow hotkey unmatchable and, on a
///   keyboard whose fn never reaches the host, invisible. Stripped only for non-printing
///   keys: fn+Q (Quick Note) keeps its fn, because there fn is genuinely the modifier.
/// - The same combo is registered under several IDs — ⌃← answers as 79, 199 and 240 —
///   so resolution dedups by what the user would actually press.
enum SystemHotKeys {
    /// The section heading, and the sentinel `LearningStore` routes on.
    static let sectionName = "システム"
    /// The bucket system records live under. A Spaces switch is the same skill in every
    /// app, so its learning state is global — unlike menu items, whose meaning is the
    /// app's. Keyed here once; see `LearningStore.key`.
    static let learningApp = "system"

    struct Raw: Equatable {
        var modifiers: Int32      // NSEvent-style flag bits
        var keycode: UInt16
        var character: UInt16     // 0xFFFF when the binding is keycode-only
        var enabled: Bool
    }

    /// The live reader, replaceable so tests can feed known values. The default resolves
    /// SkyLight once and returns nil forever if the private API is not there — this layer
    /// then simply does not exist, which is the correct degradation for a convenience
    /// built on someone else's unexported symbol.
    static var read: (Int32) -> Raw? = liveRead

    /// Apple's IDs, named as Apple's Japanese loctable names them, in display order.
    /// Slow-motion ⇧ variants (80/82/34/35/37) are omitted: same action, noise as rows.
    static let table: [(id: Int32, name: String)] = [
        (79, "左の操作スペースに移動"),
        (81, "右の操作スペースに移動"),
        (32, "Mission Control"),
        (33, "アプリケーションウインドウ"),
        (118, "デスクトップ1へ切り替え"), (119, "デスクトップ2へ切り替え"),
        (120, "デスクトップ3へ切り替え"), (121, "デスクトップ4へ切り替え"),
        (122, "デスクトップ5へ切り替え"), (123, "デスクトップ6へ切り替え"),
        (124, "デスクトップ7へ切り替え"), (125, "デスクトップ8へ切り替え"),
        (126, "デスクトップ9へ切り替え"), (127, "デスクトップ10へ切り替え"),
        (36, "デスクトップを表示"),
        (27, "次のウインドウを操作対象にする"),
        (64, "Spotlight検索を表示"),
        (65, "Finderの検索ウインドウを表示"),
        (60, "前の入力ソースを選択"),
        (61, "入力メニューの次のソースを選択"),
        (28, "画面のピクチャをファイルとして保存"),
        (29, "画面のピクチャをクリップボードにコピー"),
        (30, "選択部分のピクチャをファイルとして保存"),
        (31, "選択部分のピクチャをクリップボードにコピー"),
        (184, "スクリーンショットと収録のオプション"),
        (52, "Dockを自動的に表示/非表示のオン/オフ"),
        (190, "クイックメモ"),
        (160, "アプリを表示"),
        (163, "通知センターを表示"),
        (175, "おやすみモードのオン/オフ"),
    ]

    /// The current bindings as panel rows, resolved from the window server.
    ///
    /// The last snapshot, refreshed alongside every menu scrape. The chord-crediting path
    /// runs inside the event-tap callback and cannot afford thirty IPC round trips, so it
    /// reads this; a binding changed in System Settings is picked up on the next hold.
    /// Written on the main queue only.
    private(set) static var cached: [Shortcut] = []

    static func refreshCache() { let fresh = snapshot(); DispatchQueue.main.async { cached = fresh } }

    static func snapshot(table: [(id: Int32, name: String)] = table) -> [Shortcut] {
        var taken = Set<String>()
        var out: [Shortcut] = []
        for entry in table {
            guard let raw = read(entry.id), raw.enabled, raw.keycode != 0xFFFF else { continue }
            guard let (mods, label) = decode(raw) else { continue }
            // Several IDs answer with one combo (⌃← is 79, 199 and 240 on this machine).
            // The first table entry owns it; the table is ordered so the canonical name
            // comes first.
            let combo = "\(mods.rawValue)\u{1F}\(label)"
            guard taken.insert(combo).inserted else { continue }
            out.append(Shortcut(path: [sectionName, entry.name], mods: mods, keyLabel: label,
                                source: .virtualKey, element: nil, enabled: true))
        }
        return out
    }

    /// (modifiers, key label) in the app's own vocabulary, or nil for a key this app
    /// cannot name.
    static func decode(_ raw: Raw) -> (Shortcut.Mods, String)? {
        var mods = Shortcut.Mods()
        if raw.modifiers & 0x20000 != 0 { mods.insert(.shift) }
        if raw.modifiers & 0x40000 != 0 { mods.insert(.control) }
        if raw.modifiers & 0x80000 != 0 { mods.insert(.option) }
        if raw.modifiers & 0x100000 != 0 { mods.insert(.command) }
        if raw.modifiers & 0x800000 != 0 { mods.insert(.function) }

        // The keycode is the truth and the character is a courtesy. A symbolic hotkey
        // fires by keycode — that is what the window server matches — and the character
        // CGS reports beside it can describe another layout entirely: on this machine,
        // ⌘backquote (next window) came back with the character "@", which put a chord on
        // the panel that no key here produces and that no typed chord would ever match.
        let label: String
        if let vk = vkGlyphs[raw.keycode] {
            label = vk
        } else if raw.character != 0xFFFF, let scalar = UnicodeScalar(raw.character),
                  scalar.value >= 0x20, !(0xF700...0xF8FF).contains(scalar.value) {
            // Letters have no table entry on purpose — for them the character IS the key,
            // normalised exactly as a typed chord is, so both sides of ChordMatch speak
            // the same string.
            label = MenuScraper.normalizeTypedKey(String(Character(scalar)))
        } else {
            return nil
        }

        // The fn bit on a non-printing key is CGS marking the key's class, not a modifier
        // the user holds — the same convention CGEvents use, stripped for the same reason
        // Trigger strips it from typed chords. On fn-plus-letter hotkeys (クイックメモ is
        // fn Q) it is a real modifier and stays.
        if raw.character == 0xFFFF || label.count > 1 || "←→↑↓".contains(label) {
            mods.remove(.function)
        }
        return (mods, label)
    }

    /// Keycode → this codebase's glyph vocabulary, for bindings that carry no character.
    /// The strings match `MenuScraper.normalizeTypedKey`'s output exactly; a system row
    /// and a typed chord must resolve to the same label or crediting silently dies.
    static let vkGlyphs: [UInt16: String] = [
        123: "←", 124: "→", 125: "↓", 126: "↑",
        49: "␣", 48: "⇥", 53: "⎋", 36: "↩", 51: "⌫", 117: "⌦",
        115: "↖", 119: "↘", 116: "⇞", 121: "⇟", 50: "`",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6",
        26: "7", 28: "8", 25: "9", 29: "0", 27: "-", 24: "=",
        44: "/", 43: ",", 47: ".", 41: ";", 39: "'", 33: "[", 30: "]", 42: "\\",
    ]

    // MARK: - the live reader

    private static let live: (get: GetFn, enabled: EnabledFn)? = {
        guard let handle = dlopen(
            "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let getSym = dlsym(handle, "CGSGetSymbolicHotKeyValue"),
              let enabledSym = dlsym(handle, "CGSIsSymbolicHotKeyEnabled")
        else {
            debugLog("SkyLight symbolic hotkey API unavailable — system layer disabled")
            return nil
        }
        return (unsafeBitCast(getSym, to: GetFn.self),
                unsafeBitCast(enabledSym, to: EnabledFn.self))
    }()

    private typealias GetFn = @convention(c) (
        Int32, UnsafeMutablePointer<UInt16>?, UnsafeMutablePointer<UInt16>?,
        UnsafeMutablePointer<Int32>?) -> Int32
    private typealias EnabledFn = @convention(c) (Int32) -> Bool

    private static func liveRead(_ id: Int32) -> Raw? {
        guard let live else { return nil }
        var character: UInt16 = 0xFFFF
        var keycode: UInt16 = 0xFFFF
        var modifiers: Int32 = 0
        guard live.get(id, &character, &keycode, &modifiers) == 0 else { return nil }
        return Raw(modifiers: modifiers, keycode: keycode, character: character,
                   enabled: live.enabled(id))
    }
}
