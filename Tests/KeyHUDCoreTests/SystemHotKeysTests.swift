import XCTest
@testable import KeyHUDCore

/// The symbolic-hotkey layer, fed known values.
///
/// The live reader answers from this machine's System Settings, which a test must not
/// depend on — the suite has to pass on a machine with Spaces shortcuts disabled. So the
/// reader is swapped for a table of `Raw` values, and every case here is about the one
/// job this layer has: turning what CGS reports into rows that match what Trigger types.
final class SystemHotKeysTests: XCTestCase {
    override func tearDown() {
        SystemHotKeys.read = { _ in nil }
        super.tearDown()
    }

    private func install(_ table: [Int32: SystemHotKeys.Raw]) {
        SystemHotKeys.read = { table[$0] }
    }

    /// The quirk the whole decode exists for. CGS reports ⌃← as fn⌃← — the fn bit marks
    /// the key's *class*, exactly as it does on CGEvents, and Trigger strips it from typed
    /// chords for that reason. Left in place here, the most-pressed shortcut on this
    /// machine (634 presses in the measured day) would never match a single one of them.
    func testArrowHotkeysShedTheClassFnBit() {
        let raw = SystemHotKeys.Raw(modifiers: 0x40000 | 0x800000, keycode: 123,
                                    character: 0xFFFF, enabled: true)
        let decoded = SystemHotKeys.decode(raw)
        XCTAssertEqual(decoded?.0, [.control])
        XCTAssertEqual(decoded?.1, "←")
    }

    /// And the counter-case that stops the strip from being unconditional: on クイックメモ
    /// (fn Q) the fn is genuinely the modifier being held.
    func testALetterHotkeyKeepsItsRealFnModifier() {
        let raw = SystemHotKeys.Raw(modifiers: 0x800000, keycode: 12,
                                    character: UInt16(UnicodeScalar("q").value), enabled: true)
        let decoded = SystemHotKeys.decode(raw)
        XCTAssertEqual(decoded?.0, [.function])
        XCTAssertEqual(decoded?.1, "Q", "and the label is normalised like a typed chord")
    }

    /// The keycode wins when the two disagree — which they genuinely do: this machine's
    /// ⌘backquote (next window) reports keycode 33 with character "@", a character from a
    /// layout no key here produces. The first version of this test used a pair that
    /// agreed, so reordering decode back to character-first — regressing the exact fix —
    /// left every test green. A priority can only be tested by a disagreement.
    func testTheKeycodeWinsWhenTheCharacterDisagrees() {
        let raw = SystemHotKeys.Raw(modifiers: 0x100000, keycode: 33,
                                    character: UInt16(UnicodeScalar("@").value), enabled: true)
        let decoded = SystemHotKeys.decode(raw)
        XCTAssertEqual(decoded?.1, "[", "keycode 33 is the [ key; the @ is another layout's story")
        XCTAssertEqual(decoded?.0, [.command])
    }

    /// The shipped table itself, exercised through the default argument. Every other
    /// snapshot test injects a dummy table, and for a day that meant the thirty-entry
    /// payload this file exists to ship had zero coverage — emptying it left the whole
    /// suite green while the most-pressed shortcut on the machine went back to nameless.
    func testTheShippedTableNamesTheSpacesKeys() {
        install([
            79: .init(modifiers: 0x840000, keycode: 123, character: 0xFFFF, enabled: true),
            81: .init(modifiers: 0x840000, keycode: 124, character: 0xFFFF, enabled: true),
        ])
        let rows = SystemHotKeys.snapshot()   // the real table, no injection
        XCTAssertEqual(rows.map(\.path), [["システム", "左の操作スペースに移動"],
                                          ["システム", "右の操作スペースに移動"]])
        XCTAssertEqual(rows.map(\.keyLabel), ["←", "→"])
    }

    func testDisabledAndUnboundEntriesProduceNoRows() {
        install([
            79: .init(modifiers: 0x840000, keycode: 123, character: 0xFFFF, enabled: false),
            64: .init(modifiers: 0x100000, keycode: 0xFFFF, character: 0xFFFF, enabled: true),
        ])
        XCTAssertTrue(SystemHotKeys.snapshot().isEmpty,
                      "a disabled Spaces switch and an unbound Spotlight are both nothing")
    }

    /// ⌃← answers as IDs 79, 199 and 240 on the probed machine. One chord, one row, and
    /// the earlier table entry owns the name.
    func testOneChordAppearsOnceHoweverManyIDsReportIt() {
        let combo = SystemHotKeys.Raw(modifiers: 0x840000, keycode: 123,
                                      character: 0xFFFF, enabled: true)
        install([1: combo, 2: combo])
        let rows = SystemHotKeys.snapshot(table: [(1, "本命"), (2, "重複")])
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.path, [SystemHotKeys.sectionName, "本命"])
    }

    func testRowsCarryTheSystemSection() {
        install([81: .init(modifiers: 0x840000, keycode: 124, character: 0xFFFF, enabled: true)])
        let rows = SystemHotKeys.snapshot(table: [(81, "右の操作スペースに移動")])
        XCTAssertEqual(rows.first?.path.first, "システム")
        XCTAssertEqual(rows.first?.keyLabel, "→")
        XCTAssertEqual(rows.first?.enabled, true)
    }
}

