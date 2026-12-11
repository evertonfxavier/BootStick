import Foundation

// The BootStick look of Ventoy's boot menu.
//
// Ventoy lets a stick carry its own GRUB theme (a theme.txt with its images and fonts) and points to it from the
// "theme" section of /ventoy/ventoy.json. That is the supported way to restyle the menu, so BootStick never edits
// Ventoy's own files: it writes /ventoy/theme/ on the data partition and the ventoy.json sections that use it.
//
//  - the theme (Resources/theme, made by `make theme`): background, cards, selection, scroll bar, icons, a footer in
//    the person's language, and the Inter font as a GRUB bitmap font (.pf2);
//  - "menu_class": which icon each image gets, chosen from its file name (Ventoy looks icons up by class);
//  - "menu_tip": the one line of facts under the list for the highlighted image (architecture, type, size, date).
//    Ventoy shows one static line per image, so BootStick writes them (when it installs, copies, or is asked to);
//  - "theme.ventoy_left/ventoy_top": Ventoy writes its version and web address on the menu in a fixed place; the
//    theme moves that text past the edge of the screen. The credit is in the theme itself ("Based on Ventoy").
//
// None of it is needed for the stick to boot: a failure here is reported as a note and never undoes an install.

enum BootTheme {
    static let directory = "ventoy/theme"
    static let themeFile = "/ventoy/theme/theme.txt"
    static let fontPath = "/ventoy/theme/fonts/Inter-SemiBold-26.pf2"
    static let fontName = "Inter SemiBold 26"
    /// Tried in order by GRUB; the artwork is drawn for 1920x1080 and scales to any other.
    static let gfxmode = "1920x1080,1280x720,auto"
    /// Where Ventoy's own version text is drawn: past the edge of the screen, so it is not seen.
    static let hiddenPosition = "110%"
    static let tipLeft = "20%"
    static let tipTop = "80%"
    static let tipColor = "#BFEFFF"
    static let tipSeparator = "  ·  "
    /// The most image lines written, to keep ventoy.json small.
    static let maxInfoLines = 3000

    struct Summary: Equatable {
        var files: Int
        var infoLines: Int
    }

    enum Failure: LocalizedError, Equatable {
        case resourcesMissing
        case io(String)

        var errorDescription: String? {
            switch self {
            case .resourcesMissing: return L.themeResourcesMissing.string
            case .io(let why): return L.themeIO.format(why)
            }
        }
    }

    // MARK: - Where the generated theme is

    /// The folder holding the generated theme: `BOOTSTICK_THEME_DIR` (when set, the only one tried), else the app's
    /// Resources/theme, else a `theme` folder next to the command line tool.
    static func resourceDirectory() -> URL? {
        func isTheme(_ url: URL) -> Bool {
            FileManager.default.fileExists(atPath: url.appendingPathComponent("background.png").path)
        }
        // an explicit folder is the only one tried: "not there" must not quietly fall back to another theme
        if let env = ProcessInfo.processInfo.environment["BOOTSTICK_THEME_DIR"], !env.isEmpty {
            let url = URL(fileURLWithPath: env, isDirectory: true)
            return isTheme(url) ? url : nil
        }
        var candidates: [URL] = []
        if let resources = Bundle.main.resourceURL { candidates.append(resources.appendingPathComponent("theme")) }
        if let exe = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent() {
            candidates.append(exe.appendingPathComponent("theme"))
            candidates.append(exe.appendingPathComponent("../Resources/theme").standardizedFileURL)
        }
        return candidates.first(where: isTheme)
    }

    private static let nineSlice = ["nw", "n", "ne", "w", "c", "e", "sw", "s", "se"]

    /// Every file of the theme: where it is in the resources, and where it goes under /ventoy/theme.
    static func assetFiles(language: Lang) -> [(source: String, destination: String)] {
        var files: [(String, String)] = [
            ("background.png", "background.png"),
            ("footer_\(language.rawValue).png", "footer.png"),
            ("fonts/Inter-SemiBold-26.pf2", "fonts/Inter-SemiBold-26.pf2"),
            ("icons/windows.png", "icons/windows.png"),
            ("icons/linux.png", "icons/linux.png"),
            ("icons/tools.png", "icons/tools.png"),
            ("icons/folder.png", "icons/vtoydir.png"),
            ("icons/back.png", "icons/vtoyret.png"),
        ]
        for name in ["vtoyiso", "vtoyimg", "vtoywim", "vtoyvhd", "vtoyefi", "vtoyvtoy"] {
            files.append(("icons/iso.png", "icons/\(name).png"))
        }
        for style in ["item", "select", "slider", "track"] {
            for part in nineSlice { files.append(("\(style)_\(part).png", "\(style)_\(part).png")) }
        }
        return files
    }

