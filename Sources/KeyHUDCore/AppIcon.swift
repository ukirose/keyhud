import Cocoa

/// The application icon, drawn rather than stored.
///
/// A PNG checked into the repository is a copy of a decision made once, and it stops
/// agreeing with the app the moment anything about the palette moves. This is generated
/// from the same `Theme` the panel is drawn from, by `build.sh`, on every build — so there
/// is no asset to keep in sync and no editor to reinstall in a year.
///
/// The subject is ⌘ filled with the six stripes of the 1977 Apple logo, which is the same
/// device the progress meter uses. Platinum behind it, because that is what the app looks
/// like when you open it.
enum AppIcon {
    /// What `iconutil` expects to find in an `.iconset` directory. Two entries can share a
    /// pixel size and still both be needed: 32px is both `16x16@2x` and `32x32`, and macOS
    /// picks between them by context rather than by size.
    static let slots: [(px: Int, name: String)] = [
        (16, "icon_16x16.png"),     (32, "icon_16x16@2x.png"),
        (32, "icon_32x32.png"),     (64, "icon_32x32@2x.png"),
        (128, "icon_128x128.png"),  (256, "icon_128x128@2x.png"),
        (256, "icon_256x256.png"),  (512, "icon_256x256@2x.png"),
        (512, "icon_512x512.png"),  (1024, "icon_512x512@2x.png"),
    ]

    /// How much of the canvas the rounded square covers, and how round it is.
    ///
    /// macOS leaves a margin around an icon's art so that icons of different shapes sit on
    /// a common grid; a square drawn edge to edge looks conspicuously larger than its
    /// neighbours in the Dock. These two numbers are the ones that made it match when
    /// compared against system icons on screen — they are settled by looking, so if the
    /// icon ever appears the wrong size next to Finder, look again rather than trusting
    /// them.
    private static let artFraction: CGFloat = 0.80
    private static let cornerFraction: CGFloat = 0.225

