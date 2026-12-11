import Foundation

// End to end against raw disk images: real hdiutil + diskutil, no hardware.

struct E2EEnv {
    let dir: URL
    let assets: VentoyAssets  // version 9.9.9
    func image(mebibytes: UInt64) throws -> URL {
        let url = dir.appendingPathComponent("\(UUID().uuidString).img")
        try DiskImage.createBlank(at: url, mebibytes: mebibytes)
        return url
    }
    func assets(version: String, secureBoot: Bool = true) throws -> VentoyAssets {
        try TestAssets.make(in: dir, version: version, secureBoot: secureBoot)
    }
    func cleanup() { try? FileManager.default.removeItem(at: dir) }
}

func makeE2EEnv() throws -> E2EEnv {
    let dir = try makeTempDir("bootstick-e2e")
    return E2EEnv(dir: dir, assets: try TestAssets.make(in: dir))
}

func rawRead(_ url: URL, _ offset: UInt64, _ length: Int) throws -> Data {
    let io = try RawIO(path: url.path, writable: false)
    defer { io.close() }
    return try io.read(at: offset, length: length)
}

func rawWrite(_ url: URL, _ offset: UInt64, _ data: Data) throws {
    let io = try RawIO(path: url.path, writable: true)
    defer { io.close() }
    try io.write(data, at: offset)
}

private func entries(_ url: URL) throws -> [PartitionEntry] { try MBR.parse(try rawRead(url, 0, 512)) }

private func plist(_ args: [String]) throws -> [String: Any] {
    let r = try Shell.run(Shell.diskutil, args)
    return try PropertyListSerialization.propertyList(from: r.out, format: nil) as? [String: Any] ?? [:]
}

private func volumeInfo(_ id: String) throws -> [String: Any] { try plist(["info", "-plist", "/dev/\(id)"]) }

/// What macOS itself makes of an attached disk: its partition scheme and the content type of each partition.
private func macOSView(of diskID: String) throws -> (scheme: String, partitions: [String]) {
    let list = try plist(["list", "-plist", diskID])
    let disk = (list["AllDisksAndPartitions"] as? [[String: Any]])?.first ?? [:]
    let parts = (disk["Partitions"] as? [[String: Any]] ?? []).map { $0["Content"] as? String ?? "" }
    return (disk["Content"] as? String ?? "", parts)
}

private func efiBytes(_ url: URL, start: UInt64) throws -> Data {
    try rawRead(url, start * 512, Int(DiskLayout.efiSectors) * 512)
}

private func isNotVentoy(_ e: Error) -> Bool {
    (e as? InstallError).map { if case .notVentoy = $0 { true } else { false } } ?? false
}

/// Every "._name" file below a folder (listed raw: Foundation hides them).
private func appleDoubleFiles(in path: String) -> [String] {
    var found: [String] = []
    for entry in BootTheme.rawEntries(of: path) {
        let full = path + "/" + entry.name
        if entry.name.hasPrefix("._") { found.append(full) }
        if entry.isDirectory { found += appleDoubleFiles(in: full) }
    }
    return found
}

