import Foundation

struct PartitionEntry: Equatable {
    var active: Bool
    var type: UInt8
    var startLBA: UInt32
    var sectors: UInt32

    var endLBA: UInt64 { UInt64(startLBA) + UInt64(sectors) }
}

enum MBRError: LocalizedError {
    case badTemplate(String)
    case badSector

    var errorDescription: String? {
        switch self {
        case .badTemplate(let why): return L.mbrBadTemplate.format(why)
        case .badSector: return L.mbrBadSector.string
        }
    }
}

enum MBR {
    static let signatureOffset = 0x1FE
    static let diskSignatureOffset = 0x1B8
    static let tableOffset = 0x1BE
    /// Bytes 0..<440 are boot code; 440..<446 the disk signature; 446.. the table.
    static let codeSize = 440

    static func validateTemplate(_ template: Data) throws {
        guard template.count == 512 else {
            throw MBRError.badTemplate(L.mbrTemplateSize.format(String(template.count)))
        }
        guard template[510] == 0x55, template[511] == 0xAA else {
            throw MBRError.badTemplate(L.mbrTemplateNoSignature.string)
        }
    }

    /// Where Ventoy stores a random 16-byte identity of the stick inside the boot code area. Its tools and the
    /// Windows boot path use it to find the right disk again once the ISO is running.
    static let diskUUIDOffset = 384
    static let diskUUIDSize = 16
    /// boot.img's "kernel sector" (low byte): where GRUB's core.img starts. 1 for MBR; Ventoy's GPT layout puts it at 34.
    static let kernelSectorOffset = 92
    static let gptKernelSector: UInt8 = 0x22

    static func randomUUID() -> Data { Data((0..<diskUUIDSize).map { _ in UInt8.random(in: 0...255) }) }

    /// Builds sector 0: the boot code of Ventoy's boot.img, the stick's identity and signature, and the table.
    /// MBR style: the data partition (active, 0x07) and the EFI partition (0xEF) at the end.
    /// GPT style: a protective table with one 0xEE entry covering the disk.
    static func build(
        template: Data, layout: DiskLayout, diskSignature: UInt32 = UInt32.random(in: 1...UInt32.max),
        diskUUID: Data = MBR.randomUUID()
    ) throws -> Data {
        try validateTemplate(template)
        precondition(diskUUID.count == diskUUIDSize)
        var mbr = Data(template)
        if layout.style == .gpt { mbr[kernelSectorOffset] = gptKernelSector }
        mbr.replaceSubrange(diskUUIDOffset..<diskUUIDOffset + diskUUIDSize, with: diskUUID)
        withUnsafeBytes(of: diskSignature.littleEndian) {
            mbr.replaceSubrange(diskSignatureOffset..<diskSignatureOffset + 4, with: $0)
        }
        mbr[diskSignatureOffset + 4] = 0
        mbr[diskSignatureOffset + 5] = 0
        switch layout.style {
        case .mbr:
            let data = PartitionEntry(
                active: true, type: 0x07, startLBA: UInt32(DiskLayout.dataStart), sectors: UInt32(layout.dataSectors))
            let efi = PartitionEntry(
                active: false, type: 0xEF, startLBA: UInt32(layout.efiStart), sectors: UInt32(DiskLayout.efiSectors))
            mbr.replaceSubrange(tableOffset..<tableOffset + 16, with: encode(data))
            mbr.replaceSubrange(tableOffset + 16..<tableOffset + 32, with: encode(efi))
        case .gpt:
            let protective = PartitionEntry(
                active: false, type: 0xEE, startLBA: 1,
                sectors: UInt32(min(layout.totalSectors - 1, UInt64(UInt32.max))))
            mbr.replaceSubrange(tableOffset..<tableOffset + 16, with: encode(protective))
            mbr.replaceSubrange(tableOffset + 16..<tableOffset + 32, with: Data(count: 16))
        }
        mbr.replaceSubrange(tableOffset + 32..<tableOffset + 64, with: Data(count: 32))
        mbr[510] = 0x55
        mbr[511] = 0xAA
        return mbr
    }

    static func parse(_ sector: Data) throws -> [PartitionEntry] {
        guard sector.count >= 512, sector[sector.startIndex + 510] == 0x55, sector[sector.startIndex + 511] == 0xAA
        else {
            throw MBRError.badSector
        }
        let base = sector.startIndex
        return (0..<4).map { i in
            let o = base + tableOffset + i * 16
            return PartitionEntry(
                active: sector[o] == 0x80,
                type: sector[o + 4],
                startLBA: readLE32(sector, o + 8),
                sectors: readLE32(sector, o + 12)
            )
        }
    }

    // MARK: - Internals

    static func encode(_ e: PartitionEntry) -> Data {
        var d = Data(count: 16)
        d[0] = e.active ? 0x80 : 0x00
        let start = chs(lba: e.startLBA)
        let end = chs(lba: UInt32(clamping: e.endLBA - 1))
        d.replaceSubrange(1..<4, with: start)
        d[4] = e.type
        d.replaceSubrange(5..<8, with: end)
        writeLE32(&d, 8, e.startLBA)
        writeLE32(&d, 12, e.sectors)
        return d
    }

    /// LBA → CHS (255 heads, 63 sectors/track). Beyond 1023 cylinders it becomes FE FF FF.
    static func chs(lba: UInt32) -> Data {
        let spt: UInt32 = 63, heads: UInt32 = 255
        let cylinder = lba / (heads * spt)
        if cylinder > 1023 { return Data([0xFE, 0xFF, 0xFF]) }
        let head = (lba / spt) % heads
        let sector = (lba % spt) + 1
        let byte1 = UInt8(head)
        let byte2 = UInt8((sector & 0x3F) | ((cylinder >> 2) & 0xC0))
        let byte3 = UInt8(cylinder & 0xFF)
        return Data([byte1, byte2, byte3])
    }

    static func readLE32(_ d: Data, _ o: Int) -> UInt32 {
        UInt32(d[o]) | UInt32(d[o + 1]) << 8 | UInt32(d[o + 2]) << 16 | UInt32(d[o + 3]) << 24
    }

    static func writeLE32(_ d: inout Data, _ o: Int, _ v: UInt32) {
        d[o] = UInt8(v & 0xFF)
        d[o + 1] = UInt8((v >> 8) & 0xFF)
        d[o + 2] = UInt8((v >> 16) & 0xFF)
        d[o + 3] = UInt8((v >> 24) & 0xFF)
    }
}