    /// The theme.txt. Its numbers match scripts/theme/main.swift, which paints the background around them.
    static func themeText() -> String {
        """
        # The BootStick boot menu, based on Ventoy. Written by BootStick (see /ventoy/ventoy.json, "theme").
        desktop-image: "background.png"
        desktop-color: "#050A18"
        title-text: " "
        title-color: "#FFFFFF"
        message-color: "#DCE3F8"
        message-bg-color: "#0B1030"

        + boot_menu {
          left = 18%
          top = 23%
          width = 64%
          height = 55%
          item_font = "\(fontName)"
          selected_item_font = "\(fontName)"
          item_color = "#DCE3F8"
          selected_item_color = "#FFFFFF"
          icon_width = 44
          icon_height = 44
          item_height = 80
          item_padding = 26
          item_icon_space = 20
          item_spacing = 4
          item_pixmap_style = "item_*.png"
          selected_item_pixmap_style = "select_*.png"
          scrollbar = true
          scrollbar_width = 10
          scrollbar_frame = "track_*.png"
          scrollbar_thumb = "slider_*.png"
        }

        + image {
          file = "footer.png"
          left = 4%
          top = 92%
          width = 92%
          height = 6%
        }

        + progress_bar {
          id = "__timeout__"
          text = "@TIMEOUT_NOTIFICATION_SHORT@"
          left = 80%
          width = 18%
          top = 3%
          text_color = "#9BE7FF"
          bar_style = "*"
          highlight_style = "*"
        }

        # Ventoy's mode indicators: they only show while the mode is on
        + hbox {
          left = 18%
          top = 88%
          width = 10%
          height = 25
          + label { text = "@VTOY_MEM_DISK@" color = "#FF9E9E" align = "left" }
        }
        + hbox {
          left = 18%+170
          top = 88%
          width = 10%
          height = 25
          + label { text = "@VTOY_ISO_RAW@" color = "#FF9E9E" align = "left" }
        }
        + hbox {
          left = 18%+340
          top = 88%
          width = 10%
          height = 25
          + label { text = "@VTOY_GRUB2_MODE@" color = "#FF9E9E" align = "left" }
        }
        + hbox {
          left = 18%+510
          top = 88%
          width = 10%
          height = 25
          + label { text = "@VTOY_WIMBOOT_MODE@" color = "#FF9E9E" align = "left" }
        }
        + hbox {
          left = 18%+680
          top = 88%
          width = 10%
          height = 25
          + label { text = "@VTOY_ISO_UEFI_DRV@" color = "#FF9E9E" align = "left" }
        }

        """
    }

    // MARK: - Applying it

    /// Writes the theme to the stick's data volume and points ventoy.json at it. `volume` is the mounted data
    /// partition. Existing ventoy.json content is kept; only the sections named above are set.
    @discardableResult
    static func apply(to volume: URL, language: Lang = .current) throws -> Summary {
        guard let resources = resourceDirectory() else { throw Failure.resourcesMissing }
        // read ventoy.json first: one that cannot be parsed stops everything before a file is written
        var config = try VentoyConfig.load(volume: volume)
        let fm = FileManager.default
        let target = volume.appendingPathComponent(directory, isDirectory: true)
        var count = 0
        do {
            try? fm.removeItem(at: target)
            for (source, destination) in assetFiles(language: language) {
                let data = try Data(contentsOf: resources.appendingPathComponent(source))
                let url = target.appendingPathComponent(destination)
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url)
                count += 1
            }
            try Data(themeText().utf8).write(to: target.appendingPathComponent("theme.txt"))
            count += 1
        } catch {
            throw Failure.io(error.localizedDescription)
        }

