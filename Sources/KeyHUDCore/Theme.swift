import Cocoa

/// Colours, modelled as base16 slots.
///
/// base16 (tinted-theming) is the closest thing this space has to a real specification:
/// base00–base0F carry *fixed semantic meanings*, ~230 schemes exist, and ~70 apps ship
/// templates for it. That semantic guarantee is the whole reason to model on it rather
/// than on raw ANSI indices — "palette 3 is orange-ish" is a convention that happens to
/// hold in most themes, whereas base0A *is* the warning colour by definition. Mapping
/// the learning states onto slots therefore stays coherent across every scheme instead
/// of only the ones that happen to be conventional.
///
/// Every palette here is written out in full, in this file. There used to be two, with
/// roughly four hundred and sixty more read live out of another application's bundle —
/// which made a colour picker that emptied itself if you moved that application to the
/// trash, and a default whose stated justification was what that application happened to
/// be configured to on one particular machine. Borrowing someone else's asset library is
/// not a theme system. These are few and they are ours.
struct Theme {
    var name: String
    var slots: [String: NSColor]
    var fontFamily: String?
    /// Whether to draw in the idiom of the era this palette comes from: square corners,
    /// a hairline outline on every filled shape, and a one-pixel bevel instead of a blur.
    ///
    /// A flag rather than a second set of colour slots, because what makes a 1987 screen
    /// look like 1987 is not only its palette. The same six colours drawn with soft
    /// shadows and 8pt corner radii read as a modern app that likes beige.
    var retro = false

    /// The 1977 logo, top stripe first. Not derived from the base16 slots: those carry
    /// semantics ("this is the warning colour") and this carries an order, which is the
    /// whole point of it — the stripes only read as the logo when they run green to blue.
    var rainbow: [NSColor] {
        ["61bb46", "fdb827", "f5821f", "e03a3e", "963d97", "009ddc"]
            .compactMap { Theme.color(hex: $0) }
    }

    /// Which stripe a progress value falls on, 0 at green and 1 at blue.
    ///
    /// Snapped, not blended. Interpolating between the stops produced colours that are not
    /// on the logo at all — the midpoint of red and purple is a muddy magenta — so half of
    /// what the panel showed was off-palette and the whole thing read as washed out. Six
    /// steps also matches what the header meter counts in, so a row and a cell at the same
    /// progress are the same colour rather than nearly the same.
    func rainbowStop(_ t: Double) -> NSColor {
        let stops = rainbow
        guard !stops.isEmpty else { return .systemBlue }
        let i = Int(min(max(t, 0), 0.999) * Double(stops.count))
        return stops[min(i, stops.count - 1)]
    }

    // Semantic accessors. Everything the UI draws goes through these, so retheming is a
    // data change rather than a code change.
    var background: NSColor { slot("base00", .windowBackgroundColor) }
    var surface: NSColor { slot("base01", .controlBackgroundColor) }
    var dim: NSColor { slot("base03", .tertiaryLabelColor) }
    var secondary: NSColor { slot("base04", .secondaryLabelColor) }
    var text: NSColor { slot("base05", .labelColor) }
    /// base0D — blue, "in progress". Used by themes that are not drawn on the stripes.
    var learning: NSColor { slot("base0D", .controlAccentColor) }
    /// base0E — magenta. Reserved for rust; currently uncoloured by choice, kept here so
    /// the slot is claimed if that decision is revisited.
    var rusty: NSColor { slot("base0E", .systemPurple) }

    private func slot(_ key: String, _ fallback: NSColor) -> NSColor { slots[key] ?? fallback }

    // MARK: - the catalogue

    /// The five that ship, in the order they are shown. The identifier is what goes in the
    /// settings file, so it outlives any renaming of the display name — `classic` is still
    /// `classic` although the palette is no longer called after a computer.
    static let builtIn: [(id: String, theme: Theme)] = [
        ("classic", platinum),
        ("paper", paper),
        ("night", night),
        ("slate", slate),
        ("phosphor", phosphor),
    ]

    /// What the settings window offers: the five, then whatever the user has put in the
    /// themes folder. Read each time rather than cached, so dropping a file in and looking
    /// at the window is the whole workflow — there is nothing to restart.
    static var catalogue: [(id: String, theme: Theme)] { builtIn + ThemeFile.all() }

    /// The Macintosh, as it looked before it had colour to spare.
    ///
    /// The greys are System 7's Platinum — a warm beige-grey rather than a neutral one,
    /// which is most of why old screenshots read as "old" at a glance. The accents are the
    /// six stripes of the 1977 Apple logo, in their published order, so the one colour the
    /// panel spends on progress is a colour that belongs to this palette rather than a
    /// modern accent dropped into it.
    ///
    /// Geneva and Monaco ship with macOS to this day. Both are original Macintosh faces,
    /// so the type is period-correct without bundling anything.
    static let platinum = Theme(name: "Platinum", slots: hexSlots([
        "base00": "e8e4d8", "base01": "d6d1c2", "base02": "b9b3a2", "base03": "8b8678",
        "base04": "56534a", "base05": "1c1c18", "base06": "f2efe6", "base07": "fbfaf5",
        "base08": "e03a3e", "base09": "f5821f", "base0A": "fdb827", "base0B": "61bb46",
        "base0C": "00a0b0", "base0D": "009ddc", "base0E": "963d97", "base0F": "7b5b3a",
    ]), fontFamily: "Geneva", retro: true)

