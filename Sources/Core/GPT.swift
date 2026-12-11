import Foundation

/// CRC-32 as the GPT uses it (the zlib polynomial, reflected).
enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in data { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}

/// A GUID in its on-disk form: the first three fields little-endian, the rest as is.
struct GUID: Equatable {
    let bytes: [UInt8]  // 16

    init(bytes: [UInt8]) {
        precondition(bytes.count == 16)
        self.bytes = bytes
    }

    static func random() -> GUID { GUID(bytes: (0..<16).map { _ in UInt8.random(in: 0...255) }) }

    /// "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7" → on-disk bytes.
    init?(_ text: String) {
        let hex = text.replacingOccurrences(of: "-", with: "")
        guard hex.count == 32 else { return nil }
        var raw: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            raw.append(byte)
            index = next
        }
        let swapped =
            Array(raw[0..<4].reversed()) + Array(raw[4..<6].reversed()) + Array(raw[6..<8].reversed()) + raw[8..<16]
        self.init(bytes: swapped)
    }

    /// Microsoft basic data: what Ventoy gives both of its partitions on a GPT stick.
    static let basicData = GUID("EBD0A0A2-B9E5-4433-87C0-68B6B72699C7")!
    static let zero = GUID(bytes: [UInt8](repeating: 0, count: 16))
}

enum GPTError: LocalizedError {
    case badHeader(String)
    case badTable(String)

    var errorDescription: String? {
        switch self {
        case .badHeader(let why): return L.gptBadHeader.format(why)
        case .badTable(let why): return L.gptBadTable.format(why)
        }
    }
}

/// The GUID Partition Table, in the exact shape Ventoy writes: 128 entries of 128 bytes, header at LBA 1, a backup
/// table and header in the last 33 sectors.
enum GPT {
    static let signature = Array("EFI PART".utf8)
    static let headerSize = 92
    static let entryCount = 128
    static let entrySize = 128
    static let tableSectors = 32
    static let firstUsable: UInt64 = 34
    /// Attribute bit 63, "do not automount": what Ventoy sets on its EFI partition.
    static let noAutomount: UInt64 = 0x8000_0000_0000_0000

    struct Entry: Equatable {
        var type: GUID
        var unique: GUID
        var first: UInt64
        var last: UInt64
        var attributes: UInt64
        var name: String

        var sectors: UInt64 { last >= first ? last - first + 1 : 0 }
        var isEmpty: Bool { type == .zero }
    }

    struct Header: Equatable {
        var myLBA: UInt64
        var alternateLBA: UInt64
        var firstUsable: UInt64
        var lastUsable: UInt64
        var diskGUID: GUID
        var entriesLBA: UInt64
        var entryCount: Int
        var entrySize: Int
        var entriesCRC: UInt32
    }

    struct Table: Equatable {
        var header: Header
        var entries: [Entry]  // all 128, empty ones included
    }

    // MARK: - Building

    /// The two copies Ventoy writes: LBA 1…33 (header + table) and the last 33 sectors (table + header).
    static func build(
        layout: DiskLayout, diskGUID: GUID, dataGUID: GUID, efiGUID: GUID
    ) -> (primary: Data, backup: Data) {
        let data = Entry(
            type: .basicData, unique: dataGUID, first: DiskLayout.dataStart,
            last: layout.efiStart - 1, attributes: 0, name: "Ventoy")
        let efi = Entry(
            type: .basicData, unique: efiGUID, first: layout.efiStart,
            last: layout.efiEnd - 1, attributes: noAutomount, name: "VTOYEFI")
        let table = tableBytes([data, efi])
        let last = layout.totalSectors - 1
        let primaryHeader = headerBytes(
            Header(
                myLBA: 1, alternateLBA: last, firstUsable: firstUsable, lastUsable: layout.totalSectors - 34,
                diskGUID: diskGUID, entriesLBA: 2, entryCount: entryCount, entrySize: entrySize,
                entriesCRC: CRC32.checksum(table)))
        let backupHeader = headerBytes(
            Header(
                myLBA: last, alternateLBA: 1, firstUsable: firstUsable, lastUsable: layout.totalSectors - 34,
                diskGUID: diskGUID, entriesLBA: layout.totalSectors - DiskLayout.gptBackupSectors,
                entryCount: entryCount,
                entrySize: entrySize, entriesCRC: CRC32.checksum(table)))
        return (primaryHeader + table, table + backupHeader)
    }