/// The pieces of the app that have to agree with each other about the system layer.
final class SystemLayerIntegrationTests: XCTestCase {
    /// Dispatch order, as the window server actually dispatches. An enabled symbolic
    /// hotkey eats the event before the app sees it, so a menu item on the same chord is a
    /// command that never ran.
    func testTheSystemTableOutranksTheMenu() {
        let spaces = Shortcut(path: ["システム", "右の操作スペースに移動"], mods: [.control],
                              keyLabel: "→", source: .virtualKey, element: nil, enabled: true)
        let menu = MenuSection(name: "移動", items: [
            Shortcut(path: ["移動", "次のタブ"], mods: [.control], keyLabel: "→",
                     source: .char, element: nil, enabled: true)])

        let credit = ChordMatch.credit(mods: [.control], key: "→",
                                       menu: [menu], system: [spaces], text: [])
        guard case .system(let hit)? = credit else {
            return XCTFail("the window server consumed this chord; the menu never saw it")
        }
        XCTAssertEqual(hit.path.last, "右の操作スペースに移動")
    }

    /// And the app reclaims the chord the moment the system table stops listing it —
    /// which is what happens when the user disables that hotkey in System Settings.
    func testTheMenuReclaimsAChordTheSystemNoLongerHolds() {
        let menu = MenuSection(name: "移動", items: [
            Shortcut(path: ["移動", "次のタブ"], mods: [.control], keyLabel: "→",
                     source: .char, element: nil, enabled: true)])
        let credit = ChordMatch.credit(mods: [.control], key: "→",
                                       menu: [menu], system: [], text: [])
        guard case .menu? = credit else { return XCTFail("nothing above wanted it") }
    }

    /// One skill, one record. A Spaces switch mastered in the browser must be the same
    /// record the editor's panel reads, or the same ability shows as learned in one app
    /// and untouched in the next — which a user reads as a bug, not as bookkeeping.
    func testSystemRecordsAreSharedAcrossApps() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("keyhud-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        Clock.override = Date(timeIntervalSince1970: 1_800_000_000)
        defer { Clock.override = nil }

        let store = LearningStore(directory: dir)
        let path = ["システム", "右の操作スペースに移動"]
        store.noteKeyboardUse(app: "com.google.Chrome", path: path, assisted: false)

        XCTAssertNotNil(store.score(app: "com.apple.finder", path: path),
                        "pressed in Chrome, visible from Finder")
        XCTAssertEqual(store.score(app: "com.apple.finder", path: path),
                       store.score(app: "com.google.Chrome", path: path))

        // And the routing must not leak: an ordinary menu path stays per app.
        store.noteKeyboardUse(app: "com.google.Chrome", path: ["ファイル", "保存"], assisted: false)
        XCTAssertNil(store.score(app: "com.apple.finder", path: ["ファイル", "保存"]),
                     "menu records still belong to their app")
    }
}

/// The menu-bar mark, whose colours only matter when it is not a template.
final class BarIconTests: XCTestCase {
    private func inkColours(_ image: NSImage) -> Set<String> {
        guard let rep = image.representations.first as? NSBitmapImageRep,
              let d = rep.bitmapData else { return [] }
        var out: Set<String> = []
        for r in 0..<rep.pixelsHigh {
            for c in 0..<rep.pixelsWide {
                let i = r * rep.bytesPerRow + c * rep.samplesPerPixel
                guard d[i + 3] > 200 else { continue }        // solid pixels only
                out.insert("\(d[i]),\(d[i+1]),\(d[i+2])")
            }
        }
        return out
    }

    /// The mark is drawn in the colour it is asked for.
    ///
    /// It went wrong the other way round: the menu bar asked for `labelColor`, which is
    /// dynamic and had no view to resolve against, so it baked white — invisible on a
    /// light menu bar in the one state that matters. The normal state hid it, because a
    /// template image is recoloured by the system and never shows what is inside it.
    func testTheMarkHonoursTheColourItIsGiven() {
        let black = inkColours(AppIcon.mark(px: 22, ink: 18, colour: .black, struckThrough: false))
        XCTAssertTrue(black.contains("0,0,0"), "asked for black, got \(black)")
        XCTAssertFalse(black.contains("255,255,255"), "and nothing white")
    }

    /// And the warning keeps a colour of its own, whatever the glyph is drawn in.
    ///
    /// Asserted as "distinctly red", not as an exact triple. The first version of this
    /// pinned `NSColor.systemRed`'s components and failed against a perfectly correct
    /// image — systemRed is itself dynamic, so the number it reports in a test process is
    /// not the number that reaches the bitmap. Pinning a value that moves is how a test
    /// ends up describing the test runner instead of the code.
    func testTheWarningIsRedRegardlessOfTheGlyphColour() {
        let struck = inkColours(AppIcon.mark(px: 22, ink: 18, colour: .black, struckThrough: true))
        let reds = struck.compactMap { key -> Bool? in
            let c = key.split(separator: ",").compactMap { Int($0) }
            guard c.count == 3 else { return nil }
            return c[0] > 150 && c[0] > c[1] * 2 && c[0] > c[2] * 2
        }
        XCTAssertTrue(reds.contains(true), "no red line found in \(struck)")
        XCTAssertTrue(struck.contains("0,0,0"), "and the glyph is still the colour asked for")
    }
}