    /// For a bright room. Warm white rather than pure white, because a panel of #ffffff
    /// over a document that is also #ffffff has no edge at all.
    static let paper = Theme(name: "Paper", slots: hexSlots([
        "base00": "faf7f0", "base01": "f0ece3", "base02": "e0d9cc", "base03": "a8a094",
        "base04": "6b6459", "base05": "2e2a24", "base06": "1a1712", "base07": "ffffff",
        "base08": "c0392b", "base09": "c07a2b", "base0A": "b8942b", "base0B": "4a8a3c",
        "base0C": "2b8a8a", "base0D": "2b6cb0", "base0E": "8a4a9c", "base0F": "8a5a3c",
    ]), fontFamily: nil)

    /// A dark blue, for a dark room.
    ///
    /// This slot used to hold Tokyo Night's values, taken — as the values themselves show,
    /// they match no published base16 port exactly — out of a terminal theme file that
    /// happened to be on this machine. Tokyo Night is MIT, and MIT asks for its notice to
    /// travel with any substantial portion; whether sixteen colour values are a substantial
    /// portion is not a question worth having an opinion about when the alternative is to
    /// pick sixteen of your own. Anyone who wants that palette can now drop the scheme file
    /// itself into the themes folder, where it stays theirs.
    static let night = Theme(name: "Night", slots: hexSlots([
        "base00": "12141c", "base01": "191c26", "base02": "252a38", "base03": "3d4457",
        "base04": "6f7896", "base05": "c3cae0", "base06": "dde2f0", "base07": "f0f3fa",
        "base08": "ef7a85", "base09": "f0a05e", "base0A": "e8c46a", "base0B": "8fce7e",
        "base0C": "6ec7d4", "base0D": "6f9fe8", "base0E": "b285e0", "base0F": "c08a63",
    ]), fontFamily: nil)

    /// A neutral dark, for when a blue cast is not wanted. The greys carry no hue at all,
    /// so the accents are the only colour on screen and the progress gauge reads clearly.
    static let slate = Theme(name: "Slate", slots: hexSlots([
        "base00": "1c1f24", "base01": "24282f", "base02": "343a44", "base03": "4e5560",
        "base04": "8a929e", "base05": "d5dae2", "base06": "e8ecf1", "base07": "f6f8fa",
        "base08": "e5707b", "base09": "e0955c", "base0A": "dcc06a", "base0B": "8fc46b",
        "base0C": "6ec4c4", "base0D": "74a8e8", "base0E": "b48ae0", "base0F": "b07a5a",
    ]), fontFamily: nil)

    /// A green phosphor tube. The greys are tinted toward the foreground rather than being
    /// neutral, which is what a monitor with one colour of light actually looked like —
    /// there was no grey on it, only dimmer green.
    static let phosphor = Theme(name: "Phosphor", slots: hexSlots([
        "base00": "0b0f0b", "base01": "121812", "base02": "1d271d", "base03": "2f4a2f",
        "base04": "5f8f5f", "base05": "8fe08f", "base06": "b8f0b8", "base07": "e0ffe0",
        "base08": "e07a6a", "base09": "e0a56a", "base0A": "e0d06a", "base0B": "7ae07a",
        "base0C": "6ae0c0", "base0D": "6ac0e0", "base0E": "c06ae0", "base0F": "a08050",
    ]), fontFamily: "Monaco")

    // MARK: - loading

    /// Unknown names land on the default rather than on some other theme.
    ///
    /// They are not hypothetical: any settings file written before this catalogue existed
    /// names a theme out of another application's bundle, or the word `ghostty`, or
    /// `builtin`. All of those now mean nothing, and the honest answer to a name with no
    /// palette behind it is the one the app ships set to.
    static func load(source: String) -> Theme {
        catalogue.first { $0.id == source }?.theme ?? platinum
    }

    // MARK: - colour helpers

    private static func hexSlots(_ dict: [String: String]) -> [String: NSColor] {
        dict.compactMapValues { color(hex: $0) }
    }

    /// The other direction, for writing the sample file out of a palette that already works.
    static func hex(of colour: NSColor) -> String? {
        guard let c = colour.usingColorSpace(.sRGB) else { return nil }
        return String(format: "%02x%02x%02x", Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }

    static func color(hex: String) -> NSColor? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                       green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    private static func blend(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
        guard let x = a.usingColorSpace(.sRGB), let y = b.usingColorSpace(.sRGB) else { return a }
        return NSColor(srgbRed: x.redComponent + (y.redComponent - x.redComponent) * t,
                       green: x.greenComponent + (y.greenComponent - x.greenComponent) * t,
                       blue: x.blueComponent + (y.blueComponent - x.blueComponent) * t,
                       alpha: 1)
    }
}
