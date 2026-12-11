import Foundation

func registerFeatureTests() {
    test("copy: a copy that does not match the original is caught, removed, and the old file is kept") {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let dest = dir.appendingPathComponent("d")
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let src = dir.appendingPathComponent("a.iso")
        try FATImage.blob("a", 6_000_000).write(to: src)
        try Data("old copy".utf8).write(to: dest.appendingPathComponent("a.iso"))

        // damage the temporary copy the way a failing stick would: one byte differs
        let damaging = ISOCopier(options: CopyOptions(overwrite: true))
        damaging.afterWriteForTesting = { temp in
            guard let h = try? FileHandle(forUpdating: temp) else { return }
            try? h.seek(toOffset: 5_000_000)
            try? h.write(contentsOf: Data([0xFF]))
            try? h.close()
        }
        try expectThrows({ _ = try damaging.copy([src], toDirectory: dest) }) {
            ($0 as? CopyError).map { if case .verifyFailed = $0 { true } else { false } } ?? false
        }
        try expectEqual(
            try Data(contentsOf: dest.appendingPathComponent("a.iso")), Data("old copy".utf8),
            "the old file must survive")
        try expectEqual(
            try FileManager.default.contentsOfDirectory(atPath: dest.path), ["a.iso"], "no temporary file may remain")

        // without verification the same damage goes through: that is what the option is for
        let trusting = ISOCopier(options: CopyOptions(overwrite: true, verify: false))
        trusting.afterWriteForTesting = damaging.afterWriteForTesting
        _ = try trusting.copy([src], toDirectory: dest)
        try expect(try Data(contentsOf: dest.appendingPathComponent("a.iso")) != (try Data(contentsOf: src)))
    }

    test("copy: a folder name must stay inside the stick") {
        for ok in ["ISO", "Linux/Ubuntu", "  ISO  ", "a b/c", "isos.2026"] {
            try expect(ISOCopier.isSafeSubfolder(ok), ok)
        }
        for bad in ["", "   ", "/etc", "/", "..", "../x", "a/../b", "a/..", "./x", "a/./b", "x\0y"] {
            try expect(!ISOCopier.isSafeSubfolder(bad), "accepted \(bad.debugDescription)")
        }
    }

    test("stick info: JSON round trip, and the last JSON line is found among other output") {
        let info = StickInfo(
            style: .gpt, totalSectors: 61_440_000, dataStart: 2048, efiStart: 61_374_424, version: "1.1.18",
            secureBoot: false,
            hasDiskUUID: true)
        let object = info.jsonObject
        let text = String(
            decoding: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), as: UTF8.self)
        try expectEqual(StickInfo(json: object), info)
        try expectEqual(StickInfo.parse(output: "noise before\n\(text)\nnoise after\n"), info)
        try expectEqual(StickInfo.parse(output: "{\"not\":\"ours\"}\n\(text)\n{broken"), info)
        try expect(StickInfo.parse(output: "no json here") == nil)
        try expect(StickInfo(json: ["style": "mbr"]) == nil, "missing fields")
        try expect(StickInfo(json: ["style": "weird", "efiStartLBA": 1, "totalSectors": 2, "secureBoot": true]) == nil)
        var unknown = object
        unknown["version"] = ""
        try expect(StickInfo(json: unknown)?.version == nil, "an empty version is unknown")
    }

    test("cli: boolean flags take no value, valued options do, and the usage text lists every command") {
        let o = try CLI.Options.parse([
            "disk4", "--gpt", "--no-secure-boot", "--label", "X", "--force", "--to", "/Volumes/V", "--json",
        ])
        try expectEqual(o.positional, ["disk4"])
        for flag in ["gpt", "no-secure-boot", "force", "json"] { try expect(o.has(flag), flag) }
        try expect(!o.has("overwrite"))
        try expectEqual(o.value("label"), "X")
        try expectEqual(o.value("to"), "/Volumes/V")
        try expectThrows({ _ = try CLI.Options.parse(["--gpt=1"]) })
        for command in ["list", "fetch", "install", "update", "verify", "info", "copy"] {
            try expect(CLI.usage.contains("bootstick \(command)"), "usage lacks \(command)")
        }
        for flag in [
            "--gpt", "--no-secure-boot", "--secure-boot", "--force", "--overwrite", "--no-verify", "--json", "--to",
        ] {
            try expect(CLI.usage.contains(flag), "usage lacks \(flag)")
        }
    }

    test("layout: both styles agree where Ventoy puts things (data from 1 MiB, EFI of 32 MiB, 4 KiB aligned)") {
        for style in PartitionStyle.allCases {
            for total: UInt64 in [200_000, 1_000_003, 61_440_000, 1_953_525_168] {
                let l = try DiskLayout(totalSectors: total, style: style)
                try expectEqual(l.style, style)
                try expectEqual(l.efiStart % 8, 0)
                try expectEqual(l.efiEnd - l.efiStart, 65_536)
                try expect(l.efiEnd <= total - (style == .gpt ? 33 : 0))
            }
        }
    }
}