func registerImageE2ETests() {
    test("e2e: installs into an image: MBR, GRUB, EFI, exFAT 'T1', reserve kept, identity set, progress monotonic") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let img = try env.image(mebibytes: 400)
        let total = UInt64(400 * 2048)
        let layout = try DiskLayout(totalSectors: total, reserveMiB: 64)
        // leftovers of an old GPT in the last sector must go; data in the reserve must stay
        try rawWrite(img, (total - 1) * 512, Data(repeating: 0xAA, count: 512))
        try rawWrite(img, (layout.efiEnd + 1000) * 512, Data("KEEPME".utf8) + Data(count: 506))

        var events: [(InstallPhase, Double)] = []
        let installer = Installer(assets: env.assets) { p, f, _ in events.append((p, f)) }
        var o = InstallOptions()
        let label = "T" + String(UUID().uuidString.prefix(6))  // unique: another "T1" may be mounted already
        o.label = label
        o.reserveMiB = 64
        o.keepImageAttached = true
        let result = try installer.install(.image(img), options: o)
        defer { DiskImage.detach(result.diskID) }

        try expectEqual(result.layout, layout)
        try expectEqual(result.ventoyVersion, "9.9.9")
        try expect(result.secureBoot)
        let mp = try { () throws -> String in
            guard let m = result.mountPoint else { throw TestFailure(description: "the data volume did not mount") }
            return m
        }()
        try expectEqual(URL(fileURLWithPath: mp).lastPathComponent, label)
        let info = try volumeInfo(result.dataVolumeID)
        try expectEqual(info["FilesystemType"] as? String, "exfat")
        // exFAT fills the partition minus cluster alignment (the exact size is in the MBR, checked below)
        let fsSize = (info["TotalSize"] as? NSNumber)?.uint64Value ?? 0
        try expect(
            fsSize <= layout.dataBytes && fsSize + 1_048_576 > layout.dataBytes,
            "exFAT of \(fsSize) bytes in a partition of \(layout.dataBytes)")
        // the person (not root) can write an "ISO" onto the volume
        try Data("content".utf8).write(to: URL(fileURLWithPath: mp).appendingPathComponent("test.iso"))
        // the BootStick look of the boot menu went in with the install
        try expectEqual(result.themeNote, nil)
        try expect(
            FileManager.default.fileExists(
                atPath: URL(fileURLWithPath: mp).appendingPathComponent("ventoy/theme/theme.txt").path),
            "the boot menu theme was not written")
        try expectEqual(
            try VentoyConfig.load(volume: URL(fileURLWithPath: mp)).theme?.files.items, [BootTheme.themeFile])
        // macOS's hidden "._" sidecar files must not be left on the stick (exFAT keeps xattrs in them)
        try expectEqual(appleDoubleFiles(in: mp + "/ventoy"), [], "AppleDouble files left in /ventoy")
        DiskImage.detach(result.diskID)

        let e = try entries(img)
        try expectEqual(
            e[0], PartitionEntry(active: true, type: 0x07, startLBA: 2048, sectors: UInt32(layout.dataSectors)))
        try expectEqual(
            e[1], PartitionEntry(active: false, type: 0xEF, startLBA: UInt32(layout.efiStart), sectors: 65_536))
        try expectEqual(try rawRead(img, (total - 1) * 512, 512), Data(count: 512), "the last sector should be zeroed")
        try expectEqual(
            try rawRead(img, (layout.efiEnd + 1000) * 512, 6), Data("KEEPME".utf8), "the reserve was touched")
        try expect(try rawRead(img, 384, 16).contains { $0 != 0 }, "the stick identity must be set")
        let checks = try installer.verify(.image(img))
        try expect(checks.allSatisfy(\.ok), "verify: \(checks.filter { !$0.ok })")
        let stick = try Installer.info(.image(img))
        try expectEqual(stick.style, .mbr)
        try expectEqual(stick.version, "9.9.9")
        try expect(stick.secureBoot && stick.hasDiskUUID)
        try expectEqual(stick.reserveMiB, 64)

        try expect(
            events.first?.0 == .checking && events.last?.0 == .done && events.last?.1 == 1.0, "start/end of progress")
        try expect(
            zip(events, events.dropFirst()).allSatisfy { $0.1 <= $1.1 + 1e-9 }, "progress went backwards: \(events)")
    }

    test("e2e: reinstalling over the same file works and gives a new disk signature and identity") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let img = try env.image(mebibytes: 300)
        let installer = Installer(assets: env.assets)
        _ = try installer.install(.image(img))
        let (sig1, id1) = (try rawRead(img, 0x1B8, 4), try rawRead(img, 384, 16))
        _ = try installer.install(.image(img))
        try expect(sig1 != (try rawRead(img, 0x1B8, 4)), "repeated signature")
        try expect(id1 != (try rawRead(img, 384, 16)), "repeated identity")
        try expect(try installer.verify(.image(img)).allSatisfy(\.ok))
    }

    test("e2e: installs GPT, and macOS itself reads it as a GUID table with two partitions") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let img = try env.image(mebibytes: 400)
        let layout = try DiskLayout(totalSectors: 400 * 2048, reserveMiB: 32, style: .gpt)
        let installer = Installer(assets: env.assets)
        var o = InstallOptions()
        o.style = .gpt
        o.reserveMiB = 32
        o.label = "G" + String(UUID().uuidString.prefix(6))
        o.keepImageAttached = true
        let result = try installer.install(.image(img), options: o)
        defer { DiskImage.detach(result.diskID) }

        try expectEqual(result.layout, layout)
        let mac = try macOSView(of: result.diskID)
        try expectEqual(mac.scheme, "GUID_partition_scheme", "macOS did not accept the GPT (a CRC is wrong?)")
        try expectEqual(mac.partitions.count, 2)
        try expectEqual(try volumeInfo(result.dataVolumeID)["FilesystemType"] as? String, "exfat")
        let size = (try volumeInfo(result.dataVolumeID)["TotalSize"] as? NSNumber)?.uint64Value ?? 0
        try expect(size <= layout.dataBytes && size + 1_048_576 > layout.dataBytes, "data volume of \(size)")
        DiskImage.detach(result.diskID)

        let checks = try installer.verify(.image(img))
        try expect(checks.allSatisfy(\.ok), "verify: \(checks.filter { !$0.ok })")
        try expect(checks.contains { $0.id == .gptTable }, "GPT check missing")
        let stick = try Installer.info(.image(img))
        try expectEqual(stick.style, .gpt)
        try expectEqual(stick.reserveMiB, 32)
        try expectEqual(try rawRead(img, 92, 1), Data([0x22]), "boot.img must point at sector 34")
    }

    test("e2e: a GPT stick with a damaged table or backup is reported") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let img = try env.image(mebibytes: 300)
        let installer = Installer(assets: env.assets)
        var o = InstallOptions()
        o.style = .gpt
        _ = try installer.install(.image(img), options: o)
        func failing() throws -> Set<CheckID> { Set(try installer.verify(.image(img)).filter { !$0.ok }.map(\.id)) }
        try expectEqual(try failing(), [])

        let backupTable = UInt64(300 * 2048 - 33) * 512
        let original = try rawRead(img, backupTable + 100, 1)
        try rawWrite(img, backupTable + 100, Data([original[0] ^ 0xFF]))
        try expect(try failing().contains(.gptTable), "damaged backup went unnoticed")
        try rawWrite(img, backupTable + 100, original)
        try expectEqual(try failing(), [])

        let primary = try rawRead(img, 512 + 40, 1)
        try rawWrite(img, 512 + 40, Data([primary[0] ^ 0xFF]))
        try expect(try failing().contains(.gptTable), "damaged primary header went unnoticed")
    }

    test("e2e: installing MBR over a GPT stick leaves no ghost GPT for macOS") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let img = try env.image(mebibytes: 300)
        let installer = Installer(assets: env.assets)
        var g = InstallOptions()
        g.style = .gpt
        _ = try installer.install(.image(img), options: g)
        var m = InstallOptions()
        m.keepImageAttached = true
        let result = try installer.install(.image(img), options: m)
        defer { DiskImage.detach(result.diskID) }
        try expectEqual(try macOSView(of: result.diskID).scheme, "FDisk_partition_scheme")
        DiskImage.detach(result.diskID)
        try expect(try installer.verify(.image(img)).allSatisfy(\.ok))
        try expectEqual(try Installer.info(.image(img)).style, .mbr)
    }

    test("e2e: Secure Boot off: the real GRUB is BOOTX64.EFI; update keeps it off; --secure-boot flips it back") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let img = try env.image(mebibytes: 300)
        let old = try env.assets(version: "9.9.8")
        var o = InstallOptions()
        o.secureBoot = false
        let installer = Installer(assets: old)
        let result = try installer.install(.image(img), options: o)
        try expect(!result.secureBoot)
        let layout = result.layout
        let work = try Installer.makeWorkDir()
        defer { try? FileManager.default.removeItem(at: work) }
        try expectEqual(
            try efiBytes(img, start: layout.efiStart),
            try Data(contentsOf: try VentoyEFI.imageWithoutSecureBoot(from: old.efiImage, in: work)))
        var stick = try Installer.info(.image(img))
        try expect(!stick.secureBoot)
        try expectEqual(stick.version, "9.9.8")
        try expect(try installer.verify(.image(img)).allSatisfy(\.ok), "verify must expect the Secure-Boot-off image")

        // update to a newer version with no option: the setting is kept
        let new = try env.assets(version: "9.9.9")
        let updated = try Installer(assets: new).update(.image(img))
        try expect(updated.wrote)
        try expect(!updated.secureBoot)
        try expectEqual(updated.from, "9.9.8")
        try expectEqual(
            try efiBytes(img, start: layout.efiStart),
            try Data(contentsOf: try VentoyEFI.imageWithoutSecureBoot(from: new.efiImage, in: work)))

        // the same version, but Secure Boot on again: that is a change, so it writes
        var back = UpdateOptions()
        back.secureBoot = true
        let flipped = try Installer(assets: new).update(.image(img), options: back)
        try expect(flipped.wrote && flipped.secureBoot)
        try expectEqual(try efiBytes(img, start: layout.efiStart), try Data(contentsOf: new.efiImage))
        stick = try Installer.info(.image(img))
        try expect(stick.secureBoot)
    }

    test(
        "e2e: update goes from an older Ventoy to a newer one and keeps identity, signature, table, data and reserved sectors"
    ) {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let img = try env.image(mebibytes: 300)
        let old = try env.assets(version: "9.9.8")
        _ = try Installer(assets: old).install(.image(img))
        let layout = try DiskLayout(totalSectors: 300 * 2048)

        let identity = try rawRead(img, 384, 16)
        let signatureAndTable = try rawRead(img, 440, 72)
        let dataOffset = UInt64(200_000) * 512
        try rawWrite(img, dataOffset, Data("MY-ISO".utf8) + Data(count: 506))
        let reservedOffset = UInt64(2040) * 512
        let reserved = FATImage.blob("kept-by-ventoy", 8 * 512)
        try rawWrite(img, reservedOffset, reserved)

        let new = try env.assets(version: "9.9.9")
        let r = try Installer(assets: new).update(.image(img))
        try expect(r.wrote)
        try expectEqual(r.from, "9.9.8")
        try expectEqual(r.to, "9.9.9")
        try expectEqual(try rawRead(img, 384, 16), identity, "the stick identity changed")
        try expectEqual(try rawRead(img, 440, 72), signatureAndTable, "the signature or table changed")
        try expectEqual(try rawRead(img, dataOffset, 6), Data("MY-ISO".utf8), "data in partition 1 was touched")
        try expectEqual(try rawRead(img, reservedOffset, 8 * 512), reserved, "sectors 2040-2047 were not preserved")
        try expectEqual(try efiBytes(img, start: layout.efiStart), try Data(contentsOf: new.efiImage))
        try expectEqual(try Installer.info(.image(img)).version, "9.9.9")
        try expect(try Installer(assets: new).verify(.image(img)).allSatisfy(\.ok))
    }

    test("e2e: update does nothing when the stick already has this version or a newer one, unless forced") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let img = try env.image(mebibytes: 300)
        let installer = Installer(assets: env.assets)
        _ = try installer.install(.image(img))
        let before = try (FileManager.default.attributesOfItem(atPath: img.path)[.modificationDate] as? Date) ?? Date()
        let sector0 = try rawRead(img, 0, 512)
        Thread.sleep(forTimeInterval: 1.1)  // so a write would show in the modification time

        let same = try installer.update(.image(img))
        try expect(!same.wrote, "same version must not be rewritten")
        try expectEqual(same.from, "9.9.9")
        try expectEqual(try rawRead(img, 0, 512), sector0)
        let after = try (FileManager.default.attributesOfItem(atPath: img.path)[.modificationDate] as? Date) ?? Date()
        try expectEqual(after, before, "the image was written to")

        // a newer stick is not downgraded
        let older = try env.assets(version: "9.9.1")
        try expect(!(try Installer(assets: older).update(.image(img))).wrote)
        // and the comparison is numeric: 9.9.10 is newer than 9.9.9
        let newest = try env.assets(version: "9.9.10")
        try expect(try Installer(assets: newest).update(.image(img)).wrote)

        var force = UpdateOptions()
        force.force = true
        try expect(try Installer(assets: older).update(.image(img), options: force).wrote, "force must rewrite")
        try expectEqual(try Installer.info(.image(img)).version, "9.9.1")
    }

    test("e2e: update repairs damaged GRUB, boot code and EFI when forced, and leaves everything else alone") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let img = try env.image(mebibytes: 300)
        let installer = Installer(assets: env.assets)
        _ = try installer.install(.image(img))
        let layout = try DiskLayout(totalSectors: 300 * 2048)

        let tail = try rawRead(img, 440, 72)
        let identity = try rawRead(img, 384, 16)
        let dataOffset = UInt64(200_000) * 512
        try rawWrite(img, dataOffset, Data("MY-ISO".utf8) + Data(count: 506))
        try rawWrite(img, 100 * 512, Data(count: 512))  // wreck GRUB
        try rawWrite(img, 0, Data(count: 100))  // wreck the start of the boot code
        try rawWrite(img, layout.efiStart * 512 + 1_048_576, Data(repeating: 0xFF, count: 512))  // wreck the EFI
        try expect(!(try installer.verify(.image(img))).allSatisfy(\.ok), "damage not detected")

        var force = UpdateOptions()
        force.force = true
        try expect(try installer.update(.image(img), options: force).wrote)
        try expectEqual(try rawRead(img, 440, 72), tail, "signature/table changed")
        try expectEqual(try rawRead(img, 384, 16), identity, "identity changed")
        try expectEqual(try rawRead(img, dataOffset, 6), Data("MY-ISO".utf8), "data in partition 1 was touched")
        try expect(try installer.verify(.image(img)).allSatisfy(\.ok))
    }

    test("e2e: a stick made without an identity (older builds) is told so, and an update gives it one") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let img = try env.image(mebibytes: 300)
        let installer = Installer(assets: env.assets)
        _ = try installer.install(.image(img))
        try rawWrite(img, 384, Data(count: 16))
        // the first partition inactive and the second active: how some old tools left a stick
        var s0 = try rawRead(img, 0, 512)
        s0[446] = 0x00
        s0[462] = 0x80
        try rawWrite(img, 0, s0)
        let signature = try rawRead(img, 0x1B8, 4)

        let failing = try installer.verify(.image(img)).filter { !$0.ok }.map(\.id)
        try expect(failing.contains(.diskUUID), "missing identity must be reported: \(failing)")
        try expect(!(try Installer.info(.image(img))).hasDiskUUID)

        var force = UpdateOptions()
        force.force = true
        _ = try installer.update(.image(img), options: force)
        try expect(try rawRead(img, 384, 16).contains { $0 != 0 }, "no identity was created")
        try expectEqual(try rawRead(img, 0x1B8, 4), signature)
        let e = try entries(img)
        try expect(e[0].active && !e[1].active, "the active flag was not moved back to partition 1")
        try expect(try installer.verify(.image(img)).allSatisfy(\.ok))
    }

    test("e2e: verify points exactly at what is wrong") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let img = try env.image(mebibytes: 300)
        let installer = Installer(assets: env.assets)
        _ = try installer.install(.image(img))
        let layout = try DiskLayout(totalSectors: 300 * 2048)

        func failing() throws -> Set<CheckID> { Set(try installer.verify(.image(img)).filter { !$0.ok }.map(\.id)) }
        try expectEqual(try failing(), [])

        try rawWrite(img, layout.efiStart * 512 + 5_000_000, Data([0x42]))
        try expectEqual(try failing(), [.efiImage])
        try rawWrite(img, layout.efiStart * 512 + 5_000_000, Data([0x00]))  // undo

        let core = try rawRead(img, 512 + 10, 1)
        try rawWrite(img, 512 + 10, Data([core[0] ^ 0xFF]))
        try expectEqual(try failing(), [.coreImage])
        try rawWrite(img, 512 + 10, core)

        // the reserved sectors 2040-2047 are not compared: Ventoy keeps its own data there
        try rawWrite(img, 2041 * 512, Data(repeating: 0x5A, count: 512))
        try expectEqual(try failing(), [])

        let b = try rawRead(img, 7, 1)
        try rawWrite(img, 7, Data([b[0] ^ 0xFF]))
        try expectEqual(try failing(), [.bootCode])
        try rawWrite(img, 7, b)

        // the identity lives inside the boot code area but must not count as boot code
        try rawWrite(img, 384, Data(repeating: 0x11, count: 16))
        try expectEqual(try failing(), [])

        try rawWrite(img, 510, Data([0, 0]))
        try expectEqual(try failing(), [.mbrTable])
    }

    test("e2e: update refuses a blank image, a wrong EFI label, and a GPT without our partitions") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let installer = Installer(assets: env.assets)

        let blank = try env.image(mebibytes: 300)
        try expectThrows({ _ = try installer.update(.image(blank)) }, isNotVentoy)

        let img = try env.image(mebibytes: 300)
        _ = try installer.install(.image(img))
        let layout = try DiskLayout(totalSectors: 300 * 2048)
        try rawWrite(img, layout.efiStart * 512 + 0x2B, Data("OTHERLABEL ".utf8))
        try expectThrows({ _ = try installer.update(.image(img)) }, isNotVentoy)
        try expectThrows({ _ = try Installer.info(.image(img)) }, isNotVentoy)
        // and nothing was written on refusal: GRUB is still the same
        try expectEqual(try rawRead(img, 512, 5000), env.assets.coreImage)

        // a GPT disk that is not ours: its table is broken
        let gpt = try env.image(mebibytes: 300)
        var o = InstallOptions()
        o.style = .gpt
        _ = try installer.install(.image(gpt), options: o)
        try rawWrite(gpt, 512 + 32, Data(repeating: 0x07, count: 8))
        try expectThrows({ _ = try installer.update(.image(gpt)) }, isNotVentoy)
    }

    test("e2e: install refuses a missing file, an odd size, a small image, a bad volume name") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let installer = Installer(assets: env.assets)
        func isImageError(_ e: Error) -> Bool {
            (e as? InstallError).map { if case .image = $0 { true } else { false } } ?? false
        }

        try expectThrows(
            { _ = try installer.install(.image(env.dir.appendingPathComponent("missing.img"))) }, isImageError)
        let odd = env.dir.appendingPathComponent("odd.img")
        try Data(count: 300 * 1_048_576 + 1).write(to: odd)
        try expectThrows({ _ = try installer.install(.image(odd)) }, isImageError)

        let small = try env.image(mebibytes: 90)
        try expectThrows({ _ = try installer.install(.image(small)) }) {
            ($0 as? LayoutError).map { if case .tooSmall = $0 { true } else { false } } ?? false
        }
        try expectEqual(try rawRead(small, 0, 512), Data(count: 512), "the small image was changed")

        let ok = try env.image(mebibytes: 300)
        for bad in ["", "a/b", "colon:name", "NAME_TOO_LONG_X", "quote'", "nl\n"] {
            var o = InstallOptions()
            o.label = bad
            try expectThrows({ _ = try installer.install(.image(ok), options: o) }) {
                ($0 as? InstallError).map { if case .badLabel = $0 { true } else { false } } ?? false
            }
        }
        try expectEqual(try rawRead(ok, 0, 512), Data(count: 512), "an invalid name must write nothing")
    }

    test("e2e: the command line: info, install --gpt --no-secure-boot, update, verify on an image") {
        let env = try makeE2EEnv()
        defer { env.cleanup() }
        let img = env.dir.appendingPathComponent("cli.img")
        let pkg = env.assets.efiImage.deletingLastPathComponent().path
        try expectEqual(
            CLI.run([
                "bootstick", "install", img.path, "--create-size", "300", "--gpt", "--no-secure-boot", "--package", pkg,
            ]), 0)
        try expectEqual(CLI.run(["bootstick", "info", img.path]), 0)
        try expectEqual(CLI.run(["bootstick", "info", img.path, "--json"]), 0)
        let stick = try Installer.info(.image(img))
        try expectEqual(stick.style, .gpt)
        try expect(!stick.secureBoot)
        try expectEqual(CLI.run(["bootstick", "verify", img.path, "--package", pkg]), 0)
        try expectEqual(CLI.run(["bootstick", "update", img.path, "--package", pkg]), 0, "up to date is success")
        try expectEqual(CLI.run(["bootstick", "update", img.path, "--package", pkg, "--secure-boot", "--force"]), 0)
        try expect(try Installer.info(.image(img)).secureBoot)
        // option mistakes are usage errors, not crashes
        try expectEqual(CLI.run(["bootstick", "update", img.path, "--package", pkg, "--gpt"]), 64)
        try expectEqual(
            CLI.run(["bootstick", "update", img.path, "--package", pkg, "--secure-boot", "--no-secure-boot"]), 64)
        try expectEqual(
            CLI.run(["bootstick", "install", img.path, "--package", pkg, "--secure-boot", "--no-secure-boot"]), 64)
    }
}
