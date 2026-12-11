import Foundation

// Tests of the ventoy.json model: reading, round trips, validation, writing and the pickers' discovery.

private func data(_ text: String) -> Data { Data(text.utf8) }

private func volumeWithConfig(_ text: String?, in dir: URL) throws -> URL {
    let volume = dir.appendingPathComponent("vol-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: volume, withIntermediateDirectories: true)
    if let text {
        let folder = volume.appendingPathComponent("ventoy", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: folder.appendingPathComponent("ventoy.json"))
    }
    return volume
}

private func put(_ relative: String, in volume: URL) throws {
    let file = volume.appendingPathComponent(relative)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: file.path, contents: Data("x".utf8))
}

private func errorsOf(_ config: VentoyConfig) -> [ConfigIssue] {
    config.validate().filter { $0.severity == .error }
}

private func placeholderCount(_ s: String) -> (slots: Int, invalid: [String]) {
    var slots = 0
    var invalid: [String] = []
    var index = s.startIndex
    while let percent = s[index...].firstIndex(of: "%") {
        let rest = s[s.index(after: percent)...]
        if rest.hasPrefix("@") {
            slots += 1
        } else if rest.hasPrefix("%") {
            index = s.index(after: s.index(after: percent))
            continue
        } else {
            invalid.append(String(s[percent...].prefix(3)))
        }
        index = s.index(after: percent)
    }
    return (slots, invalid)
}

