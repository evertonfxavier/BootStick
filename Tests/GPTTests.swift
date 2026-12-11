import Foundation

private func total(_ gb: UInt64 = 31_457_280_000) -> UInt64 { gb / 512 }

func registerGPTTests() {
    test("crc32: standard vectors") {
        try expectEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF4_3926)
        try expectEqual(CRC32.checksum(Data()), 0)
        try expectEqual(CRC32.checksum(Data("a".utf8)), 0xE8B7_BE43)
    }

    test("guid: text form becomes the mixed-endian on-disk form") {
        try expectEqual(
            GUID.basicData.bytes,
            [0xA2, 0xA0, 0xD0, 0xEB, 0xE5, 0xB9, 0x33, 0x44, 0x87, 0xC0, 0x68, 0xB6, 0xB7, 0x26, 0x99, 0xC7])
        try expect(GUID("not a guid") == nil)
        try expect(GUID("EBD0A0A2-B9E5-4433-87C0-68B6B72699C") == nil, "one digit short")
    }

    test("gpt layout: the 31.5 GB stick, by the installer's own arithmetic") {
        // part2 starts at T - 33 - 65536 = 61374431, then down to a multiple of 8
        let l = try DiskLayout(totalSectors: 61_440_000, style: .gpt)
        try expectEqual(l.efiStart, 61_374_424)
        try expectEqual(l.dataSectors, 61_372_376)
        try expectEqual(l.efiEnd, 61_439_960)
        try expectEqual(l.reserveSectors, 40)  // 33 for the backup table + 7 of alignment
        try expect(l.efiEnd - 1 <= l.totalSectors - 34, "the EFI partition must end inside the usable area")
    }

    test("gpt layout: reserve counts the backup table, invariants hold, MBR layout is unchanged") {
        let l = try DiskLayout(totalSectors: 61_440_000, reserveMiB: 1024, style: .gpt)
        try expect(l.reserveSectors >= 1024 * 2048 + 33)
        try expectEqual(l.efiStart % 8, 0)
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            let t = UInt64.random(in: 200_000...20_000_000_000, using: &rng)
            guard
                let g = try? DiskLayout(
                    totalSectors: t, reserveMiB: UInt64.random(in: 0...2048, using: &rng), style: .gpt)
            else { continue }
            try expectEqual(g.efiStart % 8, 0)
            try expect(g.efiEnd - 1 <= t - 34, "EFI inside the usable area for \(t)")
            try expectEqual(g.dataSectors + DiskLayout.dataStart, g.efiStart)
            try expect(g.dataSectors >= DiskLayout.minDataSectors)
        }
        let mbr = try DiskLayout(totalSectors: 61_440_000)
        try expectEqual(mbr.efiStart, 61_374_464)
        try expectEqual(mbr.style, .mbr)
    }

    test("gpt layout: sticks above 2 TiB are GPT-only; GPT needs a little more room at the bottom") {
        let big: UInt64 = 6_000_000_000  // ~3 TB
        try expectThrows({ _ = try DiskLayout(totalSectors: big, style: .mbr) }) {
            ($0 as? LayoutError) == .tooLargeForMBR
        }
        _ = try DiskLayout(totalSectors: big, style: .gpt)
        try expectThrows({ _ = try DiskLayout(totalSectors: DiskLayout.minTotalBytes(.gpt) / 512 - 1, style: .gpt) })
        _ = try DiskLayout(totalSectors: DiskLayout.minTotalBytes(.gpt) / 512, style: .gpt)
    }

    test("gpt: built copies parse, agree with each other and with the layout") {
        let layout = try DiskLayout(totalSectors: total(), style: .gpt)
        let (primary, backup) = GPT.build(layout: layout, diskGUID: .random(), dataGUID: .random(), efiGUID: .random())
        try expectEqual(primary.count, 33 * 512)
        try expectEqual(backup.count, 33 * 512)
        let p = try GPT.parse(headerSector: primary.prefix(512), tableBytes: primary.dropFirst(512))
        let b = try GPT.parse(headerSector: backup.suffix(512), tableBytes: backup.prefix(32 * 512))
        try expectEqual(p.entries, b.entries)
        try expectEqual(p.header.diskGUID, b.header.diskGUID)
        try expectEqual(p.header.myLBA, 1)
        try expectEqual(p.header.alternateLBA, layout.totalSectors - 1)
        try expectEqual(b.header.myLBA, layout.totalSectors - 1)
        try expectEqual(b.header.alternateLBA, 1)
        try expectEqual(p.header.entriesLBA, 2)
        try expectEqual(b.header.entriesLBA, layout.totalSectors - 33)
        try expectEqual(p.header.firstUsable, 34)
        try expectEqual(p.header.lastUsable, layout.totalSectors - 34)
        let data = p.entries[0], efi = p.entries[1]
        try expectEqual(data.first, 2048)
        try expectEqual(data.last, layout.efiStart - 1)
        try expectEqual(data.name, "Ventoy")
        try expectEqual(efi.first, layout.efiStart)
        try expectEqual(efi.sectors, DiskLayout.efiSectors)
        try expectEqual(efi.name, "VTOYEFI")
        try expectEqual(efi.attributes, GPT.noAutomount)
        try expectEqual(data.type, .basicData)
        try expectEqual(efi.type, .basicData)
        try expect(data.unique != efi.unique)
        try expect(p.entries.dropFirst(2).allSatisfy(\.isEmpty))
    }

    test("gpt: a flipped byte in the header, the table or the signature is caught") {
        let layout = try DiskLayout(totalSectors: total(), style: .gpt)
        let (primary, _) = GPT.build(layout: layout, diskGUID: .random(), dataGUID: .random(), efiGUID: .random())
        func parse(_ d: Data) throws { _ = try GPT.parse(headerSector: d.prefix(512), tableBytes: d.dropFirst(512)) }
        try parse(primary)
        var h = primary; h[40] ^= 1
        try expectThrows({ try parse(h) }) {
            ($0 as? GPTError).map { if case .badHeader = $0 { true } else { false } } ?? false
        }
        var t = primary; t[512 + 5] ^= 1
        try expectThrows({ try parse(t) }) {
            ($0 as? GPTError).map { if case .badTable = $0 { true } else { false } } ?? false
        }
        var s = primary; s[0] = 0
        try expectThrows({ try parse(s) })
    }

    test(
        "gpt: the protective MBR carries Ventoy's boot code with the GPT kernel sector, the identity and one 0xEE entry"
    ) {
        let layout = try DiskLayout(totalSectors: total(), style: .gpt)
        var template = Data(count: 512)
        template[0] = 0xEB
        template[510] = 0x55
        template[511] = 0xAA
        let uuid = Data((1...16).map { UInt8($0) })
        let mbr = try MBR.build(template: template, layout: layout, diskSignature: 0x0102_0304, diskUUID: uuid)
        try expectEqual(mbr[MBR.kernelSectorOffset], 0x22)
        try expectEqual(mbr.subdata(in: 384..<400), uuid)
        let e = try MBR.parse(mbr)
        try expectEqual(
            e[0], PartitionEntry(active: false, type: 0xEE, startLBA: 1, sectors: UInt32(layout.totalSectors - 1)))
        try expect(e.dropFirst().allSatisfy { $0.type == 0 })
        // the same template as MBR keeps kernel sector 1
        let plain = try MBR.build(
            template: template, layout: try DiskLayout(totalSectors: total()), diskSignature: 1, diskUUID: uuid)
        try expectEqual(plain[MBR.kernelSectorOffset], 0)
    }

    test("gpt: a disk above 2 TiB gets a protective entry that saturates at 0xFFFFFFFF") {
        let layout = try DiskLayout(totalSectors: 6_000_000_000, style: .gpt)
        var template = Data(count: 512); template[510] = 0x55; template[511] = 0xAA
        let e = try MBR.parse(try MBR.build(template: template, layout: layout))
        try expectEqual(e[0].sectors, UInt32.max)
    }

    test("gpt: core.img goes at sector 34, trimmed to 2014 sectors, with the second-sector byte set") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let a = try TestAssets.make(in: dir)
        let gpt = a.coreArea(for: .gpt)
        try expectEqual(gpt.startLBA, 34)
        try expectEqual(gpt.data.count, 2014 * 512)
        try expectEqual(gpt.data[500], 0x23)
        try expectEqual(gpt.data.prefix(500), a.coreImage.prefix(500))
        let mbr = a.coreArea(for: .mbr)
        try expectEqual(mbr.startLBA, 1)
        try expectEqual(mbr.data.count, 2047 * 512)
        try expectEqual(mbr.data[500], a.coreImage[500], "MBR layout must not be patched")
    }

    test("gpt: ensureEFIAttribute sets the attribute and fixes both CRCs in both copies, once") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let layout = try DiskLayout(totalSectors: 300 * 2048, style: .gpt)
        var (primary, backup) = GPT.build(layout: layout, diskGUID: .random(), dataGUID: .random(), efiGUID: .random())
        // the way parted leaves it: no attribute on the second partition (and valid CRCs)
        func clearAttribute(_ block: inout Data, headerFirst: Bool) {
            let tableRange = headerFirst ? 512..<(33 * 512) : 0..<(32 * 512)
            let headerRange = headerFirst ? 0..<512 : (32 * 512)..<(33 * 512)
            var table = block.subdata(in: tableRange)
            table.replaceSubrange(128 + 48..<128 + 56, with: Data(count: 8))
            var header = block.subdata(in: headerRange)
            header.replaceSubrange(88..<92, with: GPT.le32(CRC32.checksum(table)))
            header.replaceSubrange(16..<20, with: Data(count: 4))
            header.replaceSubrange(16..<20, with: GPT.le32(CRC32.checksum(header.prefix(92))))
            block.replaceSubrange(tableRange, with: table)
            block.replaceSubrange(headerRange, with: header)
        }
        clearAttribute(&primary, headerFirst: true)
        clearAttribute(&backup, headerFirst: false)
        var disk = Data(count: Int(layout.totalSectors) * 512)
        disk.replaceSubrange(512..<512 + primary.count, with: primary)
        disk.replaceSubrange(Int(layout.totalSectors - 33) * 512..<Int(layout.totalSectors) * 512, with: backup)
        let io = try RawIO(
            path: { () -> String in
                let u = dir.appendingPathComponent("g.img"); try? disk.write(to: u); return u.path
            }(), writable: true)
        try expectEqual(try GPT.read(io, totalSectors: layout.totalSectors).table.entries[1].attributes, 0)
        try expect(try GPT.ensureEFIAttribute(io, totalSectors: layout.totalSectors), "should have changed")
        let after = try GPT.read(io, totalSectors: layout.totalSectors)
        try expectEqual(after.table.entries[1].attributes, GPT.noAutomount)
        try expect(after.backupOK, "backup must agree")
        try expect(
            !(try GPT.ensureEFIAttribute(io, totalSectors: layout.totalSectors)), "second run must change nothing")
    }

    test("stick info: reserve and data size are derived from the layout, for both styles") {
        for style in PartitionStyle.allCases {
            let layout = try DiskLayout(totalSectors: 61_440_000, reserveMiB: 512, style: style)
            let info = StickInfo(
                style: style, totalSectors: layout.totalSectors, dataStart: 2048, efiStart: layout.efiStart,
                version: "1", secureBoot: true, hasDiskUUID: true)
            try expectEqual(info.reserveMiB, 512, "\(style)")
            try expectEqual(info.dataSectors, layout.dataSectors)
        }
    }
}
