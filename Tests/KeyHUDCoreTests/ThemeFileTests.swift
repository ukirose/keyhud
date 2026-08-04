import XCTest
@testable import KeyHUDCore

/// Palettes read from the user's own files.
///
/// The parser is the only place in the app that turns someone else's text into something
/// the panel is drawn with, so its refusals matter more than its successes: a file that
/// half-loads produces a palette that is quietly not what the file says, and this project
/// has already lost twenty records of real history to exactly that shape of tolerance.
final class ThemeFileTests: XCTestCase {
    private func scheme(_ overrides: [String: String] = [:], omitting: Set<String> = []) -> String {
        var lines = ["scheme: \"Test\""]
        for i in 0...15 {
            let key = String(format: "base%02X", i).lowercased()
            guard !omitting.contains(key) else { continue }
            lines.append("\(key): \"\(overrides[key] ?? String(format: "%02x1122", i))\"")
        }
        for (k, v) in overrides where !k.hasPrefix("base") { lines.append("\(k): \"\(v)\"") }
        return lines.joined(separator: "\n")
    }

    func testAWholeSchemeLoads() {
        let t = ThemeFile.parse(scheme(), fallbackName: "x")
        XCTAssertEqual(t?.name, "Test")
        XCTAssertEqual(t?.slots.count, 16)
    }

    /// The rule the whole file exists to state.
    ///
    /// Sixteen slots or nothing. Filling a gap means drawing in a colour the file never
    /// mentioned, and the user would have no way to tell that from the palette they wrote.
    func testAMissingSlotRejectsTheWholeFile() {
        for missing in ["base00", "base05", "base0d", "base0f"] {
            XCTAssertNil(ThemeFile.parse(scheme(omitting: [missing]), fallbackName: "x"),
                         "a scheme without \(missing) must not load at all")
        }
    }

    /// And a slot that is present but not a colour is the same case wearing a disguise.
    func testAMalformedColourRejectsTheWholeFile() {
        for bad in ["", "nope", "#12345", "1a1b26ff"] {
            XCTAssertNil(ThemeFile.parse(scheme(["base08": bad]), fallbackName: "x"),
                         "base08 = \"\(bad)\" must not load")
        }
    }

    /// base16 files in the wild carry comments, quotes of either kind, stray indentation
    /// and a `palette:` heading above the colours. All of that has to survive, because the
    /// point of using the format is that a file from elsewhere works unedited.
    ///
    /// The trailing comments are the ones that bite. A whole-line comment is harmless
    /// however it is handled — it has no colon in it, so it falls out of the parse either
    /// way — and a first version of this test used only those, which meant deleting the
    /// comment handling entirely changed nothing and the test said so by staying green.
    func testTheShapesRealSchemeFilesComeIn() {
        let text = """
        # A scheme from somewhere else
        scheme: "Borrowed"   # the name it goes by
        author: 'Someone Else'
        palette:
        \(  (0...15).map { String(format: "  base%02X: \"%02x3344\"   # slot %d", $0, $0, $0)
                             .lowercased() }
              .joined(separator: "\n"))
        """
        let t = ThemeFile.parse(text, fallbackName: "x")
        XCTAssertEqual(t?.name, "Borrowed", "a trailing comment is not part of the name")
        XCTAssertEqual(t?.slots.count, 16)
        XCTAssertEqual(t?.slots["base00"], Theme.color(hex: "003344"),
                       "nor part of the colour")
    }

    /// Single quotes, double quotes, and none at all — schemes in the wild use all three.
    func testQuotesAroundValuesAreOptionalAndOfEitherKind() {
        for quoted in ["\"1a1b26\"", "'1a1b26'", "1a1b26"] {
            let t = ThemeFile.parse(scheme(["base00": ""])
                                        .replacingOccurrences(of: "base00: \"\"",
                                                              with: "base00: \(quoted)"),
                                    fallbackName: "x")
            XCTAssertEqual(t?.slots["base00"], Theme.color(hex: "1a1b26"),
                           "base00: \(quoted) should load")
        }
    }

    /// A file with no name of its own is named after itself, rather than after nothing.
    func testTheFilenameStandsInForAMissingName() {
        var text = scheme()
        text = text.replacingOccurrences(of: "scheme: \"Test\"\n", with: "")
        XCTAssertEqual(ThemeFile.parse(text, fallbackName: "midnight")?.name, "midnight")
    }

    /// The two keys that are ours rather than base16's, so a palette can also ask for the
    /// era it belongs to. Absent means modern, which is what every borrowed file will be.
    func testTheAppsOwnOptionalKeys() {
        XCTAssertEqual(ThemeFile.parse(scheme(["font": "Geneva", "retro": "true"]),
                                       fallbackName: "x")?.fontFamily, "Geneva")
        XCTAssertEqual(ThemeFile.parse(scheme(["retro": "true"]), fallbackName: "x")?.retro, true)
        XCTAssertEqual(ThemeFile.parse(scheme(), fallbackName: "x")?.retro, false)
        XCTAssertNil(ThemeFile.parse(scheme(), fallbackName: "x")?.fontFamily)
    }

    /// The sample the app writes into an empty folder has to be a file the app can read.
    /// It is generated from a shipped palette, so this also catches `Theme.hex(of:)`
    /// disagreeing with `Theme.color(hex:)`.
    func testTheSampleItShipsIsReadable() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("keyhud-themes-\(UUID().uuidString)")
        setenv("KEYHUD_DATA_DIR", dir.path, 1)
        defer { unsetenv("KEYHUD_DATA_DIR"); try? FileManager.default.removeItem(at: dir) }

        // DataDir resolves once per process, so this can only be exercised through the
        // text itself rather than through the folder it would normally be written to.
        let platinum = Theme.platinum
        let rebuilt = (0...15).compactMap { i -> String? in
            let key = String(format: "base%02X", i)
            return platinum.slots[key].flatMap(Theme.hex(of:)).map { "\(key.lowercased()): \"\($0)\"" }
        }
        XCTAssertEqual(rebuilt.count, 16, "every shipped colour must survive being written as hex")
        let round = ThemeFile.parse(rebuilt.joined(separator: "\n"), fallbackName: "platinum")
        XCTAssertEqual(round?.slots["base00"], platinum.slots["base00"])
        XCTAssertEqual(round?.slots["base0F"], platinum.slots["base0F"])
    }
}