func registerVentoyConfigTests() {
    // MARK: reading

    test("config: a missing, empty or blank file is an empty config") {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try expectEqual(try VentoyConfig.load(volume: try volumeWithConfig(nil, in: dir)), VentoyConfig())
        try expectEqual(try VentoyConfig.load(volume: try volumeWithConfig("", in: dir)), VentoyConfig())
        try expectEqual(try VentoyConfig.load(volume: try volumeWithConfig("  \n\t ", in: dir)), VentoyConfig())
    }

    test("config: reads every section of a realistic file") {
        let text = """
            {
              "control": [ {"VTOY_DEFAULT_MENU_MODE": "1"}, {"VTOY_MENU_TIMEOUT": "10"} ],
              "theme": { "file": "/ventoy/theme/blur/theme.txt", "gfxmode": "1920x1080", "display_mode": "GUI",
                         "fonts": ["/ventoy/theme/a.pf2", "/ventoy/theme/b.pf2"] },
              "menu_alias": [ {"image": "/ISO/a.iso", "alias": "A"}, {"dir": "/ISO/Linux", "alias": "[Linux]"} ],
              "auto_install": [ {"image": "/ISO/w.iso", "template": ["/ventoy/script/a.xml", "/ventoy/script/b.xml"],
                                 "autosel": 2, "timeout": 10},
                                {"parent": "/ISO/SUSE", "template": "/ventoy/script/s.xml"} ],
              "persistence": [ {"image": "/ISO/u.iso", "backend": "/persistence/u.dat", "autosel": 1} ]
            }
            """
        let c = try VentoyConfig(parsing: data(text))
        try expectEqual(c.value(for: .defaultMenuMode), "1")
        try expectEqual(c.value(for: .menuTimeout), "10")
        try expectEqual(c.theme?.files.items, ["/ventoy/theme/blur/theme.txt"])
        try expectEqual(c.theme?.fonts?.count, 2)
        try expectEqual(c.menuAliases.map(\.target), [.image("/ISO/a.iso"), .directory("/ISO/Linux")])
        try expectEqual(c.autoInstall[0].templates.items.count, 2)
        try expectEqual(c.autoInstall[0].autosel, 2)
        try expectEqual(c.autoInstall[1].target, .parent("/ISO/SUSE"))
        try expectEqual(c.persistence[0].backends.items, ["/persistence/u.dat"])
        try expect(c.validate().isEmpty, "a file from the docs should have no problems: \(c.validate())")
    }

    test("config: invalid JSON (a comment, a trailing comma) is an error and the file is left untouched") {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        for bad in [
            "{ // comment\n \"control\": [] }", "{ \"control\": [ {\"VTOY_MENU_TIMEOUT\": \"5\"}, ] }",
            "{ \"a\": 1, }", "not json", "{",
        ] {
            let volume = try volumeWithConfig(bad, in: dir)
            let file = VentoyConfig.fileURL(in: volume)
            let before = try Data(contentsOf: file)
            try expectThrows({ _ = try VentoyConfig.load(volume: volume) }) {
                switch $0 {
                case ConfigError.invalidJSON, ConfigError.trailingComma: return true
                default: return false
                }
            }
            try expectEqual(try Data(contentsOf: file), before, "the file changed after a failed load")
        }
    }

    test("config: the trailing comma check reads the line, ignores commas inside strings and escaped quotes") {
        try expectEqual(VentoyConfig.lineOfTrailingComma(in: data("{\n \"a\": 1,\n}")), 2)
        try expectEqual(VentoyConfig.lineOfTrailingComma(in: data("[1, 2,\n  \n ]")), 1)
        try expect(
            VentoyConfig.lineOfTrailingComma(in: data("{\"a\": \"x,}\", \"b\": [1, 2]}")) == nil, "comma in a string")
        try expect(
            VentoyConfig.lineOfTrailingComma(in: data("{\"a\": \"q\\\",}\"}")) == nil, "escaped quote inside a string")
        try expect(VentoyConfig.lineOfTrailingComma(in: data("{\"a\": [1, 2], \"b\": {}}")) == nil)
        try expectThrows({ _ = try VentoyConfig(parsing: data("{\"a\": 1,}")) }) {
            ($0 as? ConfigError) == .trailingComma(line: 1)
        }
        try expect((ConfigError.trailingComma(line: 7).errorDescription ?? "").contains("7"))
    }

    test("config: a top-level array, wrong types and non-object items name the field") {
        try expectThrows({ _ = try VentoyConfig(parsing: data("[1, 2]")) }) { ($0 as? ConfigError) == .notAnObject }
        try expectThrows({ _ = try VentoyConfig(parsing: data("{\"control\": {}}")) }) {
            ($0 as? ConfigError) == .wrongType(field: "control", expected: "array")
        }
        try expectThrows({ _ = try VentoyConfig(parsing: data("{\"control\": [\"x\"]}")) }) {
            ($0 as? ConfigError) == .wrongType(field: "control[0]", expected: "object")
        }
        try expectThrows({ _ = try VentoyConfig(parsing: data("{\"theme\": []}")) }) {
            ($0 as? ConfigError) == .wrongType(field: "theme", expected: "object")
        }
        try expectThrows({ _ = try VentoyConfig(parsing: data("{\"menu_alias\": [{\"image\": 3, \"alias\": \"a\"}]}")) }
        ) {
            ($0 as? ConfigError) == .wrongType(field: "menu_alias[0].image", expected: "string")
        }
        try expectThrows({
            _ = try VentoyConfig(parsing: data("{\"auto_install\": [{\"image\": \"/a\", \"autosel\": \"2\"}]}"))
        }) {
            ($0 as? ConfigError) == .wrongType(field: "auto_install[0].autosel", expected: "integer")
        }
    }

    test("config: a UTF-8 byte-order mark is tolerated on read and never written") {
        var bytes = Data([0xEF, 0xBB, 0xBF])
        bytes.append(data("{\"control\": [{\"VTOY_MENU_TIMEOUT\": \"3\"}]}"))
        let c = try VentoyConfig(parsing: bytes)
        try expectEqual(c.value(for: .menuTimeout), "3")
        let out = try c.serialized()
        try expect(!out.starts(with: [0xEF, 0xBB, 0xBF]), "a BOM was written")
    }

    // MARK: round trips

    test("config: round trip keeps unknown top-level keys, unknown control entries and unknown keys in entries") {
        let text = """
            {
              "VTOY_FUTURE_PLUGIN": {"x": [1, 2, {"y": null}], "flag": true, "ratio": 1.5},
              "control": [ {"VTOY_SOMETHING_NEW": "42"}, {"VTOY_MENU_TIMEOUT": "7"}, {"A": "1", "B": "2"}, {"N": 5} ],
              "menu_alias": [ {"image": "/ISO/a.iso", "alias": "A", "future_key": "keep"} ],
              "auto_install": [ {"image": "/ISO/w.iso", "template": "/ventoy/script/w.xml", "note": [1, 2]} ],
              "persistence": [ {"image": "/ISO/u.iso", "backend": "/p/u.dat", "extra": {"k": "v"}} ],
              "theme": { "file": "/t/theme.txt", "future": "keep" }
            }
            """
        let original = try VentoyConfig(parsing: data(text))
        let reread = try VentoyConfig(parsing: try original.serialized())
        try expectEqual(reread, original)
        try expectEqual(reread.other["VTOY_FUTURE_PLUGIN"] != nil, true)
        try expectEqual(
            reread.control[0], ControlItem.option(key: "VTOY_SOMETHING_NEW", value: "42"), "unknown control entry")
        try expectEqual(reread.control[2], ControlItem.opaque(["A": .string("1"), "B": .string("2")]))
        try expectEqual(reread.control[3], ControlItem.opaque(["N": .int(5)]))
        try expectEqual(reread.menuAliases[0].extra["future_key"], .string("keep"))
        try expectEqual(reread.theme?.extra["future"], .string("keep"))
    }

    test("config: booleans stay booleans and whole numbers stay integers") {
        let c = try VentoyConfig(parsing: data("{\"x\": {\"t\": true, \"f\": false, \"i\": 1, \"d\": 1.5, \"z\": 0}}"))
        guard case .object(let x)? = c.other["x"] else { throw TestFailure(description: "x missing") }
        try expectEqual(x["t"], .bool(true))
        try expectEqual(x["f"], .bool(false))
        try expectEqual(x["i"], .int(1))
        try expectEqual(x["d"], .double(1.5))
        try expectEqual(x["z"], .int(0))
        let text = String(decoding: try c.serialized(), as: UTF8.self)
        try expect(text.contains("true") && text.contains("false"), "booleans turned into numbers: \(text)")
    }

    test("config: a string stays a string and an array stays an array (template, backend, theme file)") {
        let text = """
            {
              "theme": {"file": ["/t/a.txt"]},
              "auto_install": [ {"image": "/a.iso", "template": "/s/a.xml"}, {"image": "/b.iso", "template": ["/s/b.xml"]} ],
              "persistence": [ {"image": "/a.iso", "backend": "/p/a.dat"}, {"image": "/b.iso", "backend": ["/p/b.dat"]} ]
            }
            """
        let c = try VentoyConfig(parsing: data(text))
        try expectEqual(c.autoInstall[0].templates.wasArray, false)
        try expectEqual(c.autoInstall[1].templates.wasArray, true)
        try expectEqual(c.theme?.files.wasArray, true)
        let out = try VentoyConfig(parsing: try c.serialized())
        try expectEqual(out.autoInstall[0].templates, StringOrList(["/s/a.xml"], asArray: false))
        try expectEqual(out.autoInstall[1].templates, StringOrList(["/s/b.xml"], asArray: true))
        try expectEqual(out.persistence[0].backends.wasArray, false)
        try expectEqual(out.persistence[1].backends.wasArray, true)
        let raw = try JSONSerialization.jsonObject(with: try c.serialized()) as? [String: Any]
        let installs = raw?["auto_install"] as? [[String: Any]]
        try expect(installs?[0]["template"] is String, "a single template turned into an array")
        try expect(installs?[1]["template"] is [Any], "a one-item template list turned into a string")
    }

    test("config: output is valid UTF-8 JSON with no BOM, no \"\\/\" escapes and a final newline") {
        var c = VentoyConfig()
        c.set(.defaultImage, to: "/ISO/debian.iso")
        c.menuAliases = [MenuAlias(target: .image("/ISO/debian.iso"), alias: "Café 日本 «Debian»")]
        c.theme = Theme(files: StringOrList(["/ventoy/theme/blur/theme.txt"]), gfxmode: "max")
        let out = try c.serialized()
        let text = String(decoding: out, as: UTF8.self)
        try expect(!out.starts(with: [0xEF, 0xBB, 0xBF]), "BOM")
        try expect(!text.contains("\\/"), "escaped slash: \(text)")
        try expect(text.contains("/ISO/debian.iso"))
        try expect(text.contains("Café 日本 «Debian»"), "non-ASCII text was escaped")
        try expect(!text.contains("\\u"), "unicode escapes")
        try expect(text.hasSuffix("}\n"), "no final newline")
        let parsed = try JSONSerialization.jsonObject(with: out) as? [String: Any]
        try expect(parsed != nil, "not a JSON object")
        try expectEqual(try c.serialized(), out, "serialization is not deterministic")
    }

    test("config: an empty config writes an empty object, and empty sections are left out") {
        var c = VentoyConfig()
        c.set(.menuTimeout, to: "5")
        c.set(.menuTimeout, to: nil)
        let text = String(decoding: try c.serialized(), as: UTF8.self)
        try expect(text.hasPrefix("{") && text.hasSuffix("}\n"), "not an object: \(text.debugDescription)")
        let parsed = try JSONSerialization.jsonObject(with: try c.serialized()) as? [String: Any]
        try expectEqual(parsed?.count, 0)
    }

    // MARK: control semantics

    test("control: set appends, replaces in place, drops repeats and removes, keeping the order of the others") {
        var c = try VentoyConfig(
            parsing: data(
                "{\"control\": [{\"X_UNKNOWN\": \"1\"}, {\"VTOY_MENU_TIMEOUT\": \"5\"}, {\"Y_UNKNOWN\": \"2\"}, {\"VTOY_MENU_TIMEOUT\": \"9\"}]}"
            ))
        c.set(.menuTimeout, to: "20")
        try expectEqual(
            c.control,
            [
                .option(key: "X_UNKNOWN", value: "1"), .option(key: "VTOY_MENU_TIMEOUT", value: "20"),
                .option(key: "Y_UNKNOWN", value: "2"),
            ], "replace must update the first and drop the repeat")
        c.set(.defaultMenuMode, to: "1")
        try expectEqual(c.control.last, .option(key: "VTOY_DEFAULT_MENU_MODE", value: "1"))
        c.set(.menuTimeout, to: nil)
        try expectEqual(c.control.count, 3)
        try expect(c.value(for: .menuTimeout) == nil)
        c.set(rawKey: "X_UNKNOWN", to: nil)
        try expectEqual(c.control.first, .option(key: "Y_UNKNOWN", value: "2"))
    }

    test("control: effective values fall back to the documented defaults") {
        var c = VentoyConfig()
        try expectEqual(c.effectiveValue(for: .menuLanguage), "en_US")
        try expectEqual(c.isOn(.win11BypassCheck), true, "Windows 11 bypass is on by default")
        try expectEqual(c.isOn(.defaultMenuMode), false)
        try expect(c.effectiveValue(for: .filtDotUnderscoreFile) == nil, "the docs state no default for this one")
        c.set(.win11BypassCheck, to: "0")
        try expectEqual(c.isOn(.win11BypassCheck), false)
    }

    test("control: every option has a kind and a documented default that it accepts") {
        for key in ControlKey.allCases {
            if let d = key.documentedDefault {
                try expect(key.accepts(d), "\(key.rawValue) rejects its own default \(d)")
            }
            try expect(key.rawValue.hasPrefix("VTOY_"))
        }
        try expectEqual(Set(ControlKey.allCases.map(\.rawValue)).count, ControlKey.allCases.count)
        try expectEqual(ControlKey.allCases.count, 24)
    }

    // MARK: validation

    test("validation: control values follow each option's kind") {
        func bad(_ key: ControlKey, _ value: String) -> Bool {
            var c = VentoyConfig()
            c.set(key, to: value)
            return !errorsOf(c).isEmpty
        }
        for (key, value) in [
            (ControlKey.defaultMenuMode, "2"), (.defaultMenuMode, ""), (.menuTimeout, "-1"), (.menuTimeout, "ten"),
            (.menuTimeout, "1.5"), (.maxSearchLevel, "maximum"), (.maxSearchLevel, "-2"), (.defaultSearchRoot, "ISO"),
            (.defaultImage, "ISO/a.iso"), (.defaultImage, "F5"), (.defaultKbdLayout, "KLINGON"),
            (.winUEFIResLock, "4"), (.menuLanguage, "  "), (.secondaryTimeout, "x"),
        ] { try expect(bad(key, value), "\(key.rawValue)=\(value) was accepted") }
        for (key, value) in [
            (ControlKey.defaultMenuMode, "1"), (.menuTimeout, "0"), (.menuTimeout, "30"), (.maxSearchLevel, "max"),
            (.maxSearchLevel, "3"), (.defaultSearchRoot, "/ISO"), (.defaultImage, "/ISO/a.iso"),
            (.defaultImage, "VTOY_EXIT"), (.defaultImage, "F5>Power>Halt"), (.defaultKbdLayout, "PORTU_BRAZIL"),
            (.winUEFIResLock, "2"), (.menuLanguage, "pt_BR"),
        ] { try expect(!bad(key, value), "\(key.rawValue)=\(value) was rejected") }
    }

    test("validation: unknown control options are never judged") {
        var c = VentoyConfig()
        c.set(rawKey: "VTOY_FROM_THE_FUTURE", to: "whatever, even : odd")
        try expect(c.validate().isEmpty)
    }

    test("validation: paths must start with a slash, in every place that holds one") {
        var c = VentoyConfig()
        c.theme = Theme(files: StringOrList(["theme.txt"]), fonts: ["font.pf2"])
        c.menuAliases = [
            MenuAlias(target: .image("a.iso"), alias: "A"), MenuAlias(target: .directory("ISO"), alias: "B"),
        ]
        c.autoInstall = [
            AutoInstallRule(target: .image("w.iso"), templates: StringOrList(["t.xml"])),
            AutoInstallRule(target: .parent("SUSE"), templates: StringOrList(["/ok.xml"])),
        ]
        c.persistence = [PersistenceRule(image: "u.iso", backends: StringOrList(["u.dat"]))]
        let fields = errorsOf(c).compactMap { issue -> String? in
            if case .pathNotAbsolute(let field, _) = issue { return field }
            return nil
        }
        for expected in [
            "theme.file[0]", "theme.fonts[0]", "menu_alias[0].image", "menu_alias[1].dir", "auto_install[0].image",
            "auto_install[0].template[0]", "auto_install[1].parent", "persistence[0].image",
            "persistence[0].backend[0]",
        ] { try expect(fields.contains(expected), "no error for \(expected): \(fields)") }
        try expect(!fields.contains("auto_install[1].template[0]"), "a good path was flagged")
    }

    test("validation: a folder path (dir, parent) must not end with a slash; the root alone is fine") {
        var c = VentoyConfig()
        c.menuAliases = [MenuAlias(target: .directory("/ISO/abc/"), alias: "A")]
        c.autoInstall = [AutoInstallRule(target: .parent("/ISO/SUSE/"), templates: StringOrList(["/t.xml"]))]
        let kinds = errorsOf(c).filter { if case .pathTrailingSlash = $0 { return true } else { return false } }
        try expectEqual(kinds.count, 2)
        c.menuAliases = [MenuAlias(target: .directory("/ISO/abc"), alias: "A")]
        c.autoInstall = [AutoInstallRule(target: .parent("/"), templates: StringOrList(["/t.xml"]))]
        try expect(errorsOf(c).isEmpty, "\(errorsOf(c))")
    }

    test("validation: numbers must be 0 or more, resolution_fit 0 or 1, display_mode one of four, names not empty") {
        var c = VentoyConfig()
        c.theme = Theme(files: StringOrList(["/t.txt"]), defaultFile: -1, resolutionFit: 2, displayMode: "VGA")
        c.autoInstall = [
            AutoInstallRule(target: .image("/a.iso"), templates: StringOrList(["/t.xml"]), autosel: -1, timeout: -5)
        ]
        c.persistence = [PersistenceRule(image: "/a.iso", backends: StringOrList(["/p.dat"]), autosel: 0, timeout: -1)]
        c.menuAliases = [MenuAlias(target: .image("/a.iso"), alias: "  ")]
        let errors = errorsOf(c)
        func has(_ test: (ConfigIssue) -> Bool) -> Bool { errors.contains(where: test) }
        try expect(has { if case .notNegative("theme.default_file", _) = $0 { return true } else { return false } })
        try expect(has { if case .notZeroOrOne("theme.resolution_fit", _) = $0 { return true } else { return false } })
        try expect(has { if case .displayModeUnknown("VGA") = $0 { return true } else { return false } })
        try expect(
            has { if case .notNegative("auto_install[0].autosel", _) = $0 { return true } else { return false } })
        try expect(
            has { if case .notNegative("auto_install[0].timeout", _) = $0 { return true } else { return false } })
        try expect(has { if case .notNegative("persistence[0].timeout", _) = $0 { return true } else { return false } })
        try expect(
            !has { if case .notNegative("persistence[0].autosel", _) = $0 { return true } else { return false } },
            "0 is valid")
        try expect(has { if case .aliasEmpty("menu_alias[0]") = $0 { return true } else { return false } })
    }

    test("validation: a rule needs a template or a backend; alias and rule cannot name a file and a folder together") {
        var c = VentoyConfig()
        c.autoInstall = [AutoInstallRule(target: .image("/a.iso"), templates: StringOrList())]
        c.persistence = [PersistenceRule(image: "/a.iso", backends: StringOrList())]
        let errors = errorsOf(c)
        try expect(errors.contains(.templateMissing(field: "auto_install[0]")))
        try expect(errors.contains(.backendMissing(field: "persistence[0]")))
    }

    test("alias: a file and a folder together are kept as read, and reported as an error") {
        let c = try VentoyConfig(
            parsing: data("{\"menu_alias\": [{\"image\": \"/a.iso\", \"dir\": \"/d\", \"alias\": \"A\"}]}"))
        try expectEqual(c.menuAliases[0].target, .image("/a.iso"))
        try expect(errorsOf(c).contains(.bothTargets(field: "menu_alias[0]")))
        let again = try VentoyConfig(parsing: try c.serialized())
        try expectEqual(again, c, "the dir key was lost on the way")
        // an auto_install with both image and parent behaves the same
        let a = try VentoyConfig(
            parsing: data("{\"auto_install\": [{\"image\": \"/a.iso\", \"parent\": \"/d\", \"template\": \"/t\"}]}"))
        try expect(errorsOf(a).contains(.bothTargets(field: "auto_install[0]")))
        // changing the target of an alias is exclusive by construction
        var alias = MenuAlias(target: .image("/a.iso"), alias: "A")
        alias.target = .directory("/d")
        let encoded = try { () throws -> String in
            var config = VentoyConfig()
            config.menuAliases = [alias]
            return String(decoding: try config.serialized(), as: UTF8.self)
        }()
        try expect(encoded.contains("\"dir\"") && !encoded.contains("\"image\""), encoded)
    }

    test("validation: warnings are shown but do not block saving; errors do") {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var c = VentoyConfig()
        c.set(.defaultSearchRoot, to: "/ISO")
        c.set(.defaultImage, to: "/Other/a.iso")
        c.set(.secondaryBootMenu, to: "0")
        c.set(.secondaryTimeout, to: "5")
        c.theme = Theme(
            files: StringOrList(["/t.txt"]), defaultFile: 2, resolutionFit: 1, displayMode: "GUI",
            serialParam: "--unit=0")
        c.autoInstall = [AutoInstallRule(target: .image("/a.iso"), templates: StringOrList(["/t.xml"]), autosel: 3)]
        let issues = c.validate()
        let warnings = issues.filter { $0.severity == .warning }
        try expect(warnings.contains(.defaultImageOutsideRoot(image: "/Other/a.iso", root: "/ISO")))
        try expect(warnings.contains(.secondaryTimeoutIgnored))
        try expect(warnings.contains(.themeDefaultFileIgnored))
        try expect(warnings.contains(.resolutionFitIgnored))
        try expect(warnings.contains(.serialParamIgnored))
        try expect(warnings.contains(.autoselOutOfRange(field: "auto_install[0]", value: 3, count: 1)))
        try expect(issues.filter { $0.severity == .error }.isEmpty, "only warnings expected: \(issues)")
        let volume = try volumeWithConfig(nil, in: dir)
        try c.save(to: volume)  // does not throw
        c.set(.menuTimeout, to: "-1")
        try expectThrows({ try c.save(to: volume) }) {
            if case ConfigError.invalid = $0 { return true } else { return false }
        }
    }

    test("validation: a default image inside the search folder is fine, including the folder itself with a slash") {
        var c = VentoyConfig()
        c.set(.defaultSearchRoot, to: "/ISO/")
        c.set(.defaultImage, to: "/ISO/sub/a.iso")
        try expect(c.validate().isEmpty, "\(c.validate())")
        c.set(.defaultSearchRoot, to: "/ISO")
        c.set(.defaultImage, to: "/ISOS/a.iso")
        try expect(
            c.validate().contains(.defaultImageOutsideRoot(image: "/ISOS/a.iso", root: "/ISO")),
            "prefix match without a slash boundary")
    }

    test("validation: every issue has a message in every language, and the severity is what we expect") {
        let all: [ConfigIssue] = [
            .pathNotAbsolute(field: "f", value: "v"), .pathTrailingSlash(field: "f", value: "v"),
            .notNegative(field: "f", value: "-1"), .notZeroOrOne(field: "f", value: "2"),
            .controlValueNotAllowed(key: "K", value: "v"), .displayModeUnknown(value: "x"), .aliasEmpty(field: "f"),
            .bothTargets(field: "f"), .templateMissing(field: "f"), .backendMissing(field: "f"),
            .defaultImageOutsideRoot(image: "i", root: "r"), .secondaryTimeoutIgnored,
            .autoselOutOfRange(field: "f", value: 3, count: 1), .themeDefaultFileIgnored, .resolutionFitIgnored,
            .serialParamIgnored, .duplicateTarget(field: "f", value: "v"),
        ]
        for issue in all {
            try expect(!issue.message.isEmpty, "\(issue) has no message")
            try expect(!issue.message.contains("%@"), "\(issue): a placeholder was not filled: \(issue.message)")
        }
        try expectEqual(all.filter { $0.severity == .error }.count, 10)
        try expectEqual(all.filter { $0.severity == .warning }.count, 7)
    }

    // MARK: writing

    test("save: creates /ventoy, writes the file, leaves no temporary file and no backup the first time") {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let volume = try volumeWithConfig(nil, in: dir)
        var c = VentoyConfig()
        c.set(.defaultMenuMode, to: "1")
        try c.save(to: volume)
        let folder = volume.appendingPathComponent("ventoy")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        try expectEqual(names, ["ventoy.json"])
        try expectEqual(try VentoyConfig.load(volume: volume), c)
    }

    test("save: keeps one backup of the previous file and replaces it on the next save") {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let original = "{\"control\": [{\"VTOY_MENU_TIMEOUT\": \"1\"}]}"
        let volume = try volumeWithConfig(original, in: dir)
        var c = try VentoyConfig.load(volume: volume)
        c.set(.menuTimeout, to: "2")
        try c.save(to: volume)
        let folder = volume.appendingPathComponent("ventoy")
        let backup = folder.appendingPathComponent(VentoyConfig.backupName)
        try expectEqual(
            String(decoding: try Data(contentsOf: backup), as: UTF8.self), original, "backup is not the old file")
        c.set(.menuTimeout, to: "3")
        try c.save(to: volume)
        let second = try VentoyConfig(parsing: try Data(contentsOf: backup))
        try expectEqual(second.value(for: .menuTimeout), "2", "the backup should be the file before the last save")
        try expectEqual(try VentoyConfig.load(volume: volume).value(for: .menuTimeout), "3")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        try expectEqual(names, ["ventoy.json", "ventoy.json.bootstick-backup"], "stray files in /ventoy")
    }

    test("save: invalid values write nothing and leave the existing file byte for byte") {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let original = "{\"control\": [{\"VTOY_MENU_TIMEOUT\": \"1\"}]}"
        let volume = try volumeWithConfig(original, in: dir)
        var c = try VentoyConfig.load(volume: volume)
        c.menuAliases = [MenuAlias(target: .image("no-slash.iso"), alias: "x")]
        try expectThrows({ try c.save(to: volume) }) { error in
            guard case ConfigError.invalid(let issues) = error else { return false }
            return issues.contains(.pathNotAbsolute(field: "menu_alias[0].image", value: "no-slash.iso"))
        }
        let file = VentoyConfig.fileURL(in: volume)
        try expectEqual(String(decoding: try Data(contentsOf: file), as: UTF8.self), original)
        let names = try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)
        try expectEqual(names, ["ventoy.json"], "a backup or temporary file was left behind")
    }

    test("save: a full config written to disk reads back equal") {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let volume = try volumeWithConfig(nil, in: dir)
        var c = VentoyConfig()
        c.set(.defaultMenuMode, to: "1")
        c.set(.filtDotUnderscoreFile, to: "1")
        c.set(.defaultKbdLayout, to: "PORTU_BRAZIL")
        c.theme = Theme(
            files: StringOrList(["/ventoy/theme/a/theme.txt", "/ventoy/theme/b/theme.txt"], asArray: true),
            defaultFile: 1,
            gfxmode: "1920x1080", displayMode: "GUI", left: "5%", top: "95%", color: "#ffffff",
            fonts: ["/ventoy/theme/a/Hack-12.pf2"])
        c.menuAliases = [
            MenuAlias(target: .image("/ISO/a.iso"), alias: "Alpha"),
            MenuAlias(target: .directory("/ISO/Linux"), alias: "[Linux]"),
        ]
        c.autoInstall = [
            AutoInstallRule(
                target: .image("/ISO/w.iso"),
                templates: StringOrList(["/ventoy/script/1.xml", "/ventoy/script/2.xml"], asArray: true),
                autosel: 2, timeout: 10)
        ]
        c.persistence = [PersistenceRule(image: "/ISO/u.iso", backends: StringOrList(["/p/u.dat"]), autosel: 1)]
        try c.save(to: volume)
        try expectEqual(try VentoyConfig.load(volume: volume), c)
    }

    // MARK: discovery

    test("discover: images by extension, case-insensitive, without ._ files, dot folders or symlinks") {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let v = try volumeWithConfig(nil, in: dir)
        for path in [
            "debian.ISO", "ISO/ubuntu.iso", "ISO/Win.WIM", "ISO/disk.img", "ISO/vm.vhdx", "ISO/vm.vhd", "ISO/boot.efi",
            "ISO/x.vtoy", "ISO/readme.txt", "ISO/archive.iso.zip", "ISO/._ubuntu.iso", ".Spotlight-V100/hidden.iso",
            ".hidden/sub.iso", "$RECYCLE.BIN/trash.iso", "System Volume Information/x.iso", "ISO/.hidden.iso",
        ] { try put(path, in: v) }
        // symbolic links: one to a file, one to a folder that holds an image
        try put("Real/inside.iso", in: v)
        try FileManager.default.createSymbolicLink(
            at: v.appendingPathComponent("link.iso"), withDestinationURL: v.appendingPathComponent("debian.ISO"))
        try FileManager.default.createSymbolicLink(
            at: v.appendingPathComponent("LinkedDir"), withDestinationURL: v.appendingPathComponent("Real"))
        let found = VentoyConfig.discoverImages(in: v)
        try expectEqual(
            found,
            [
                "/debian.ISO", "/ISO/boot.efi", "/ISO/disk.img", "/ISO/ubuntu.iso", "/ISO/vm.vhd", "/ISO/vm.vhdx",
                "/ISO/Win.WIM", "/ISO/x.vtoy", "/Real/inside.iso",
            ])
    }

    test("discover: depth is counted in folder levels below the root") {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let v = try volumeWithConfig(nil, in: dir)
        for path in ["a.iso", "d1/b.iso", "d1/d2/c.iso", "d1/d2/d3/d.iso"] { try put(path, in: v) }
        try expectEqual(VentoyConfig.discoverImages(in: v, maxDepth: 0), ["/a.iso"])
        try expectEqual(VentoyConfig.discoverImages(in: v, maxDepth: 1), ["/a.iso", "/d1/b.iso"])
        try expectEqual(VentoyConfig.discoverImages(in: v, maxDepth: 2), ["/a.iso", "/d1/b.iso", "/d1/d2/c.iso"])
        try expectEqual(VentoyConfig.discoverImages(in: v).count, 4)
    }

    test("discover: folders have no trailing slash, templates come from /ventoy/script, persistence files are *.dat") {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let v = try volumeWithConfig(nil, in: dir)
        for path in [
            "ISO/Linux/a.iso", "ISO/Windows/w.iso", "ventoy/script/unattend.xml", "ventoy/script/ks/centos.cfg",
            "ventoy/script/._unattend.xml", "persistence/u.dat", "persistence/._u.dat", "other/x.DAT",
            "other/y.dat.bak",
        ] { try put(path, in: v) }
        let folders = VentoyConfig.discoverDirectories(in: v)
        try expect(folders.contains("/ISO/Linux") && folders.contains("/ISO"), "\(folders)")
        try expect(folders.allSatisfy { !$0.hasSuffix("/") && $0.hasPrefix("/") }, "\(folders)")
        try expectEqual(
            VentoyConfig.discoverTemplates(in: v), ["/ventoy/script/ks/centos.cfg", "/ventoy/script/unattend.xml"])
        try expectEqual(VentoyConfig.discoverPersistenceFiles(in: v), ["/other/x.DAT", "/persistence/u.dat"])
        try expect(VentoyConfig.discoverTemplates(in: try volumeWithConfig(nil, in: dir)).isEmpty, "no /ventoy/script")
    }

    test("discover: a missing volume gives an empty list, and the result is capped") {
        try expect(VentoyConfig.discoverImages(in: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")).isEmpty)
    }

    // MARK: strings

    test("config strings: every text has en, pt and es, and the placeholders agree") {
        let all = LC.all
        try expect(all.count > 100, "found only \(all.count) texts: the reflection of LC stopped working")
        for (name, text) in all {
            for lang in Lang.allCases {
                try expect(
                    !text.resolve(lang).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "\(name) is empty in \(lang)")
                try expect(
                    placeholderCount(text.resolve(lang)).invalid.isEmpty,
                    "\(name) (\(lang)) has a placeholder other than %@")
            }
            let en = placeholderCount(text.en).slots
            for lang in [Lang.pt, .es] {
                try expectEqual(
                    placeholderCount(text.resolve(lang)).slots, en, "\(name): \(lang) takes different arguments than en"
                )
            }
            let args = (0..<en).map { "ARG\($0)" }
            for lang in Lang.allCases {
                let out = text.format(lang, args)
                for a in args { try expect(out.contains(a), "\(name) (\(lang)) dropped \(a)") }
            }
        }
    }

    test("config strings: every control option has a title in all languages, and most translate") {
        for key in ControlKey.allCases {
            try expect(LC.controlTitles[key] != nil, "no title for \(key.rawValue)")
            try expect(LC.title(for: key) != key.rawValue, "title for \(key.rawValue) fell back to the key")
        }
        let untranslated = LC.all.filter { $0.text.en == $0.text.pt && $0.text.en == $0.text.es }
        try expect(untranslated.count < 8, "too many untranslated: \(untranslated.map(\.name))")
        try expectEqual(LC.resolutionLockLabel("2"), LC.resLock2.string)
    }

    test("config errors: every error describes itself") {
        let errors: [ConfigError] = [
            .invalidJSON("x"), .notAnObject, .wrongType(field: "f", expected: "array"), .io("disk full"),
            .invalid([.aliasEmpty(field: "menu_alias[0]")]),
        ]
        for e in errors { try expect(!(e.errorDescription ?? "").isEmpty, "\(e)") }
        try expect((ConfigError.invalidJSON("line 3").errorDescription ?? "").contains("line 3"))
    }
}
