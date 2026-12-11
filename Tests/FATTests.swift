import Foundation

private func store(_ data: Data, in dir: URL, name: String = UUID().uuidString) throws -> RawIO {
    let url = dir.appendingPathComponent(name)
    try data.write(to: url)
    return try RawIO(path: url.path, writable: true)
}

/// Runs the system's own fsck_msdos on an image, as an independent judge of what the FAT code wrote.
/// Returns nil when the tool or the attach is not available here (the test then does not count against the code).
private func fsck(_ image: Data, in dir: URL) -> (clean: Bool, output: String)? {
    let url = dir.appendingPathComponent("fsck-\(UUID().uuidString).img")
    guard (try? image.write(to: url)) != nil, let id = try? DiskImage.attach(url) else { return nil }
    defer { DiskImage.detach(id) }
    guard let r = try? Shell.run("/sbin/fsck_msdos", ["-n", "/dev/r\(id)"]) else { return nil }
    if r.err.contains("Permission denied") || r.text.contains("Permission denied") { return nil }
    let bad = (r.text + r.err).lowercased().contains("error") || r.status != 0
    return (!bad, r.text + r.err)
}

func registerFATTests() {
    test("fat: builder + reader — nested paths, long names, case-insensitive lookup") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let image = FATImage.make(files: [
            .init(path: "a/b/c.txt", data: Data("deep".utf8)),
            .init(path: "grub/grub.cfg", data: Data("hello".utf8)),
            .init(path: "EFI/BOOT/grubx64_real.efi", data: FATImage.blob("real", 5000)),
            .init(path: "A_VERY_LONG_NAME_THAT_NEEDS_LONG_ENTRIES.cer", data: Data("cer".utf8)),
        ])
        let v = try FAT16Volume(store: try store(image, in: dir))
        try expectEqual(try v.readFile("/a/b/c.txt"), Data("deep".utf8))
        try expectEqual(try v.readFile("GRUB/Grub.CFG"), Data("hello".utf8), "case-insensitive")
        try expectEqual(try v.readFile("/EFI/BOOT/grubx64_real.efi"), FATImage.blob("real", 5000))
        try expect(v.exists("/a_very_long_name_that_needs_long_entries.cer"))
        try expect(!v.exists("/EFI/BOOT/nope.efi"))
        try expect(!v.exists("/grub/grub.cfg/extra"), "a file is not a folder")
        try expectEqual(try v.entry(at: "/EFI/BOOT/grubx64_real.efi")?.shortName, "GRUBX6~1.EFI")
    }

    test("fat: a volume that is not FAT16 is refused with a clear error") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let notFAT = { (e: Error) in (e as? FATError).map { if case .notFAT16 = $0 { true } else { false } } ?? false }
        try expectThrows({ _ = try FAT16Volume(store: try store(Data(count: 1 << 20), in: dir)) }, notFAT)
        // too few clusters for FAT16
        try expectThrows(
            { _ = try FAT16Volume(store: try store(FATImage.make(sectors: 2_000, files: []), in: dir)) }, notFAT)
    }

    test("fat: a loop in a cluster chain is an error, not an endless read") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        var image = FATImage.make(files: [.init(path: "loop.bin", data: FATImage.blob("x", 3000))])
        // clusters 2… hold loop.bin (6 clusters): make the second one point back to the first
        let fatOffset = 512
        image[fatOffset + 3 * 2] = 2
        image[fatOffset + 3 * 2 + 1] = 0
        let v = try FAT16Volume(store: try store(image, in: dir))
        try expectThrows({ _ = try v.readFile("/loop.bin") }) {
            ($0 as? FATError).map { if case .corrupt = $0 { true } else { false } } ?? false
        }
    }

    test("fat: OffsetStore reads a volume that sits inside a bigger disk") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let image = FATImage.make(files: [.init(path: "x.txt", data: Data("inside".utf8))])
        var disk = Data(count: 3 * 1024 * 1024)
        disk.append(image)
        let io = try store(disk, in: dir)
        let v = try FAT16Volume(store: OffsetStore(io, base: 3 * 1024 * 1024))
        try expectEqual(try v.readFile("/x.txt"), Data("inside".utf8))
    }

    test("fat: delete frees the clusters and the folder slot; the rest is untouched; fsck agrees") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let keep = FATImage.blob("keep", 7000)
        let image = FATImage.make(files: [
            .init(path: "EFI/BOOT/a_long_file_name.efi", data: FATImage.blob("gone", 9000)),
            .init(path: "EFI/BOOT/KEEP.EFI", data: keep),
        ])
        let io = try store(image, in: dir)
        let v = try FAT16Volume(store: io)
        try v.delete("/EFI/BOOT/a_long_file_name.efi")
        try v.delete("/EFI/BOOT/never-existed.efi")  // missing is not an error
        let again = try FAT16Volume(store: io)
        try expect(!again.exists("/EFI/BOOT/a_long_file_name.efi"))
        try expectEqual(try again.readFile("/EFI/BOOT/KEEP.EFI"), keep)
        if let judged = fsck(try io.read(at: 0, length: image.count), in: dir) {
            try expect(judged.clean, "fsck_msdos: \(judged.output)")
        }
    }

    test("fat: rename gives a long-named file its short name and refuses to clobber another") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let image = FATImage.make(files: [
            .init(path: "EFI/BOOT/grubx64_real.efi", data: FATImage.blob("real", 4000)),
            .init(path: "EFI/BOOT/BOOTX64.EFI", data: FATImage.blob("shim", 1000)),
        ])
        let io = try store(image, in: dir)
        let v = try FAT16Volume(store: io)
        try expectThrows({ try v.rename("/EFI/BOOT/grubx64_real.efi", toShortName: "BOOTX64.EFI") }) {
            ($0 as? FATError).map { if case .badName = $0 { true } else { false } } ?? false
        }
        try v.delete("/EFI/BOOT/BOOTX64.EFI")
        try v.rename("/EFI/BOOT/grubx64_real.efi", toShortName: "BOOTX64.EFI")
        let again = try FAT16Volume(store: io)
        try expect(!again.exists("/EFI/BOOT/grubx64_real.efi"))
        try expectEqual(try again.readFile("/EFI/BOOT/BOOTX64.EFI"), FATImage.blob("real", 4000))
        for bad in ["", "TOOLONGNAME.EFI", "a b.efi", "x.toolong", "lower.efi!"] {
            try expectThrows({ _ = try FAT16Volume.shortNameBytes(bad) }, { _ in true })
        }
        if let judged = fsck(try io.read(at: 0, length: image.count), in: dir) {
            try expect(judged.clean, "fsck_msdos: \(judged.output)")
        }
    }

    test("efi: version and Secure Boot state are read from the partition") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let on = try VentoyEFI.info(try store(VentoyEFIFixture.image(version: "1.2.3"), in: dir))
        try expectEqual(on, VentoyEFI.Info(version: "1.2.3", secureBoot: true))
        let off = try VentoyEFI.info(try store(VentoyEFIFixture.image(version: "1.2.3", secureBoot: false), in: dir))
        try expectEqual(off, VentoyEFI.Info(version: "1.2.3", secureBoot: false))
    }

    test("efi: the version parser copes with quotes, line endings and a missing line") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        func version(_ cfg: String) throws -> String? {
            let image = FATImage.make(files: [.init(path: "grub/grub.cfg", data: Data(cfg.utf8))])
            return try VentoyEFI.version(in: try FAT16Volume(store: try store(image, in: dir)))
        }
        try expectEqual(try version("set VENTOY_VERSION=\"1.1.18\"\r\nset x=1"), "1.1.18")
        try expectEqual(try version("set VENTOY_VERSION=1.0.99\n"), "1.0.99")
        try expect(try version("set nothing=1\n") == nil)
        try expect(try version("set VENTOY_VERSION=\"\"\n") == nil)
        let noCfg = FATImage.make(files: [.init(path: "other.txt", data: Data("x".utf8))])
        try expect(try VentoyEFI.version(in: try FAT16Volume(store: try store(noCfg, in: dir))) == nil)
    }

    test("efi: turning Secure Boot off puts the real GRUB at BOOTX64/BOOTIA32 and removes the shim files; fsck agrees")
    {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let original = VentoyEFIFixture.image(version: "1.2.3")
        let io = try store(original, in: dir)
        try VentoyEFI.disableSecureBoot(io)
        let v = try FAT16Volume(store: io)
        try expectEqual(try v.readFile("/EFI/BOOT/BOOTX64.EFI"), FATImage.blob("grub64", 4000))
        try expectEqual(try v.readFile("/EFI/BOOT/BOOTIA32.EFI"), FATImage.blob("grub32", 3000))
        for gone in [
            "/EFI/BOOT/grubx64_real.efi", "/EFI/BOOT/mmx64.efi", "/ENROLL_THIS_KEY_IN_MOKMANAGER.cer",
            "/EFI/BOOT/grubia32_real.efi", "/EFI/BOOT/grubia32.efi", "/EFI/BOOT/mmia32.efi",
        ] {
            try expect(!v.exists(gone), "\(gone) should be gone")
        }
        // what is not part of the switch stays
        try expectEqual(try v.readFile("/ventoy/ventoy.cpio"), FATImage.blob("cpio", 1500))
        try expectEqual(try v.readFile("/EFI/BOOT/BOOTAA64.EFI"), FATImage.blob("aa64", 1200))
        try expectEqual(try VentoyEFI.version(in: v), "1.2.3")
        try expect(!(try VentoyEFI.info(io)).secureBoot)
        if let judged = fsck(try io.read(at: 0, length: original.count), in: dir) {
            try expect(judged.clean, "fsck_msdos: \(judged.output)")
        }
    }

    test("efi: turning Secure Boot off is idempotent, and works when only the 64-bit files exist") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let io = try store(VentoyEFIFixture.image(version: "1.2.3", ia32: false), in: dir)
        try VentoyEFI.disableSecureBoot(io)
        let once = try io.read(at: 0, length: 65_536 * 512)
        try VentoyEFI.disableSecureBoot(io)
        try expectEqual(try io.read(at: 0, length: 65_536 * 512), once, "second run changed something")
        try expect(!(try VentoyEFI.info(io)).secureBoot)
    }

    test("efi: imageWithoutSecureBoot leaves the original untouched") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let original = dir.appendingPathComponent("o.img")
        try VentoyEFIFixture.image(version: "1.2.3").write(to: original)
        let before = try Data(contentsOf: original)
        let copy = try VentoyEFI.imageWithoutSecureBoot(from: original, in: dir)
        try expectEqual(try Data(contentsOf: original), before)
        try expect(try Data(contentsOf: copy) != before)
        try expect(!(try VentoyEFI.info(try RawIO(path: copy.path, writable: false))).secureBoot)
    }

    test("efi: the real Ventoy image, when it is in the cache, reads and converts like the fixture (and fsck agrees)") {
        let cache = PackageStore.defaultCacheRoot()
        guard let real = PackageStore.newestCached(cacheRoot: cache) else { return }  // nothing to compare with here
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let info = try VentoyEFI.info(try RawIO(path: real.efiImage.path, writable: false))
        try expectEqual(info.version, real.version)
        try expect(info.secureBoot, "the official image has Secure Boot support on")
        let off = try VentoyEFI.imageWithoutSecureBoot(from: real.efiImage, in: dir)
        try expect(!(try VentoyEFI.info(try RawIO(path: off.path, writable: false))).secureBoot)
        let a = try FAT16Volume(store: try RawIO(path: real.efiImage.path, writable: false)).readFile(
            "/EFI/BOOT/grubx64_real.efi")
        let b = try FAT16Volume(store: try RawIO(path: off.path, writable: false)).readFile("/EFI/BOOT/BOOTX64.EFI")
        try expectEqual(a, b, "BOOTX64.EFI is not the old real GRUB")
        if let judged = fsck(try Data(contentsOf: off), in: dir) {
            try expect(judged.clean, "fsck_msdos: \(judged.output)")
        }
    }
}
