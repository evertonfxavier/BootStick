import Foundation

private let xzHello =
    "/Td6WFoAAATm1rRGBMAUECEBHAAAAAAAAAAAAIiwZwgBAA9oZWxsbyBib290c3RpY2sKAATDpxbSzYcsAAEwELyTd+IftvN9AQAAAAAEWVo="

private let releaseJSON = """
    {"tag_name":"v1.1.18","assets":[
     {"name":"ventoy-1.1.18-windows.zip","browser_download_url":"https://example.com/win.zip"},
     {"name":"ventoy-1.1.18-linux.tar.gz","browser_download_url":"https://github.com/ventoy/Ventoy/releases/download/v1.1.18/ventoy-1.1.18-linux.tar.gz","digest":"sha256:ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789"},
     {"name":"sha256.txt","browser_download_url":"https://github.com/ventoy/Ventoy/releases/download/v1.1.18/sha256.txt"}]}
    """

func registerPackageTests() {
    test("checksum: reads the 'hash  file' format, with and without the asterisk") {
        let h = String(repeating: "a1", count: 32)
        let text = "\(String(repeating: "0f", count: 32))  outro.zip\n\(h.uppercased()) *ventoy-1.1.18-linux.tar.gz\n"
        try expectEqual(PackageStore.parseChecksum(text, file: "ventoy-1.1.18-linux.tar.gz"), h)
        try expect(PackageStore.parseChecksum(text, file: "missing.tar.gz") == nil)
        try expect(
            PackageStore.parseChecksum("zzzz  ventoy-1.1.18-linux.tar.gz", file: "ventoy-1.1.18-linux.tar.gz") == nil,
            "an invalid hash was accepted")
    }

    test("version: taken from the package name; odd names are refused") {
        try expectEqual(PackageStore.versionFromName("ventoy-1.1.18-linux.tar.gz"), "1.1.18")
        try expectEqual(PackageStore.versionFromName("ventoy-1.0.99-linux.tar.gz"), "1.0.99")
        try expect(PackageStore.versionFromName("ventoy-1.1.18-windows.zip") == nil)
        try expect(PackageStore.versionFromName("ventoy--linux.tar.gz") == nil)
        try expect(PackageStore.versionFromName("../ventoy-1.1.18-linux.tar.gz") == nil)
        try expect(PackageStore.versionFromName("ventoy-1/../x-linux.tar.gz") == nil, "slash in the name")
    }

    test("version: numeric comparison (1.1.9 < 1.1.18)") {
        try expectEqual(PackageStore.compareVersions("1.1.9", "1.1.18"), .orderedAscending)
        try expectEqual(PackageStore.compareVersions("1.2.0", "1.1.18"), .orderedDescending)
    }

    test("release: uses sha256.txt when there is one, else the API digest") {
        let json = Data(releaseJSON.utf8)
        let h = String(repeating: "b2", count: 32)
        let withTxt = try PackageStore.parseRelease(json: json, checksumText: "\(h)  ventoy-1.1.18-linux.tar.gz")
        try expectEqual(withTxt.info.sha256, h)
        try expectEqual(withTxt.info.version, "1.1.18")
        try expectEqual(withTxt.info.tag, "v1.1.18")
        let viaDigest = try PackageStore.parseRelease(json: json, checksumText: nil)
        try expectEqual(viaDigest.info.sha256, "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789")
        try expect(viaDigest.checksumURL != nil)
    }

    test("release: with no hash it returns an empty sha plus the sha256.txt URL for a second pass") {
        let noDigest = releaseJSON.replacingOccurrences(
            of: #","digest":"sha256:ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789""#, with: "")
        let r = try PackageStore.parseRelease(json: Data(noDigest.utf8), checksumText: nil)
        try expectEqual(r.info.sha256, "")
        try expectEqual(r.checksumURL?.lastPathComponent, "sha256.txt")
    }

    test("release: refuses a non-https download and a release without the linux package") {
        let http = releaseJSON.replacingOccurrences(
            of: "https://github.com/ventoy/Ventoy/releases/download/v1.1.18/ventoy-1.1.18-linux.tar.gz",
            with: "http://evil.example/ventoy-1.1.18-linux.tar.gz")
        try expectThrows({ _ = try PackageStore.parseRelease(json: Data(http.utf8), checksumText: nil) }) {
            ($0 as? PackageError).map { if case .noAsset = $0 { true } else { false } } ?? false
        }
        try expectThrows({
            _ = try PackageStore.parseRelease(json: Data(#"{"tag_name":"v1","assets":[]}"#.utf8), checksumText: nil)
        })
        try expectThrows({ _ = try PackageStore.parseRelease(json: Data("not json".utf8), checksumText: nil) })
    }

    test("file sha256: known vector ('abc')") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("abc"); try Data("abc".utf8).write(to: f)
        try expectEqual(
            try PackageStore.sha256(of: f), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    test("xz: decompresses a sample made by the real xz") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("a.xz"), dst = dir.appendingPathComponent("a")
        try Data(base64Encoded: xzHello)!.write(to: src)
        try XZ.decode(src, to: dst)
        try expectEqual(String(decoding: try Data(contentsOf: dst), as: UTF8.self), "hello bootstick\n")
    }

    test("xz: a truncated or junk file is an error, not a silent partial output") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let full = Data(base64Encoded: xzHello)!
        let cut = dir.appendingPathComponent("cut.xz"); try full.prefix(full.count - 20).write(to: cut)
        try expectThrows({ try XZ.decode(cut, to: dir.appendingPathComponent("o1")) })
        let junk = dir.appendingPathComponent("junk.xz"); try Data(repeating: 0x41, count: 100).write(to: junk)
        try expectThrows({ try XZ.decode(junk, to: dir.appendingPathComponent("o2")) })
    }

    test("local package: extracts, checks the SHA-256, decompresses and validates") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let tar = try Fixture.writeTarball(into: dir)
        let assets = try PackageStore.prepare(
            tarball: tar, expectedSHA256: Fixture.sha256, cacheRoot: dir.appendingPathComponent("cache"))
        try expectEqual(assets.version, Fixture.version)
        try expectEqual(assets.bootImage.count, 512)
        try expectEqual(assets.coreImage.count, 5000)
        let size = try FileManager.default.attributesOfItem(atPath: assets.efiImage.path)[.size] as? UInt64
        try expectEqual(size, VentoyAssets.efiImageSize)
        // a second read comes from the cache and also passes validation
        _ = try VentoyAssets.load(directory: assets.efiImage.deletingLastPathComponent())
        try expectEqual(
            PackageStore.newestCached(cacheRoot: dir.appendingPathComponent("cache"))?.version, Fixture.version)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("cache").path)
        try expectEqual(leftovers, [Fixture.version], "junk left in the cache")
    }

    test("local package: a wrong SHA-256 is refused before extracting") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let tar = try Fixture.writeTarball(into: dir)
        let bad = String(repeating: "0", count: 64)
        try expectThrows({
            _ = try PackageStore.prepare(
                tarball: tar, expectedSHA256: bad, cacheRoot: dir.appendingPathComponent("cache"))
        }) {
            ($0 as? PackageError).map { if case .checksumMismatch = $0 { true } else { false } } ?? false
        }
        try expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("cache/9.9.9").path))
    }

    test("local package: a nonstandard name and a corrupt tar are refused") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let weird = dir.appendingPathComponent("anything.tar.gz"); try Data("x".utf8).write(to: weird)
        try expectThrows({ _ = try PackageStore.prepare(tarball: weird, expectedSHA256: nil, cacheRoot: dir) }) {
            ($0 as? PackageError).map { if case .unrecognizedName = $0 { true } else { false } } ?? false
        }
        let broken = dir.appendingPathComponent("ventoy-9.9.9-linux.tar.gz");
        try Data("not a tar".utf8).write(to: broken)
        try expectThrows({
            _ = try PackageStore.prepare(
                tarball: broken, expectedSHA256: nil, cacheRoot: dir.appendingPathComponent("c"))
        }) {
            ($0 as? PackageError).map { if case .extractFailed = $0 { true } else { false } } ?? false
        }
    }

    test("assets: refuses a wrong-size EFI, one without the label, a big core and a boot without 55AA") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let good = try PackageStore.prepare(
            tarball: try Fixture.writeTarball(into: dir), expectedSHA256: nil,
            cacheRoot: dir.appendingPathComponent("c"))
        let src = good.efiImage.deletingLastPathComponent()
        func variant(_ mutate: (URL) throws -> Void) throws -> URL {
            let d = dir.appendingPathComponent(UUID().uuidString)
            try FileManager.default.copyItem(at: src, to: d)
            try mutate(d)
            return d
        }
        let shortEFI = try variant { try Data(count: 1000).write(to: $0.appendingPathComponent("ventoy.disk.img")) }
        try expectThrows({ _ = try VentoyAssets.load(directory: shortEFI) })
        let noLabel = try variant { d in
            let h = try FileHandle(forUpdating: d.appendingPathComponent("ventoy.disk.img"))
            try h.seek(toOffset: 0x2B); try h.write(contentsOf: Data("OTHER      ".utf8)); try h.close()
        }
        try expectThrows({ _ = try VentoyAssets.load(directory: noLabel) })
        let bigCore = try variant { try Data(count: 2047 * 512 + 1).write(to: $0.appendingPathComponent("core.img")) }
        try expectThrows({ _ = try VentoyAssets.load(directory: bigCore) })
        let badBoot = try variant { try Data(count: 512).write(to: $0.appendingPathComponent("boot.img")) }
        try expectThrows({ _ = try VentoyAssets.load(directory: badBoot) })
        let noVersion = try variant { try FileManager.default.removeItem(at: $0.appendingPathComponent("version")) }
        try expectThrows({ _ = try VentoyAssets.load(directory: noVersion) })
    }

    test("assets: coreArea has 2047 sectors with core.img at the start") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let a = try PackageStore.prepare(
            tarball: try Fixture.writeTarball(into: dir), expectedSHA256: nil,
            cacheRoot: dir.appendingPathComponent("c"))
        try expectEqual(a.coreArea.count, 2047 * 512)
        try expectEqual(a.coreArea.prefix(5000), a.coreImage)
        try expect(a.coreArea.dropFirst(5000).allSatisfy { $0 == 0 })
    }
}
