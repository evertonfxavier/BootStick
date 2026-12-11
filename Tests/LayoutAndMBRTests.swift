import Foundation

private func template() -> Data {
    var d = Data(count: 512)
    d[0] = 0xEB; d[1] = 0x63; d[2] = 0x90
    for i in 4..<440 { d[i] = UInt8((i * 7) % 251) }
    d[510] = 0x55; d[511] = 0xAA
    return d
}

func registerLayoutAndMBRTests() {
    // --- Layout ---

    test("layout: the real 31.5 GB drive (61,440,000 sectors) matches what was written by hand") {
        let l = try DiskLayout(totalSectors: 61_440_000)
        try expectEqual(l.efiStart, 61_374_464)
        try expectEqual(l.dataSectors, 61_372_416)
        try expectEqual(l.reserveSectors, 0)
        try expectEqual(l.efiEnd, 61_440_000)
    }

    test("layout: a 1 GiB reserve leaves the space after the EFI partition") {
        let l = try DiskLayout(totalSectors: 61_440_000, reserveMiB: 1024)
        try expect(l.reserveSectors >= 1024 * 2048, "reserve smaller than requested")
        try expect(l.reserveSectors < 1024 * 2048 + 8, "alignment slack too large")
        try expectEqual(l.efiStart % 8, 0)
        try expectEqual(l.dataSectors + DiskLayout.dataStart, l.efiStart)
    }

    test("layout: invariants over 500 random sizes") {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            let total = UInt64.random(in: 200_000...0xFFFF_FFFF, using: &rng)
            let reserve = UInt64.random(in: 0...2048, using: &rng)
            guard let l = try? DiskLayout(totalSectors: total, reserveMiB: reserve) else { continue }
            try expectEqual(l.efiStart % 8, 0)
            try expectEqual(l.dataSectors + DiskLayout.dataStart, l.efiStart)
            try expectEqual(l.efiStart + DiskLayout.efiSectors + l.reserveSectors, total)
            try expect(l.dataSectors >= DiskLayout.minDataSectors)
            try expect(l.reserveSectors >= reserve * 2048)
        }
    }

    test("layout: refuses a small disk, one above 2 TiB and an absurd reserve") {
        try expectThrows({ _ = try DiskLayout(totalSectors: 100_000) }) {
            ($0 as? LayoutError).map { if case .tooSmall = $0 { true } else { false } } ?? false
        }
        try expectThrows({ _ = try DiskLayout(totalSectors: 0x1_0000_0000 + 1) }) {
            ($0 as? LayoutError) == .tooLargeForMBR
        }
        try expectThrows({ _ = try DiskLayout(totalSectors: 1_000_000, reserveMiB: 100_000) }) {
            ($0 as? LayoutError) == .reserveTooLarge
        }
        try expectThrows({ _ = try DiskLayout(totalSectors: 1_000_000, reserveMiB: UInt64.max / 100) }) {
            ($0 as? LayoutError) == .reserveTooLarge
        }
    }

    test("layout: the accepted minimum is exactly 1 MiB + 32 MiB + 64 MiB") {
        let min = DiskLayout.dataStart + DiskLayout.efiSectors + DiskLayout.minDataSectors
        _ = try DiskLayout(totalSectors: min)
        try expectThrows({ _ = try DiskLayout(totalSectors: min - 1) })
    }

    test("byte formatting") {
        try expectEqual(ByteFormat.string(512), "512 B")
        try expectEqual(ByteFormat.string(31_457_280_000), "31.5 GB")
    }

    // --- MBR ---

    test("mbr: the real drive's table (golden): active data 07 + EFI EF") {
        let layout = try DiskLayout(totalSectors: 61_440_000)
        let mbr = try MBR.build(template: template(), layout: layout, diskSignature: 0xFCBA_7EF2)
        try expectEqual(mbr.count, 512)
        let table = Array(mbr[0x1B8..<0x1FE])
        let expected: [UInt8] =
            [
                0xF2, 0x7E, 0xBA, 0xFC, 0x00, 0x00,  // disk signature
                // data: active, type 07, starts at 2048, 61,372,416 sectors
                0x80, 0x20, 0x21, 0x00, 0x07, 0xFE, 0xFF, 0xFF, 0x00, 0x08, 0x00, 0x00, 0x00, 0x78, 0xA8, 0x03,
                // EFI: type EF, starts at 61,374,464, 65,536 sectors
                0x00, 0xFE, 0xFF, 0xFF, 0xEF, 0xFE, 0xFF, 0xFF, 0x00, 0x80, 0xA8, 0x03, 0x00, 0x00, 0x01, 0x00,
            ] + [UInt8](repeating: 0, count: 32)
        try expectEqual(table, expected)
        try expectEqual(mbr[510], 0x55)
        try expectEqual(mbr[511], 0xAA)
    }

    test("mbr: the template's boot code is kept and parse returns what was built") {
        let layout = try DiskLayout(totalSectors: 2_000_000)
        let t = template()
        let uuid = Data((1...16).map { UInt8($0) })
        let mbr = try MBR.build(template: t, layout: layout, diskSignature: 1, diskUUID: uuid)
        // the boot code is the template's, except the stick's own identity at offset 384
        var expectedCode = Data(t.prefix(MBR.codeSize))
        expectedCode.replaceSubrange(384..<400, with: uuid)
        try expectEqual(mbr.prefix(MBR.codeSize), expectedCode)
        let e = try MBR.parse(mbr)
        try expectEqual(
            e[0], PartitionEntry(active: true, type: 0x07, startLBA: 2048, sectors: UInt32(layout.dataSectors)))
        try expectEqual(
            e[1], PartitionEntry(active: false, type: 0xEF, startLBA: UInt32(layout.efiStart), sectors: 65_536))
        try expectEqual(e[2].type, 0)
        try expectEqual(e[3].type, 0)
    }

    test("mbr: the disk signature changes between writes, the rest is equal") {
        let layout = try DiskLayout(totalSectors: 2_000_000)
        let a = try MBR.build(template: template(), layout: layout)
        let b = try MBR.build(template: template(), layout: layout, diskSignature: 0xDEAD_BEEF)
        try expectEqual(a[0x1BE...], b[0x1BE...])
        try expectEqual(b[0x1B8], 0xEF)
    }

    test("mbr: CHS of 2048 is 0/32/33 and beyond 1023 cylinders it becomes FE FF FF") {
        try expectEqual(Array(MBR.chs(lba: 2048)), [0x20, 0x21, 0x00])
        try expectEqual(Array(MBR.chs(lba: 0)), [0x00, 0x01, 0x00])
        try expectEqual(Array(MBR.chs(lba: 16_450_560)), [0xFE, 0xFF, 0xFF])
    }

    test("mbr: an invalid template and a sector without a signature are refused") {
        let layout = try DiskLayout(totalSectors: 2_000_000)
        try expectThrows({ _ = try MBR.build(template: Data(count: 100), layout: layout) })
        var noSig = template(); noSig[511] = 0
        try expectThrows({ _ = try MBR.build(template: noSig, layout: layout) })
        try expectThrows({ _ = try MBR.parse(noSig) })
    }

    test("mbr: parse works on a Data slice (startIndex != 0)") {
        let layout = try DiskLayout(totalSectors: 2_000_000)
        let mbr = try MBR.build(template: template(), layout: layout, diskSignature: 5)
        let padded = Data(count: 100) + mbr
        let slice = padded[100...]
        try expectEqual(try MBR.parse(slice), try MBR.parse(mbr))
    }
}