    static func tableBytes(_ entries: [Entry]) -> Data {
        var out = Data(count: entryCount * entrySize)
        for (i, e) in entries.enumerated() {
            var d = Data(e.type.bytes)
            d.append(contentsOf: e.unique.bytes)
            d.append(le64(e.first))
            d.append(le64(e.last))
            d.append(le64(e.attributes))
            var name = Data()
            for unit in e.name.utf16.prefix(36) { name.append(contentsOf: [UInt8(unit & 0xFF), UInt8(unit >> 8)]) }
            name.append(Data(count: 72 - name.count))
            d.append(name)
            out.replaceSubrange(i * entrySize..<(i + 1) * entrySize, with: d)
        }
        return out
    }

    /// A whole 512-byte sector: the 92-byte header (with its CRC) and zeros.
    static func headerBytes(_ h: Header) -> Data {
        var d = Data(signature)
        d.append(contentsOf: [0, 0, 1, 0])  // revision 1.0
        d.append(le32(UInt32(headerSize)))
        d.append(le32(0))  // CRC, filled below
        d.append(le32(0))  // reserved
        d.append(le64(h.myLBA))
        d.append(le64(h.alternateLBA))
        d.append(le64(h.firstUsable))
        d.append(le64(h.lastUsable))
        d.append(contentsOf: h.diskGUID.bytes)
        d.append(le64(h.entriesLBA))
        d.append(le32(UInt32(h.entryCount)))
        d.append(le32(UInt32(h.entrySize)))
        d.append(le32(h.entriesCRC))
        d.replaceSubrange(16..<20, with: le32(CRC32.checksum(d)))
        d.append(Data(count: 512 - d.count))
        return d
    }

    // MARK: - Reading

    /// Parses one copy. `headerSector` is the 512-byte header; `tableBytes` the 128 × 128 bytes it points to.
    static func parse(headerSector: Data, tableBytes rawTable: Data) throws -> Table {
        let h = Data(headerSector)  // zero-based copies: callers pass slices
        let tableBytes = Data(rawTable)
        guard h.count >= 512, Array(h[0..<8]) == signature else { throw GPTError.badHeader(L.gptNoSignature.string) }
        var forCRC = Data(h[0..<headerSize])
        forCRC.replaceSubrange(16..<20, with: Data(count: 4))
        guard CRC32.checksum(forCRC) == u32(h, 16) else { throw GPTError.badHeader(L.gptHeaderCRC.string) }
        let header = Header(
            myLBA: u64(h, 24), alternateLBA: u64(h, 32), firstUsable: u64(h, 40), lastUsable: u64(h, 48),
            diskGUID: GUID(bytes: Array(h[56..<72])), entriesLBA: u64(h, 72), entryCount: Int(u32(h, 80)),
            entrySize: Int(u32(h, 84)), entriesCRC: u32(h, 88))
        guard header.entryCount == entryCount, header.entrySize == entrySize else {
            throw GPTError.badHeader(L.gptUnexpectedSizes.string)
        }
        guard tableBytes.count >= entryCount * entrySize,
            CRC32.checksum(tableBytes.prefix(entryCount * entrySize)) == header.entriesCRC
        else { throw GPTError.badTable(L.gptTableCRC.string) }
        let base = tableBytes.startIndex
        let entries = (0..<entryCount).map { i -> Entry in
            let o = base + i * entrySize
            let chunk = tableBytes.subdata(in: o..<o + entrySize)
            var units: [UInt16] = []
            for j in stride(from: 56, to: 128, by: 2) {
                let u = UInt16(chunk[j]) | UInt16(chunk[j + 1]) << 8
                if u == 0 { break }
                units.append(u)
            }
            return Entry(
                type: GUID(bytes: Array(chunk[0..<16])), unique: GUID(bytes: Array(chunk[16..<32])),
                first: u64(chunk, 32), last: u64(chunk, 40), attributes: u64(chunk, 48),
                name: String(decoding: units, as: UTF16.self))
        }
        return Table(header: header, entries: entries)
    }

