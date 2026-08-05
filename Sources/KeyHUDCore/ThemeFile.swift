import Cocoa

/// Palettes the user supplies, as base16 scheme files.
///
/// The app ships five and stops there. Everything past that is a file in
/// `~/Library/Application Support/KeyHUD/themes/`, which means the interesting palettes are
/// the user's rather than a list somebody had to curate — and it means the app carries no
/// third-party colour values of its own, with the licence questions that come with them.
///
/// The format is base16's, unchanged, because roughly 230 schemes already exist in it and
/// its sixteen slots have *fixed meanings* rather than being sixteen arbitrary colours. A
/// file downloaded from anywhere else works here without editing.
///
/// ```yaml
/// scheme: "My Palette"
/// base00: "1a1b26"      # background
/// ...
/// base0F: "d18616"
/// font:  "Geneva"       # optional, and not part of base16
/// retro: true           # optional: square corners, hairlines, dither
/// ```
enum ThemeFile {
    static var directory: URL { DataDir.url.appendingPathComponent("themes") }

    /// Every readable palette in the folder, by filename.
    ///
    /// The identifier is the filename without its extension, because that is what the user
    /// can see and rename; it goes into the settings file, so a palette survives being
    /// edited but not being renamed. That is the same bargain any theme folder makes.
    static func all() -> [(id: String, theme: Theme)] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        else { return [] }
        return names.sorted().compactMap { name in
            guard !name.hasPrefix("."),
                  ["yaml", "yml"].contains((name as NSString).pathExtension.lowercased()),
                  let text = try? String(contentsOf: directory.appendingPathComponent(name),
                                         encoding: .utf8)
            else { return nil }
            let id = (name as NSString).deletingPathExtension
            guard let theme = parse(text, fallbackName: id) else {
                debugLog("theme file ignored: \(name) — see ThemeFile.parse for what is required")
                return nil
            }
            return (id, theme)
        }
    }

    /// - Returns: nil unless the file supplies **all sixteen** slots.
    ///
    /// Deliberately strict, and it is the one decision in here worth defending. A tolerant
    /// parser would fill the gaps from somewhere and hand back a palette that loads, draws,
    /// and is quietly not what the file says — the exact shape of the bug that once let a
    /// changed record load as valid and zeroed twenty entries of real history. A palette
    /// missing base0D has no "in progress" colour, and inventing one means the panel is
    /// coloured by this code rather than by the file.
    static func parse(_ text: String, fallbackName: String) -> Theme? {
        var fields: [String: String] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            // Enough YAML for a base16 scheme and no more: `key: value`, `#` comments,
            // optional quotes, and one level of indentation so the newer files that nest
            // their colours under `palette:` are read the same as the flat ones. Anything
            // richer than that is not what these files contain, and a real YAML parser
            // would be a dependency bigger than the app's own colour code.
            // omittingEmptySubsequences must be false: a line that is only "#" — line
            // four of the very sample this app writes — otherwise splits to an *empty
            // array*, and [0] took the whole app down at launch. Found by the crash, not
            // by the tests, because the sample test of the day carefully avoided parsing
            // the real sample.
            let body = line.split(separator: "#", maxSplits: 1,
                                  omittingEmptySubsequences: false)[0]
            let parts = body.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
            let value = parts[1].trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            guard !value.isEmpty else { continue }
            fields[key] = value
        }

        var slots: [String: NSColor] = [:]
        for i in 0...15 {
            let slot = String(format: "base%02X", i)
            guard let hex = fields[slot.lowercased()], let colour = Theme.color(hex: hex) else {
                debugLog("theme file rejected: \(slot) is missing or not a hex colour")
                return nil
            }
            slots[slot] = colour
        }
        return Theme(name: fields["scheme"] ?? fields["name"] ?? fallbackName,
                     slots: slots,
                     fontFamily: fields["font"],
                     retro: fields["retro"] == "true")
    }

    /// Written once, so that the folder is not an empty room with a format to guess at.
    ///
    /// Only when the folder does not exist at all. Recreating it every launch would put a
    /// file back that the user had deliberately thrown away, which is a small thing to be
    /// wrong about and an annoying one.
    static func installSampleIfFolderIsNew() {
        guard !FileManager.default.fileExists(atPath: directory.path) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? sample.write(to: directory.appendingPathComponent("example.yaml"),
                          atomically: true, encoding: .utf8)
    }

    /// The shipped Platinum palette, written out in the file format, so the example is a
    /// palette that demonstrably works rather than a set of colours invented for a doc.
    static var sample: String {
        let slots = (0...15).map { i -> String in
            let key = String(format: "base%02X", i)
            let hex = Theme.platinum.slots[key].flatMap(Theme.hex(of:)) ?? "000000"
            return "\(key.lowercased()): \"\(hex)\""
        }.joined(separator: "\n")
        return """
        # KeyHUD のテーマファイル。base16 の形式そのままなので、
        # 他所で配布されているスキームファイルをそのまま置いても動きます。
        # このフォルダに .yaml を足すと、設定ウィンドウの配色一覧に出ます。
        #
        # 16 スロットすべてが必要です。ひとつでも欠けるとこのファイルは読み飛ばされます
        # （足りないぶんを勝手に補うと、ファイルに書いていない色で描くことになるため）。

        scheme: "Example"
        \(slots)

        # ここから下は base16 にはない、このアプリだけの任意項目です。
        font: "Geneva"     # 使う書体。省略するとシステムの書体
        retro: true        # 直角・1px の枠・市松のディザで描く
        """
    }
}