        var theme = config.theme ?? Theme()
        theme.files = StringOrList([themeFile])
        theme.defaultFile = nil
        theme.resolutionFit = nil
        theme.gfxmode = gfxmode
        theme.displayMode = "GUI"
        theme.left = hiddenPosition
        theme.top = hiddenPosition
        theme.fonts = [fontPath]
        config.theme = theme
        mergeMenuClasses(into: &config)
        let lines = updateInfoLines(in: &config, volume: volume, language: language, placeTips: true)
        try config.save(to: volume)
        removeAppleDoubleFiles(under: volume.appendingPathComponent("ventoy", isDirectory: true))
        return Summary(files: count, infoLines: lines)
    }

    /// Rewrites the one-line facts for every image on the stick. Lines the person wrote by hand are kept.
    /// Returns the number of generated lines. Does nothing (returns nil) on a volume that is not a Ventoy stick.
    @discardableResult
    static func refreshInfo(on volume: URL, language: Lang = .current) throws -> Int? {
        guard FileManager.default.fileExists(atPath: volume.appendingPathComponent("ventoy").path) else { return nil }
        var config = try VentoyConfig.load(volume: volume)
        let lines = updateInfoLines(in: &config, volume: volume, language: language, placeTips: false)
        try config.save(to: volume)
        removeAppleDoubleFiles(under: volume.appendingPathComponent("ventoy", isDirectory: true))
        return lines
    }

    /// Takes the BootStick look off again: the theme folder, and the ventoy.json entries this file added.
    static func remove(from volume: URL) throws {
        try? FileManager.default.removeItem(at: volume.appendingPathComponent(directory, isDirectory: true))
        var config = try VentoyConfig.load(volume: volume)
        if let theme = config.theme, theme.files.items == [themeFile] { config.theme = nil }
        let ours = Set(menuClasses.map { "\($0.key)\u{0}\($0.value)" })
        if case .array(let classes)? = config.other["menu_class"] {
            let kept = classes.filter { entry in
                guard case .object(let o) = entry, case .string(let k)? = o["key"], case .string(let c)? = o["class"]
                else { return true }
                return !ours.contains("\(k)\u{0}\(c)")
            }
            config.other["menu_class"] = kept.isEmpty ? nil : .array(kept)
        }
        if case .object(var tip)? = config.other["menu_tip"] {
            if case .array(let tips)? = tip["tips"] {
                let kept = tips.filter { entry in
                    guard case .object(let o) = entry, case .string(let text)? = o["tip"] else { return true }
                    return !isGenerated(text)
                }
                tip["tips"] = .array(kept)
                if kept.isEmpty, tip["left"] == .string(tipLeft), tip["top"] == .string(tipTop),
                    tip["color"] == .string(tipColor)
                {
                    config.other["menu_tip"] = nil
                } else {
                    config.other["menu_tip"] = .object(tip)
                }
            }
        }
        try config.save(to: volume)
    }

    /// On exFAT, macOS keeps the extended attributes it puts on a new file (a provenance mark) in a hidden "._name"
    /// file next to it. Nothing here needs them, and they would only litter the stick for other systems to see.
    static func removeAppleDoubleFiles(under directory: URL) {
        for entry in rawEntries(of: directory.path) {
            let path = directory.path + "/" + entry.name
            if entry.name.hasPrefix("._") {
                unlink(path)
            } else if entry.isDirectory {
                removeAppleDoubleFiles(under: URL(fileURLWithPath: path, isDirectory: true))
            }
        }
    }

    /// The names in a folder as the file system has them. (Foundation hides the "._" files from its own listings,
    /// which is exactly what this needs to see.)
    static func rawEntries(of path: String) -> [(name: String, isDirectory: Bool)] {
        guard let dir = opendir(path) else { return [] }
        defer { closedir(dir) }
        var entries: [(String, Bool)] = []
        while let entry = readdir(dir) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            entries.append((name, entry.pointee.d_type == UInt8(DT_DIR)))
        }
        return entries
    }

    // MARK: - menu_class: an icon per kind of image

    /// File-name keywords (Ventoy matches them as case-sensitive substrings, earlier entries first) and the class that
    /// picks the icon /ventoy/theme/icons/<class>.png.
    static let menuClasses: [(key: String, value: String)] = {
        func variants(_ words: [String], _ cls: String) -> [(key: String, value: String)] {
            words.flatMap { [($0, cls), ($0.prefix(1).uppercased() + $0.dropFirst(), cls)] }
        }
        return [("WinPE", "windows"), ("Win", "windows"), ("windows", "windows")]
            + variants(
                [
                    "gparted", "memtest", "clonezilla", "rescue", "hiren", "shredos", "partedmagic", "netboot", "diag",
                ], "tools")
            + variants(
                [
                    "ubuntu", "kubuntu", "xubuntu", "lubuntu", "debian", "arch", "manjaro", "endeavouros", "fedora",
                    "centos", "rocky", "alma", "redhat", "opensuse", "suse", "mint", "kali", "parrot", "pop-os",
                    "pop_os",
                    "zorin", "elementary", "nixos", "gentoo", "slackware", "alpine", "tails", "antix", "deepin",
                    "solus",
                    "garuda", "puppy", "mx-", "linux",
                ], "linux")
    }()

    private static func mergeMenuClasses(into config: inout VentoyConfig) {
        var entries: [JSONValue]
        switch config.other["menu_class"] {
        case .array(let existing)?: entries = existing
        case nil: entries = []
        default: return  // something else is there: leave it alone
        }
        var present = Set<String>()
        for case .object(let o) in entries {
            if case .string(let k)? = o["key"], case .string(let c)? = o["class"] { present.insert("\(k)\u{0}\(c)") }
        }
        for (key, cls) in menuClasses where !present.contains("\(key)\u{0}\(cls)") {
            entries.append(.object(["key": .string(key), "class": .string(cls)]))
        }
        config.other["menu_class"] = .array(entries)
    }

    // MARK: - menu_tip: one line of facts per image

    /// "x64  ·  ISO  ·  5.42 GB  ·  modified 2026-11-12"
    static func infoLine(name: String, bytes: UInt64, modified: Date?, language: Lang) -> String {
        var parts: [String] = []
        if let arch = architecture(inName: name) { parts.append(arch) }
        parts.append(URL(fileURLWithPath: name).pathExtension.uppercased())
        parts.append(sizeText(bytes))
        if let modified {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = language == .en ? "yyyy-MM-dd" : "dd/MM/yyyy"
            parts.append("\(L.themeModified.resolve(language)) \(formatter.string(from: modified))")
        }
        return parts.joined(separator: tipSeparator)
    }

    /// x64, x86 or arm64 when the file name says so.
    static func architecture(inName name: String) -> String? {
        let n = name.lowercased()
        if n.contains("arm64") || n.contains("aarch64") { return "arm64" }
        for word in ["x86_64", "x86-64", "amd64", "x64", "win64", "64bit", "64-bit"] where n.contains(word) {
            return "x64"
        }
        for word in ["i386", "i486", "i586", "i686", "x86", "32bit", "32-bit"] where n.contains(word) { return "x86" }
        return nil
    }

    static func sizeText(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        if value >= 1e9 { return String(format: "%.2f GB", value / 1e9) }
        if value >= 1e6 { return String(format: "%.0f MB", value / 1e6) }
        return String(format: "%.0f KB", max(value / 1e3, 1))
    }

    /// True for a line this file would have written (so a line the person typed is never replaced).
    static func isGenerated(_ text: String) -> Bool {
        text.range(
            of: #"^(?:(?:x64|x86|arm64)  ·  )?[A-Z0-9]{2,5}  ·  [0-9]+(?:[.,][0-9]+)? [KMG]B(?:  ·  .+)?$"#,
            options: .regularExpression) != nil
    }

    /// Sets "menu_tip": drops the generated lines, adds one for each image now on the stick (unless the person wrote
    /// a line for it), and puts the text where the theme leaves room for it.
    private static func updateInfoLines(
        in config: inout VentoyConfig, volume: URL, language: Lang, placeTips: Bool
    ) -> Int {
        var tip: [String: JSONValue] = [:]
        if case .object(let existing)? = config.other["menu_tip"] { tip = existing }
        var kept: [JSONValue] = []
        var handwritten = Set<String>()
        if case .array(let tips)? = tip["tips"] {
            for entry in tips {
                if case .object(let o) = entry, case .string(let text)? = o["tip"], isGenerated(text) { continue }
                kept.append(entry)
                if case .object(let o) = entry, case .string(let image)? = o["image"] { handwritten.insert(image) }
            }
        }
        var generated = 0
        for path in VentoyConfig.discoverImages(in: volume) where generated < maxInfoLines {
            guard !handwritten.contains(path) else { continue }
            let url = volume.appendingPathComponent(String(path.dropFirst()))
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                let size = values.fileSize
            else { continue }
            let text = infoLine(
                name: url.lastPathComponent, bytes: UInt64(size), modified: values.contentModificationDate,
                language: language)
            kept.append(.object(["image": .string(path), "tip": .string(text)]))
            generated += 1
        }
        if placeTips || tip["left"] == nil { tip["left"] = .string(tipLeft) }
        if placeTips || tip["top"] == nil { tip["top"] = .string(tipTop) }
        if placeTips || tip["color"] == nil { tip["color"] = .string(tipColor) }
        tip["tips"] = .array(kept)
        config.other["menu_tip"] = kept.isEmpty ? nil : .object(tip)
        return generated
    }
}