    /// Reads and validates the primary copy; the backup is read too and must agree on the table.
    static func read(_ store: BlockStore, totalSectors: UInt64) throws -> (table: Table, backupOK: Bool) {
        let primary = try store.read(at: 512, length: 33 * 512)
        let table = try parse(headerSector: primary.prefix(512), tableBytes: primary.dropFirst(512))
        let backupStart = (totalSectors - DiskLayout.gptBackupSectors) * 512
        var backupOK = false
        if let backup = try? store.read(at: backupStart, length: 33 * 512),
            let copy = try? parse(headerSector: backup.suffix(512), tableBytes: backup.prefix(32 * 512))
        {
            backupOK = copy.entries == table.entries && copy.header.diskGUID == table.header.diskGUID
        }
        return (table, backupOK)
    }

    /// Sets "do not automount" on a partition named VTOY… and rewrites both CRCs, in the primary and the backup copy.
    /// Returns whether anything changed.
    @discardableResult
    static func ensureEFIAttribute(_ store: BlockStore, totalSectors: UInt64) throws -> Bool {
        var changed = false
        let backupStart = (totalSectors - DiskLayout.gptBackupSectors) * 512
        // primary: header at sector 0 of the block, table after it; backup: table first, header last
        for (offset, headerFirst) in [(UInt64(512), true), (backupStart, false)] {
            var block = try store.read(at: offset, length: 33 * 512)
            let tableRange = headerFirst ? 512..<(33 * 512) : 0..<(32 * 512)
            let headerRange = headerFirst ? 0..<512 : (32 * 512)..<(33 * 512)
            var table = block.subdata(in: tableRange)
            let entry1 = 1 * entrySize
            let name = table.subdata(in: entry1 + 56..<entry1 + 64)
            guard name[0] == UInt8(ascii: "V"), name[2] == UInt8(ascii: "T"), name[4] == UInt8(ascii: "O"),
                name[6] == UInt8(ascii: "Y")
            else { return changed }
            if u64(table, entry1 + 48) == noAutomount { continue }
            table.replaceSubrange(entry1 + 48..<entry1 + 56, with: le64(noAutomount))
            var header = block.subdata(in: headerRange)
            header.replaceSubrange(88..<92, with: le32(CRC32.checksum(table)))
            header.replaceSubrange(16..<20, with: Data(count: 4))
            header.replaceSubrange(16..<20, with: le32(CRC32.checksum(header.prefix(headerSize))))
            block.replaceSubrange(tableRange, with: table)
            block.replaceSubrange(headerRange, with: header)
            try store.write(block, at: offset)
            changed = true
        }
        return changed
    }

    // MARK: - Byte helpers

    static func le32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    static func le64(_ v: UInt64) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }

    static func u32(_ d: Data, _ o: Int) -> UInt32 {
        let b = d.startIndex + o
        return UInt32(d[b]) | UInt32(d[b + 1]) << 8 | UInt32(d[b + 2]) << 16 | UInt32(d[b + 3]) << 24
    }

    static func u64(_ d: Data, _ o: Int) -> UInt64 { UInt64(u32(d, o)) | UInt64(u32(d, o + 4)) << 32 }
}
