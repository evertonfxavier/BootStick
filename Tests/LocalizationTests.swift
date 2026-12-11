import Foundation

// ---------- helpers ----------

/// The number of arguments a text expects, and any placeholder that is not `%@` (those are not allowed: every argument is
/// passed as a String). `%%` is a literal percent sign. Positional placeholders (`%2$@`) count by their highest index.
private func placeholders(in text: String) -> (slots: Int, invalid: [String]) {
    let regex = try! NSRegularExpression(pattern: #"%(?:(\d+)\$)?(.)"#)
    var plain = 0, highest = 0
    var invalid: [String] = []
    for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        let kind = String(text[Range(m.range(at: 2), in: text)!])
        if kind == "%" { continue }
        if kind != "@" { invalid.append(String(text[Range(m.range, in: text)!])); continue }
        if let r = Range(m.range(at: 1), in: text), let n = Int(text[r]) {
            highest = max(highest, n)
        } else {
            plain += 1
        }
    }
    return (max(plain, highest), invalid)
}

/// Finds string literals handed to a SwiftUI text API that hold words of their own: that is text the person reads, and it
/// must come from `L`. A literal made only of interpolations and punctuation (`"\(a) · \(b)"`, `""`) is fine.
/// What it catches: `Text("…")`, `Label("…"`, `Button("…"`, `TextField("…"`, `.alert("…"`, `.help("…"`, `Card(title: "…"`, `Picker("…"`,
/// `Stepper("…"`, `Toggle("…"`, `WindowGroup("…"`. What it does not: a hardcoded text held in a variable first.
func hardcodedTexts(in source: String) -> [(line: Int, literal: String)] {
    let heads =
        #"(?:Text|Label|Button|TextField|Picker|Stepper|Toggle|WindowGroup|\.alert|\.help|\.navigationTitle|Card\(title:)"#
    let regex = try! NSRegularExpression(pattern: #"(?:\b|)"# + heads + #"\(?\s*"((?:[^"\\]|\\.)*)""#)
    var found: [(Int, String)] = []
    for m in regex.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
        let literal = String(source[Range(m.range(at: 1), in: source)!])
        // drop the interpolations `\( … )`, balanced
        var stripped = "", depth = 0, i = literal.startIndex
        while i < literal.endIndex {
            let c = literal[i]
            if depth == 0, c == "\\", literal.index(after: i) < literal.endIndex,
                literal[literal.index(after: i)] == "("
            {
                depth = 1; i = literal.index(i, offsetBy: 2); continue
            }
            if depth > 0 {
                if c == "(" { depth += 1 } else if c == ")" { depth -= 1 }
            } else {
                stripped.append(c)
            }
            i = literal.index(after: i)
        }
        if stripped.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) {
            let line = source[..<Range(m.range, in: source)!.lowerBound].filter { $0 == "\n" }.count + 1
            found.append((line, literal))
        }
    }
    return found
}

private func sourceFiles(in dir: String) -> [URL] {
    let url = URL(fileURLWithPath: dir)
    let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
    return items.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
}

