import Foundation
import ImageIO

private func pngSize(_ url: URL) -> (Int, Int)? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
        let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int
    else { return nil }
    return (w, h)
}

private func resources() throws -> URL {
    guard let dir = BootTheme.resourceDirectory() else {
        throw TestFailure(description: "Resources/theme not found (BOOTSTICK_THEME_DIR is set by scripts/test.sh)")
    }
    return dir
}

/// A folder that looks like a stick's data volume: /ventoy exists, plus the given images (path → size, modified).
private func fakeStick(images: [String: Int] = [:], ventoyJSON: String? = nil) throws -> URL {
    let dir = try makeTempDir("bootstick-theme")
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("ventoy"), withIntermediateDirectories: true)
    for (path, size) in images {
        let url = dir.appendingPathComponent(String(path.dropFirst()))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: size).write(to: url)
    }
    if let ventoyJSON { try Data(ventoyJSON.utf8).write(to: VentoyConfig.fileURL(in: dir)) }
    return dir
}

private func loadConfig(_ dir: URL) throws -> VentoyConfig { try VentoyConfig.load(volume: dir) }

private func tips(_ config: VentoyConfig) -> [String: String] {
    guard case .object(let menuTip)? = config.other["menu_tip"], case .array(let list)? = menuTip["tips"] else {
        return [:]
    }
    var result: [String: String] = [:]
    for case .object(let o) in list {
        if case .string(let image)? = o["image"], case .string(let tip)? = o["tip"] { result[image] = tip }
    }
    return result
}