    static func write(to dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for slot in slots {
            guard let png = render(px: slot.px).representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: dir.appendingPathComponent(slot.name))
        }
    }

    /// Pixel dimensions are stated rather than inherited.
    ///
    /// `NSImage.lockFocus` allocates at the screen's backing scale, so the same code
    /// produced 512px art on one machine and 1024px on another for the same request. That
    /// cost a whole round of confusion once already, when a deliberately pixelated render
    /// came out smooth because it had quietly been drawn at 2x.
    static func render(px: Int) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        draw(px: CGFloat(px))
        NSGraphicsContext.current?.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func draw(px: CGFloat) {
        let theme = Theme.platinum
        let side = (px * artFraction).rounded()
        let art = CGRect(x: ((px - side) / 2).rounded(), y: ((px - side) / 2).rounded(),
                         width: side, height: side)
        let tile = NSBezierPath(roundedRect: art,
                                xRadius: side * cornerFraction, yRadius: side * cornerFraction)
        theme.background.setFill()
        tile.fill()

        // The hairline is the one thing that has to go at small sizes. A one-pixel outline
        // on a 16px tile is a sixteenth of the width, which reads as a thick dark frame
        // rather than as an edge.
        if px >= 32 {
            theme.dim.setStroke()
            tile.lineWidth = max(1, (px / 128).rounded())
            tile.stroke()
        }

        // How much of the tile the mark itself covers — measured on the ink, not on the
        // font. Asking for a point size that "fits" leaves a glyph much smaller than
        // requested, because a laid-out line is ascent plus descent plus leading and ⌘
        // occupies only the middle of it. The first icon looked timid for exactly that
        // reason: a nominally full-height glyph came out around two fifths of the tile.
        stripedCommand(px: Int(art.width.rounded()), ink: art.width * 0.72, theme: theme)
            .draw(in: art)
    }

    /// ⌘ with the stripes running through it.
    ///
    /// Drawn on its own transparent bitmap rather than straight onto the tile, because the
    /// stripes are clipped to the glyph with `.sourceIn` — composited against the tile that
    /// is already there, that would have kept every pixel of the background as well and
    /// painted the whole square in six bands.
    /// - Parameter ink: how tall the drawn mark should be, in pixels. Not a point size —
    ///   the point size that produces it is found by drawing once and measuring, because
    ///   the ratio between the two is a property of the face and is not knowable up front.
    private static func stripedCommand(px: Int, ink inkTarget: CGFloat, theme: Theme) -> NSImage {
        guard let fit = fitted(px: px, ink: inkTarget) else {
            return solidFallback(px: px, theme: theme)
        }
        let rep = glyphBitmap(px: px, font: fit.font, at: fit.origin)
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let box = CGRect(x: 0, y: 0, width: CGFloat(px), height: CGFloat(px))

        // Where the mark actually is, read off the pixels rather than worked out from the
        // font.
        //
        // The first version divided the string's own height into six, and the top and
        // bottom stripes landed on nothing: a laid-out line is ascent plus descent plus
        // leading, and ⌘ occupies only the middle of that. What came out was a four-colour
        // icon with the green and the blue missing. Type metrics describe a line, not a
        // glyph, and the only thing that knows where the ink went is the ink.
        let ink = inkBounds(of: rep)
        let bands = theme.rainbow.count
        let band = ink.map { $0.height / CGFloat(bands) } ?? 0

        NSGraphicsContext.current?.compositingOperation = .sourceIn
        // Six bands, or none. Below about two pixels a band the device is mud, and a solid
        // mark is more honest than a smeared one — which is what macOS does with its own
        // icons at small sizes rather than shrinking the detail away.
        if let ink, band >= 2 {
            // Top stripe first: the six only read as the logo running green to blue.
            for (i, colour) in theme.rainbow.enumerated() {
                colour.setFill()
                // One extra pixel of height so rounding cannot leave a seam between bands.
                NSRect(x: 0, y: ink.maxY - CGFloat(i + 1) * band,
                       width: box.width, height: band + 1).fill()
            }
        } else {
            theme.text.setFill()
            box.fill()
        }

        NSGraphicsContext.current?.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: box.size)
        image.addRepresentation(rep)
        return image
    }

    /// The font size and draw origin that put ⌘'s ink exactly `ink` pixels tall, centred in
    /// a `px` square.
    ///
    /// A probe pass, thrown away. Type scales linearly, so one measurement at any size
    /// gives the size that lands on the target — no search, no constant to tune, and it
    /// stays right if the face is ever changed. Centring uses the ink too, not the box the
    /// type system would have put around it, because ⌘ sits in the middle of a line box
    /// with ascent above and descent below and neither belongs to the mark.
    static func fitted(px: Int, ink: CGFloat) -> (font: NSFont, origin: CGPoint)? {
        let probeSize = CGFloat(px) * 0.8
        guard let probeInk = inkBounds(of: glyphBitmap(px: px, font: commandFont(size: probeSize),
                                                       at: .zero)) else { return nil }
        let scale = ink / probeInk.height
        let predicted = CGRect(x: probeInk.minX * scale, y: probeInk.minY * scale,
                               width: probeInk.width * scale, height: probeInk.height * scale)
        return (commandFont(size: probeSize * scale),
                CGPoint(x: (CGFloat(px) - predicted.width) / 2 - predicted.minX,
                        y: (CGFloat(px) - predicted.height) / 2 - predicted.minY))
    }

    /// ⌘ at a stated ink height, in one colour. The menu bar's icon.
    ///
    /// Shares the sizing above with the application icon rather than picking a point size
    /// by eye, because "a point size that looks about right" is exactly what left the mark
    /// two fifths of its box the first time.
    static func mark(px: Int, ink: CGFloat, colour: NSColor, struckThrough: Bool) -> NSImage {
        let font = fitted(px: px, ink: ink).map { $0 } ?? (commandFont(size: ink), CGPoint.zero)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!
        NSAttributedString(string: "⌘", attributes: [.font: font.0, .foregroundColor: colour])
            .draw(at: font.1)
        if struckThrough {
            NSColor.systemRed.setStroke()
            let path = NSBezierPath()
            path.lineWidth = max(1, CGFloat(px) / 12)
            path.move(to: CGPoint(x: 1, y: CGFloat(px) / 2))
            path.line(to: CGPoint(x: CGFloat(px) - 1, y: CGFloat(px) / 2))
            path.stroke()
        }
        NSGraphicsContext.current?.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: CGSize(width: px, height: px))
        image.addRepresentation(rep)
        return image
    }

    /// ⌘ in white on transparency, nothing else.
    private static func glyphBitmap(px: Int, font: NSFont, at origin: CGPoint) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!
        NSAttributedString(string: "⌘", attributes: [.font: font, .foregroundColor: NSColor.white])
            .draw(at: origin)
        NSGraphicsContext.current?.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// The box the drawn ink actually occupies, in drawing coordinates — origin at the
    /// bottom left, y increasing upward, which is not how the bitmap's rows are ordered.
    ///
    /// Nil when nothing was drawn at all, which means the glyph failed to render. That is
    /// worth falling back over rather than papering over with something that looks
    /// deliberate.
    private static func inkBounds(of rep: NSBitmapImageRep) -> CGRect? {
        guard let data = rep.bitmapData else { return nil }
        let bpr = rep.bytesPerRow, spp = rep.samplesPerPixel
        var top: Int?, bottom = 0, left = rep.pixelsWide, right = 0
        for row in 0..<rep.pixelsHigh {
            for col in 0..<rep.pixelsWide where data[row * bpr + col * spp + 3] > 8 {
                if top == nil { top = row }
                bottom = row
                left = min(left, col)
                right = max(right, col)
            }
        }
        guard let top else { return nil }
        return CGRect(x: CGFloat(left), y: CGFloat(rep.pixelsHigh - bottom - 1),
                      width: CGFloat(right - left + 1), height: CGFloat(bottom - top + 1))
    }

    /// When the face has no ⌘ to draw at all. Never reached in practice, but the shape of
    /// the code should not be "assume it worked".
    private static func solidFallback(px: Int, theme: Theme) -> NSImage {
        let rep = glyphBitmap(px: px, font: commandFont(size: CGFloat(px) * 0.8), at: .zero)
        let image = NSImage(size: CGSize(width: px, height: px))
        image.addRepresentation(rep)
        return image
    }

    /// A face that can actually draw ⌘.
    ///
    /// Geneva is the app's own and is asked for first, but a font that lacks U+2318
    /// substitutes silently and the icon would ship with a hollow box in it, so the glyph
    /// is checked for rather than assumed.
    private static func commandFont(size: CGFloat) -> NSFont {
        for name in [Theme.platinum.fontFamily, "Geneva"].compactMap({ $0 }) {
            if let f = NSFont(name: name, size: size), draws("⌘", in: f) { return f }
        }
        return .systemFont(ofSize: size, weight: .medium)
    }

    private static func draws(_ string: String, in font: NSFont) -> Bool {
        var chars = Array(string.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: chars.count)
        return CTFontGetGlyphsForCharacters(font, &chars, &glyphs, chars.count)
    }
}