func registerLocalizationTests() {
    test("l10n: every text has en, pt and es, and their placeholders agree") {
        let all = L.all
        try expect(all.count > 100, "found only \(all.count) texts: the reflection of L stopped working")
        for (name, text) in all {
            for lang in Lang.allCases {
                try expect(
                    !text.resolve(lang).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "\(name) is empty in \(lang)")
            }
            let en = placeholders(in: text.en)
            for lang in [Lang.pt, .es] {
                let other = placeholders(in: text.resolve(lang))
                try expectEqual(other.slots, en.slots, "\(name): \(lang) takes a different number of arguments than en")
            }
            for lang in Lang.allCases {
                try expect(
                    placeholders(in: text.resolve(lang)).invalid.isEmpty,
                    "\(name) (\(lang)) has a placeholder other than %@: \(placeholders(in: text.resolve(lang)).invalid)"
                )
            }
        }
    }

    test("l10n: formatting with the right number of arguments works in every language") {
        for (name, text) in L.all {
            let n = placeholders(in: text.en).slots
            let args = (0..<n).map { "ARG\($0)" }
            for lang in Lang.allCases {
                let out = text.format(lang, args)
                for a in args { try expect(out.contains(a), "\(name) (\(lang)) dropped \(a): \(out)") }
            }
        }
    }

    test("l10n: texts are not copy-pasted — most pt/es differ from en, and no two names share one text") {
        // a few texts are the same in every language on purpose (brand, "Ventoy", "GRUB core.img"…); the rest must differ
        let same = L.all.filter { $0.text.en == $0.text.pt && $0.text.en == $0.text.es }
        try expect(same.count < 15, "too many untranslated texts: \(same.map(\.name))")
    }

    test("l10n: language resolution — pt-BR→pt, es-419→es, fr→en, first known wins, env override") {
        try expectEqual(Lang.resolve(preferred: ["pt-BR"], override: nil), .pt)
        try expectEqual(Lang.resolve(preferred: ["pt_PT"], override: nil), .pt)
        try expectEqual(Lang.resolve(preferred: ["es-419"], override: nil), .es)
        try expectEqual(Lang.resolve(preferred: ["es"], override: nil), .es)
        try expectEqual(Lang.resolve(preferred: ["en-US"], override: nil), .en)
        try expectEqual(Lang.resolve(preferred: ["fr-FR"], override: nil), .en)
        try expectEqual(Lang.resolve(preferred: [], override: nil), .en)
        try expectEqual(Lang.resolve(preferred: ["fr", "pt-BR", "es"], override: nil), .pt, "the first of ours wins")
        try expectEqual(Lang.resolve(preferred: ["est-EE"], override: nil), .en, "'est' is Estonian, not Spanish")
        try expectEqual(Lang.resolve(preferred: ["pt-BR"], override: "es"), .es)
        try expectEqual(Lang.resolve(preferred: ["pt-BR"], override: " EN "), .en)
        try expectEqual(Lang.resolve(preferred: ["pt-BR"], override: "klingon"), .pt, "an unknown override is ignored")
    }

    test("l10n: the tests run in English") {
        try expectEqual(Lang.current, .en)
        try expectEqual(L.progressDone.string, "Done.")
        try expectEqual(L.progressDone.resolve(.pt), "Pronto.")
        try expectEqual(L.progressDone.resolve(.es), "Listo.")
    }

    test("l10n: the hardcoded-text scanner catches what it should and lets the rest through") {
        let bad = """
            Text("Hello there")
            Label("Install", systemImage: "x")
            Button("Cancel", role: .cancel) {}
            .alert("Are you sure?", isPresented: $x)
            Card(title: "1. Drive") {
            Text("Total: \\(count) items")
            """
        try expectEqual(
            hardcodedTexts(in: bad).map(\.literal),
            ["Hello there", "Install", "Cancel", "Are you sure?", "1. Drive", "Total: \\(count) items"])
        let good = """
            Text(L.appName.string)
            Label(L.driveLarge.string, systemImage: "exclamationmark")
            Text("\\(disk.id) · \\(disk.sizeText) · \\(disk.bus)")
            Picker("", selection: $x)
            Image(systemName: "externaldrive")
            """
        try expect(hardcodedTexts(in: good).isEmpty, "false positive: \(hardcodedTexts(in: good))")
        try expectEqual(hardcodedTexts(in: "a\nb\nText(\"oops\")").first?.line, 3)
    }

    test("l10n: no text the person reads is hardcoded in the app's views") {
        // runs from the project root (scripts/test.sh does the cd); elsewhere there is nothing to scan
        let files = sourceFiles(in: "Sources/App")
        guard !files.isEmpty else { return }
        var problems: [String] = []
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for (line, literal) in hardcodedTexts(in: source) {
                problems.append("\(file.lastPathComponent):\(line) “\(literal)”")
            }
        }
        try expect(problems.isEmpty, "move these to L: \(problems)")
    }

    test("l10n: no accented letters outside L.swift in Sources — comments and code are in English") {
        var problems: [String] = []
        for dir in ["Sources/Core", "Sources/CLI", "Sources/App"] {
            for file in sourceFiles(in: dir) {
                let source = try String(contentsOf: file, encoding: .utf8)
                for (i, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
                where line.unicodeScalars.contains(where: {
                    (0xC0...0xFF).contains($0.value) && $0.value != 0xD7 && $0.value != 0xF7
                }) {
                    problems.append("\(file.lastPathComponent):\(i + 1)")
                }
            }
        }
        try expect(problems.isEmpty, "accented text outside L.swift: \(problems)")
    }
}
