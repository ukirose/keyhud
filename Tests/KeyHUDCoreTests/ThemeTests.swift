import XCTest
@testable import KeyHUDCore

/// The palette catalogue, now that it is the whole of what exists.
///
/// It used to be two palettes plus whatever could be read out of another application's
/// bundle at runtime, which meant the set of themes depended on what was installed and
/// there was nothing stable to assert about it. There is now.
final class ThemeTests: XCTestCase {
    /// The shipped set itself, written down.
    ///
    /// Every other test in this file walks the collection and checks what it finds there,
    /// so deleting an entry satisfies all of them — confirmed by deleting one and watching
    /// nothing fail. A test that iterates the thing it is meant to pin does not pin it.
    ///
    /// Pinned on `builtIn`, not `catalogue`: the catalogue also carries whatever theme
    /// files exist on the machine running the tests, and this suite has no business
    /// asserting about the test runner's personal colour schemes — it did for a day, and
    /// failed the moment the app wrote its own sample file.
    func testTheShippedSetIsTheseFive() {
        XCTAssertEqual(Theme.builtIn.map(\.id),
                       ["classic", "paper", "night", "slate", "phosphor"])
    }

    /// And the shipped set has to actually reach the offer. Pinning `builtIn` alone
    /// severed that: a catalogue rebuilt without it would have passed every test in this
    /// file while the settings window offered nothing the app ships — confirmed by making
    /// exactly that edit and watching the suite stay green.
    func testTheCatalogueOpensWithTheShippedSet() {
        XCTAssertEqual(Array(Theme.catalogue.prefix(Theme.builtIn.count).map(\.id)),
                       Theme.builtIn.map(\.id))
    }

    /// Identifiers are written into the settings file, so a duplicate or a rename is a
    /// silent change to what an existing install loads.
    func testEveryIdentifierIsDistinct() {
        let ids = Theme.builtIn.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testEveryIdentifierLoadsItsOwnPalette() {
        for entry in Theme.builtIn {
            XCTAssertEqual(Theme.load(source: entry.id).name, entry.theme.name)
        }
    }

    /// The names that used to mean something and no longer do.
    ///
    /// Any settings file written before the catalogue existed holds one of these: the word
    /// for following the terminal's configuration, the old built-in, or the bare filename
    /// of a theme inside another application's bundle. None of them can be honoured, and
    /// the answer has to be the palette the app ships set to rather than whichever entry
    /// happens to sort first.
    func testARetiredNameLandsOnTheDefault() {
        for retired in ["ghostty", "builtin", "catppuccin-mocha", ""] {
            XCTAssertEqual(Theme.load(source: retired).name, Theme.platinum.name,
                           "\(retired) should fall back to the shipped default")
        }
    }

    /// base16 assigns each slot a fixed meaning, and the drawing code reads them through
    /// the semantic accessors. A palette missing one silently falls back to a system
    /// colour, which is how a themed panel ends up with one control that is macOS blue.
    func testEveryPaletteFillsEverySlot() {
        let required = (0...15).map { String(format: "base%02X", $0) }
        // `builtIn`, not `catalogue`: the catalogue also carries whatever theme files sit
        // on the machine running the suite, and a low-contrast palette the *user* wrote is
        // their taste, not this app's defect. It failed exactly that way once.
        for entry in Theme.builtIn {
            for slot in required {
                XCTAssertNotNil(entry.theme.slots[slot], "\(entry.theme.name) is missing \(slot)")
            }
        }
    }

    /// Foreground and background have to be on opposite sides of the middle, or the panel
    /// is unreadable in a way no amount of layout work can fix.
    func testTextContrastsWithItsBackground() {
        for entry in Theme.builtIn {
            let bg = entry.theme.background.usingColorSpace(.sRGB)!.brightnessComponent
            let fg = entry.theme.text.usingColorSpace(.sRGB)!.brightnessComponent
            XCTAssertGreaterThan(abs(fg - bg), 0.4, "\(entry.theme.name) has too little contrast")
        }
    }
}