func registerBootThemeTests() {
    test("theme: every file theme.txt names is one the theme writes") {
        let destinations = Set(BootTheme.assetFiles(language: .en).map { $0.destination })
        let text = BootTheme.themeText()
        var names: [String] = []
        for line in text.split(separator: "\n") {
            guard let open = line.firstIndex(of: "\""),
                let close = line[line.index(after: open)...].firstIndex(of: "\"")
            else { continue }
            let value = String(line[line.index(after: open)..<close])
            if line.contains("file =") || line.contains("desktop-image") || line.contains("pixmap_style")
                || line.contains("scrollbar_")
            {
                names.append(value)
            }
        }
        try expect(names.count >= 6, "found only \(names)")
        for name in names {
            if name.contains("*") {
                for part in ["nw", "n", "ne", "w", "c", "e", "sw", "s", "se"] {
                    let file = name.replacingOccurrences(of: "*", with: part)
                    try expect(destinations.contains(file), "\(file) is not written")
                }
            } else {
                try expect(destinations.contains(name), "\(name) is not written")
            }
        }
        try expect(text.contains("item_font = \"\(BootTheme.fontName)\""))
        try expect(BootTheme.fontPath.hasSuffix("fonts/Inter-SemiBold-26.pf2"))
    }

    test("theme: the generated resources are all there, with the sizes the layout expects") {
        let dir = try resources()
        for lang in Lang.allCases {
            for (source, _) in BootTheme.assetFiles(language: lang) {
                try expect(
                    FileManager.default.fileExists(atPath: dir.appendingPathComponent(source).path), "missing \(source)"
                )
            }
            let footer = pngSize(dir.appendingPathComponent("footer_\(lang.rawValue).png"))
            try expect(footer?.0 == 1766 && footer?.1 == 65, "footer \(lang): \(String(describing: footer))")
        }
        let bg = pngSize(dir.appendingPathComponent("background.png"))
        try expect(bg?.0 == 1920 && bg?.1 == 1080, "background: \(String(describing: bg))")
        // an item is 80 px tall: the corner pieces and the stretched middle of a card add up to it
        for style in ["item", "select"] {
            let nw = pngSize(dir.appendingPathComponent("\(style)_nw.png")),
                w = pngSize(dir.appendingPathComponent("\(style)_w.png"))
            let sw = pngSize(dir.appendingPathComponent("\(style)_sw.png"))
            try expect((nw?.1 ?? 0) + (w?.1 ?? 0) + (sw?.1 ?? 0) == 80, "\(style) is not 80 px tall")
        }
    }

    test("theme: the Inter bitmap font is a well-formed PF2 file with the glyphs a menu needs") {
        let data = [UInt8](try Data(contentsOf: try resources().appendingPathComponent("fonts/Inter-SemiBold-26.pf2")))
        func be32(_ o: Int) -> Int {
            Int(data[o]) << 24 | Int(data[o + 1]) << 16 | Int(data[o + 2]) << 8 | Int(data[o + 3])
        }
        func be16(_ o: Int) -> Int { Int(data[o]) << 8 | Int(data[o + 1]) }
        var o = 0
        var sections: [String: Range<Int>] = [:]
        while o + 8 <= data.count {
            let tag = String(decoding: data[o..<o + 4], as: UTF8.self)
            let len = be32(o + 4)
            let end = tag == "DATA" ? data.count : o + 8 + len
            try expect(end <= data.count, "\(tag) runs past the end")
            sections[tag] = (o + 8)..<end
            if tag == "DATA" { break }
            o = end
        }
        try expectEqual(String(decoding: data[sections["FILE"]!], as: UTF8.self), "PFF2")
        try expectEqual(String(decoding: data[sections["NAME"]!].dropLast(), as: UTF8.self), BootTheme.fontName)
        let chix = sections["CHIX"]!
        try expectEqual(chix.count % 9, 0)
        var codePoints = Set<Int>()
        var previous = -1
        for k in 0..<chix.count / 9 {
            let e = chix.lowerBound + k * 9
            let cp = be32(e), offset = be32(e + 5)
            try expect(cp > previous, "code points must be ascending")
            previous = cp
            codePoints.insert(cp)
            let width = be16(offset), height = be16(offset + 2)
            try expect(offset + 10 + (width * height + 7) / 8 <= data.count, "glyph \(cp) runs past the end")
        }
        for ch in "AaZz09 .-_()çãéÁ".unicodeScalars {
            try expect(codePoints.contains(Int(ch.value)), "no glyph for \(ch)")
        }
        try expectEqual(be16(sections["PTSZ"]!.lowerBound), 26)
    }

    test("theme: apply writes the files and the ventoy.json sections, keeping what was there") {
        let stick = try fakeStick(
            images: ["/ISO/Win11_25H2_x64.iso": 5_000_000, "/ubuntu-24.04-desktop-amd64.iso": 2_500_000],
            ventoyJSON: """
                {"control":[{"VTOY_DEFAULT_SEARCH_ROOT":"/ISO"}],
                 "menu_class":[{"key":"mine","class":"mine"}],
                 "menu_tip":{"tips":[{"image":"/ISO/Win11_25H2_x64.iso","tip":"My note"}]},
                 "persistence":[{"image":"/u.iso","backend":"/p.dat"}],
                 "some_future_key":{"a":1}}
                """)
        defer { try? FileManager.default.removeItem(at: stick) }
        let summary = try BootTheme.apply(to: stick, language: .pt)
        try expect(summary.files > 40)
        try expectEqual(summary.infoLines, 1, "the Windows one has a handwritten line")
        let fm = FileManager.default
        for file in [
            "theme.txt", "background.png", "footer.png", "fonts/Inter-SemiBold-26.pf2", "icons/vtoyiso.png",
            "icons/vtoydir.png", "icons/vtoyret.png", "icons/windows.png", "select_e.png",
        ] {
            try expect(
                fm.fileExists(atPath: stick.appendingPathComponent("ventoy/theme/\(file)").path), "missing \(file)")
        }
        // the footer is the Portuguese one
        let footer = try Data(contentsOf: stick.appendingPathComponent("ventoy/theme/footer.png"))
        try expectEqual(footer, try Data(contentsOf: try resources().appendingPathComponent("footer_pt.png")))

        let config = try loadConfig(stick)
        try expectEqual(config.theme?.files.items, [BootTheme.themeFile])
        try expectEqual(config.theme?.fonts, [BootTheme.fontPath])
        try expectEqual(config.theme?.gfxmode, BootTheme.gfxmode)
        try expectEqual(config.theme?.left, BootTheme.hiddenPosition)
        try expectEqual(config.value(forRawKey: "VTOY_DEFAULT_SEARCH_ROOT"), "/ISO")
        try expectEqual(config.persistence.count, 1)
        try expect(config.other["some_future_key"] != nil, "an unknown section was dropped")
        guard case .array(let classes)? = config.other["menu_class"], case .object(let first)? = classes.first else {
            throw TestFailure(description: "no menu_class")
        }
        try expectEqual(first["key"], .string("mine"), "the person's own entry must stay first (it has priority)")
        try expect(classes.count > 40)
        let lines = tips(config)
        try expectEqual(lines["/ISO/Win11_25H2_x64.iso"], "My note")
        let ubuntu = lines["/ubuntu-24.04-desktop-amd64.iso"] ?? ""
        try expect(ubuntu.hasPrefix("x64  ·  ISO  ·  2 MB  ·  modificado "), ubuntu)
        try expect(
            ubuntu.range(of: #"\d{2}/\d{2}/\d{4}$"#, options: .regularExpression) != nil,
            "pt dates are dd/MM/yyyy: \(ubuntu)")
        guard case .object(let tip)? = config.other["menu_tip"] else { throw TestFailure(description: "no menu_tip") }
        try expectEqual(tip["left"], .string(BootTheme.tipLeft))
        try expectEqual(tip["top"], .string(BootTheme.tipTop))
    }

    test("theme: applying twice changes nothing, and the result is the file the config editor accepts") {
        let stick = try fakeStick(images: ["/a-amd64.iso": 3_000_000])
        defer { try? FileManager.default.removeItem(at: stick) }
        try BootTheme.apply(to: stick, language: .en)
        let once = try Data(contentsOf: VentoyConfig.fileURL(in: stick))
        try BootTheme.apply(to: stick, language: .en)
        try expectEqual(try Data(contentsOf: VentoyConfig.fileURL(in: stick)), once)
        try expect(try loadConfig(stick).validate().filter { $0.severity == .error }.isEmpty)
        try expectEqual(try loadConfig(stick).other["menu_class"].map { _ in true }, true)
    }

    test("theme: image facts - architecture, size and date text") {
        let cases: [(String, String?)] = [
            ("Win11_25H2_English_x64.iso", "x64"), ("archlinux-2026.11.01-x86_64.iso", "x64"),
            ("debian-13.1.0-amd64-netinst.iso", "x64"), ("Rescuezilla-2.6-64bit.iso", "x64"),
            ("ubuntu-24.04-live-server-arm64.iso", "arm64"), ("alpine-aarch64.iso", "arm64"),
            ("slackware-i686.iso", "x86"), ("old-32bit.iso", "x86"), ("x86.iso", "x86"), ("mystery.iso", nil),
        ]
        for (name, arch) in cases { try expectEqual(BootTheme.architecture(inName: name), arch, name) }
        try expectEqual(BootTheme.sizeText(5_420_000_000), "5.42 GB")
        try expectEqual(BootTheme.sizeText(812_000_000), "812 MB")
        try expectEqual(BootTheme.sizeText(500), "1 KB")
        let date = Date(timeIntervalSince1970: 1_794_000_000)  // late 2026
        let en = BootTheme.infoLine(name: "a-x64.iso", bytes: 5_420_000_000, modified: date, language: .en)
        try expect(en.hasPrefix("x64  ·  ISO  ·  5.42 GB  ·  modified 20"), en)
        try expect(BootTheme.isGenerated(en))
        let es = BootTheme.infoLine(name: "b.img", bytes: 900_000, modified: nil, language: .es)
        try expectEqual(es, "IMG  ·  900 KB")
        try expect(BootTheme.isGenerated(es))
        for text in ["My favourite", "Windows 11 (the work one)", "ISO", "x64 only"] {
            try expect(!BootTheme.isGenerated(text), text)
        }
    }

    test("theme: refresh adds new images, drops gone ones, never touches what the person wrote") {
        let stick = try fakeStick(images: ["/one.iso": 1_000_000, "/two.iso": 2_000_000])
        defer { try? FileManager.default.removeItem(at: stick) }
        try BootTheme.apply(to: stick, language: .en)
        try expectEqual(tips(try loadConfig(stick)).count, 2)
        try FileManager.default.removeItem(at: stick.appendingPathComponent("two.iso"))
        try Data(count: 3_000_000).write(to: stick.appendingPathComponent("three.iso"))
        var config = try loadConfig(stick)
        guard case .object(var tip)? = config.other["menu_tip"], case .array(var list)? = tip["tips"] else {
            throw TestFailure(description: "no tips")
        }
        list.append(.object(["image": .string("/gone.iso"), "tip": .string("Written by hand")]))
        tip["tips"] = .array(list)
        config.other["menu_tip"] = .object(tip)
        try config.save(to: stick)

        try expectEqual(try BootTheme.refreshInfo(on: stick, language: .en), 2)  // one.iso and three.iso
        let after = tips(try loadConfig(stick))
        try expectEqual(Set(after.keys), ["/one.iso", "/three.iso", "/gone.iso"])
        try expectEqual(after["/gone.iso"], "Written by hand")
        try expect(after["/three.iso"]?.contains("3 MB") == true)
    }

    test("theme: AppleDouble sidecar files under /ventoy are removed, others are not") {
        let stick = try fakeStick(); defer { try? FileManager.default.removeItem(at: stick) }
        let fm = FileManager.default
        try fm.createDirectory(
            at: stick.appendingPathComponent("ventoy/theme/icons"), withIntermediateDirectories: true)
        for name in [
            "ventoy/._ventoy.json", "ventoy/theme/._a.png", "ventoy/theme/icons/._b.png", "ventoy/theme/keep.png",
        ] {
            try Data("x".utf8).write(to: stick.appendingPathComponent(name))
        }
        try Data("x".utf8).write(to: stick.appendingPathComponent("._outside"))
        BootTheme.removeAppleDoubleFiles(under: stick.appendingPathComponent("ventoy"))
        for gone in ["ventoy/._ventoy.json", "ventoy/theme/._a.png", "ventoy/theme/icons/._b.png"] {
            try expect(access(stick.appendingPathComponent(gone).path, F_OK) != 0, "\(gone) is still there")
        }
        try expect(fm.fileExists(atPath: stick.appendingPathComponent("ventoy/theme/keep.png").path))
        try expect(access(stick.appendingPathComponent("._outside").path, F_OK) == 0, "only /ventoy is cleaned")
    }

    test("theme: refresh on a folder that is not a Ventoy stick does nothing") {
        let dir = try makeTempDir("bootstick-notastick"); defer { try? FileManager.default.removeItem(at: dir) }
        try expectEqual(try BootTheme.refreshInfo(on: dir, language: .en), nil)
        try expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("ventoy").path))
    }

    test("theme: remove takes out what apply added and nothing else") {
        let stick = try fakeStick(
            images: ["/x.iso": 1_000_000],
            ventoyJSON:
                #"{"control":[{"VTOY_MENU_TIMEOUT":"5"}],"menu_class":[{"key":"mine","class":"mine"}],"password":{"menupwd":"abc"}}"#
        )
        defer { try? FileManager.default.removeItem(at: stick) }
        try BootTheme.apply(to: stick, language: .en)
        try BootTheme.remove(from: stick)
        try expect(!FileManager.default.fileExists(atPath: stick.appendingPathComponent("ventoy/theme").path))
        let config = try loadConfig(stick)
        try expect(config.theme == nil)
        try expect(config.other["menu_tip"] == nil)
        try expectEqual(config.value(forRawKey: "VTOY_MENU_TIMEOUT"), "5")
        try expect(config.other["password"] != nil)
        guard case .array(let classes)? = config.other["menu_class"] else {
            throw TestFailure(description: "menu_class lost")
        }
        try expectEqual(classes.count, 1)
    }

    test("theme: a ventoy.json that cannot be parsed stops apply before any file is written") {
        let stick = try fakeStick(ventoyJSON: "{ \"control\": [ // a comment\n ] }")
        defer { try? FileManager.default.removeItem(at: stick) }
        try expectThrows { try BootTheme.apply(to: stick, language: .en) }
        try expect(!FileManager.default.fileExists(atPath: stick.appendingPathComponent("ventoy/theme").path))
    }

    test("theme: without the generated files, apply says so") {
        let empty = try makeTempDir("bootstick-noresources"); defer { try? FileManager.default.removeItem(at: empty) }
        let saved = ProcessInfo.processInfo.environment["BOOTSTICK_THEME_DIR"]
        setenv("BOOTSTICK_THEME_DIR", empty.path, 1)
        defer { if let saved { setenv("BOOTSTICK_THEME_DIR", saved, 1) } else { unsetenv("BOOTSTICK_THEME_DIR") } }
        let stick = try fakeStick(); defer { try? FileManager.default.removeItem(at: stick) }
        try expectThrows { try BootTheme.apply(to: stick, language: .en) }
        try expect(BootTheme.Failure.resourcesMissing.errorDescription?.isEmpty == false)
    }

    test("theme: the command line applies, refreshes and refuses a folder that is not a stick") {
        let stick = try fakeStick(images: ["/a.iso": 1_000_000]);
        defer { try? FileManager.default.removeItem(at: stick) }
        try expectEqual(CLI.run(["bootstick", "theme", stick.path, "--language", "pt"]), 0)
        try expect(FileManager.default.fileExists(atPath: stick.appendingPathComponent("ventoy/theme/theme.txt").path))
        try expectEqual(CLI.run(["bootstick", "theme", stick.path, "--refresh"]), 0)
        try expectEqual(CLI.run(["bootstick", "theme", stick.path, "--remove"]), 0)
        try expect(!FileManager.default.fileExists(atPath: stick.appendingPathComponent("ventoy/theme").path))
        let other = try makeTempDir("bootstick-plain"); defer { try? FileManager.default.removeItem(at: other) }
        try expectEqual(CLI.run(["bootstick", "theme", other.path]), 64)
        try expectEqual(CLI.run(["bootstick", "theme"]), 64)
    }

    test("theme: the menu_class keywords map to icons the theme has") {
        let provided = Set(BootTheme.assetFiles(language: .en).map { $0.destination })
        for (_, cls) in BootTheme.menuClasses {
            try expect(provided.contains("icons/\(cls).png"), "no icon for class \(cls)")
        }
        let keys = BootTheme.menuClasses.map { "\($0.key)|\($0.value)" }
        try expectEqual(Set(keys).count, keys.count, "duplicate entries")
    }
}
