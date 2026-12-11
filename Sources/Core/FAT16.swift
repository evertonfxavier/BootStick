import Foundation

/// Anything that can be read and written by byte offset: a raw device, an image file, or a window into either.
protocol BlockStore: AnyObject {
    func read(at offset: UInt64, length: Int) throws -> Data
    func write(_ data: Data, at offset: UInt64) throws
}

extension RawIO: BlockStore {}

/// A window that starts `base` bytes into another store (a partition inside a disk).
final class OffsetStore: BlockStore {
    private let inner: BlockStore
    private let base: UInt64

    init(_ inner: BlockStore, base: UInt64) {
        self.inner = inner
        self.base = base
    }

    func read(at offset: UInt64, length: Int) throws -> Data { try inner.read(at: base + offset, length: length) }
    func write(_ data: Data, at offset: UInt64) throws { try inner.write(data, at: base + offset) }
}

enum FATError: LocalizedError, Equatable {
    case notFAT16(String)
    case corrupt(String)
    case notFound(String)
    case badName(String)

    var errorDescription: String? {
        switch self {
        case .notFAT16(let why): return L.fatNotFAT16.format(why)
        case .corrupt(let why): return L.fatCorrupt.format(why)
        case .notFound(let path): return L.fatNotFound.format(path)
        case .badName(let name): return L.fatBadName.format(name)
        }
    }
}

/// A small FAT16 reader/editor, enough for the EFI partition of a Ventoy stick: find files, read them, delete them
/// and rename them within their folder. It never creates clusters, so it cannot run out of space or fragment anything.
///
/// All access to the store is in whole 512-byte sectors, as a raw device requires.
final class FAT16Volume {
    struct Entry: Equatable {
        var name: String  // the long name when there is one, else the short name
        var shortName: String
        var isDirectory: Bool
        var firstCluster: Int
        var size: Int
        /// Absolute byte offsets of the directory slots that describe it: long-name slots first, short slot last.
        var slots: [UInt64]
    }

    private let store: BlockStore
    private let bytesPerSector: Int
    private let sectorsPerCluster: Int
    private let fatCount: Int
    private let sectorsPerFAT: Int
    private let rootEntries: Int
    private let fatStart: Int  // in sectors
    private let rootStart: Int
    private let dataStart: Int
    private let clusterCount: Int
    private var fat: Data
    private var dirtyFAT: Range<Int>?

    init(store: BlockStore) throws {
        self.store = store
        let boot = try store.read(at: 0, length: 512)
        guard boot[510] == 0x55, boot[511] == 0xAA else { throw FATError.notFAT16("no 55 AA signature") }
        func u16(_ o: Int) -> Int { Int(boot[o]) | Int(boot[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        bytesPerSector = u16(0x0B)
        sectorsPerCluster = Int(boot[0x0D])
        let reserved = u16(0x0E)
        fatCount = Int(boot[0x10])
        rootEntries = u16(0x11)
        let total = u16(0x13) != 0 ? u16(0x13) : u32(0x20)
        sectorsPerFAT = u16(0x16)
        guard bytesPerSector == 512, sectorsPerCluster > 0, sectorsPerCluster & (sectorsPerCluster - 1) == 0,
            reserved > 0, (1...2).contains(fatCount), rootEntries > 0, sectorsPerFAT > 0, total > 0
        else { throw FATError.notFAT16("unexpected boot sector") }
        let rootSectors = (rootEntries * 32 + 511) / 512
        fatStart = reserved
        rootStart = reserved + fatCount * sectorsPerFAT
        dataStart = rootStart + rootSectors
        guard total > dataStart else { throw FATError.notFAT16("volume smaller than its tables") }
        clusterCount = (total - dataStart) / sectorsPerCluster
        guard (4085..<65525).contains(clusterCount) else { throw FATError.notFAT16("\(clusterCount) clusters") }
        fat = try store.read(at: UInt64(fatStart * 512), length: sectorsPerFAT * 512)
    }

    // MARK: - Reading

    func entry(at path: String) throws -> Entry? {
        var cluster: Int?  // nil = the root folder
        var found: Entry?
        let parts = path.split(separator: "/").map(String.init)
        guard !parts.isEmpty else { return nil }
        for (index, part) in parts.enumerated() {
            guard let match = try entries(in: cluster).first(where: { Self.matches($0, part) }) else { return nil }
            if index < parts.count - 1 {
                guard match.isDirectory else { return nil }
                cluster = match.firstCluster
            }
            found = match
        }
        return found
    }

    func exists(_ path: String) -> Bool { ((try? entry(at: path)) ?? nil) != nil }

    func readFile(_ path: String) throws -> Data {
        guard let e = try entry(at: path), !e.isDirectory else { throw FATError.notFound(path) }
        var out = Data()
        out.reserveCapacity(e.size)
        var cluster = e.firstCluster
        var seen = Set<Int>()
        while out.count < e.size, cluster >= 2, cluster < 0xFFF0 {
            guard seen.insert(cluster).inserted else { throw FATError.corrupt("loop in the cluster chain of \(path)") }
            out.append(try store.read(at: clusterOffset(cluster), length: sectorsPerCluster * 512))
            cluster = fatValue(cluster)
        }
        guard out.count >= e.size else { throw FATError.corrupt("\(path) is shorter than its size") }
        return out.prefix(e.size)
    }

    // MARK: - Editing

    /// Removes a file: marks its slots free and releases its clusters. Missing files are not an error.
    func delete(_ path: String) throws {
        guard let e = try entry(at: path) else { return }
        guard !e.isDirectory else { throw FATError.badName(path) }
        for slot in e.slots { try write(Data([0xE5]), atByteOffset: slot) }
        var cluster = e.firstCluster
        var seen = Set<Int>()
        while cluster >= 2, cluster < 0xFFF0 {
            guard seen.insert(cluster).inserted else { throw FATError.corrupt("loop in the cluster chain of \(path)") }
            let next = fatValue(cluster)
            setFATValue(cluster, 0)
            cluster = next
        }
        try flushFAT()
    }

    /// Gives a file a new 8.3 name in the same folder (the long name goes away). The destination must not exist.
    func rename(_ path: String, toShortName name: String) throws {
        guard let e = try entry(at: path) else { throw FATError.notFound(path) }
        let raw = try Self.shortNameBytes(name)
        let parent = path.split(separator: "/").dropLast().joined(separator: "/")
        let newPath = parent.isEmpty ? name : "\(parent)/\(name)"
        if let clash = try entry(at: newPath), clash.slots != e.slots { throw FATError.badName("\(name) exists") }
        for slot in e.slots.dropLast() { try write(Data([0xE5]), atByteOffset: slot) }
        guard let shortSlot = e.slots.last else { throw FATError.corrupt("entry without a slot") }
        try write(raw, atByteOffset: shortSlot)
        try write(Data([0]), atByteOffset: shortSlot + 0x0C)  // drop the lower-case flags
    }

    // MARK: - Internals

    private func clusterOffset(_ cluster: Int) -> UInt64 {
        UInt64(dataStart + (cluster - 2) * sectorsPerCluster) * 512
    }

    private func fatValue(_ cluster: Int) -> Int {
        let o = cluster * 2
        guard o + 1 < fat.count else { return 0xFFFF }
        return Int(fat[o]) | Int(fat[o + 1]) << 8
    }

    private func setFATValue(_ cluster: Int, _ value: Int) {
        let o = cluster * 2
        guard o + 1 < fat.count else { return }
        fat[o] = UInt8(value & 0xFF)
        fat[o + 1] = UInt8((value >> 8) & 0xFF)
        dirtyFAT = dirtyFAT.map { min($0.lowerBound, o)..<max($0.upperBound, o + 2) } ?? o..<(o + 2)
    }

    private func flushFAT() throws {
        guard let dirty = dirtyFAT else { return }
        let first = dirty.lowerBound / 512 * 512
        let last = (dirty.upperBound + 511) / 512 * 512
        let piece = fat.subdata(in: first..<min(last, fat.count))
        for copy in 0..<fatCount {
            try store.write(piece, at: UInt64((fatStart + copy * sectorsPerFAT) * 512 + first))
        }
        dirtyFAT = nil
    }

    /// Writes bytes at any offset, as whole sectors (read, patch, write back).
    private func write(_ data: Data, atByteOffset offset: UInt64) throws {
        let sector = offset / 512 * 512
        let within = Int(offset - sector)
        let span = (within + data.count + 511) / 512 * 512
        var block = try store.read(at: sector, length: span)
        block.replaceSubrange(within..<within + data.count, with: data)
        try store.write(block, at: sector)
    }

    /// The folder's slots as (absolute offset, 32 bytes). `cluster == nil` is the fixed-size root folder.
    private func slots(in cluster: Int?) throws -> [(UInt64, Data)] {
        var out: [(UInt64, Data)] = []
        if let start = cluster {
            var current = start
            var seen = Set<Int>()
            while current >= 2, current < 0xFFF0 {
                guard seen.insert(current).inserted else { throw FATError.corrupt("loop in a folder's cluster chain") }
                let base = clusterOffset(current)
                let block = try store.read(at: base, length: sectorsPerCluster * 512)
                for i in stride(from: 0, to: block.count, by: 32) {
                    out.append((base + UInt64(i), block.subdata(in: i..<i + 32)))
                }
                current = fatValue(current)
            }
        } else {
            let base = UInt64(rootStart * 512)
            let block = try store.read(at: base, length: ((rootEntries * 32 + 511) / 512) * 512)
            for i in 0..<rootEntries { out.append((base + UInt64(i * 32), block.subdata(in: i * 32..<i * 32 + 32))) }
        }
        return out
    }

    func entries(in cluster: Int?) throws -> [Entry] {
        var result: [Entry] = []
        var longParts: [(order: Int, chars: [UInt16], offset: UInt64)] = []
        for (offset, slot) in try slots(in: cluster) {
            let first = slot[0]
            if first == 0x00 { break }
            if first == 0xE5 {
                longParts = []
                continue
            }
            let attr = slot[0x0B]
            if attr == 0x0F {
                var chars: [UInt16] = []
                for range in [1..<11, 14..<26, 28..<32] {
                    for i in stride(from: range.lowerBound, to: range.upperBound, by: 2) {
                        chars.append(UInt16(slot[i]) | UInt16(slot[i + 1]) << 8)
                    }
                }
                longParts.append((Int(first & 0x1F), chars, offset))
                continue
            }
            defer { longParts = [] }
            if attr & 0x08 != 0 { continue }  // volume label
            let base = String(decoding: slot[0..<8], as: UTF8.self).trimmingCharacters(in: .whitespaces)
            let ext = String(decoding: slot[8..<11], as: UTF8.self).trimmingCharacters(in: .whitespaces)
            let short = ext.isEmpty ? base : "\(base).\(ext)"
            if short == "." || short == ".." { continue }
            var name = short
            if !longParts.isEmpty {
                let sorted = longParts.sorted { $0.order < $1.order }
                var units: [UInt16] = []
                for part in sorted {
                    for c in part.chars {
                        if c == 0 || c == 0xFFFF { break }
                        units.append(c)
                    }
                }
                if !units.isEmpty { name = String(decoding: units, as: UTF16.self) }
            }
            let high = Int(slot[0x14]) | Int(slot[0x15]) << 8
            let low = Int(slot[0x1A]) | Int(slot[0x1B]) << 8
            result.append(
                Entry(
                    name: name, shortName: short, isDirectory: attr & 0x10 != 0, firstCluster: low | high << 16,
                    size: Int(slot[0x1C]) | Int(slot[0x1D]) << 8 | Int(slot[0x1E]) << 16 | Int(slot[0x1F]) << 24,
                    slots: longParts.sorted { $0.offset < $1.offset }.map(\.offset) + [offset]))
        }
        return result
    }

    private static func matches(_ entry: Entry, _ part: String) -> Bool {
        entry.name.caseInsensitiveCompare(part) == .orderedSame
            || entry.shortName.caseInsensitiveCompare(part) == .orderedSame
    }

    /// "BOOTX64.EFI" → the 11 raw bytes of a short name. Only plain upper-case 8.3 names are accepted.
    static func shortNameBytes(_ name: String) throws -> Data {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard (1...2).contains(parts.count), (1...8).contains(parts[0].count), parts.last!.count <= 3 else {
            throw FATError.badName(name)
        }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-~")
        let base = parts[0].uppercased()
        let ext = parts.count == 2 ? parts[1].uppercased() : ""
        guard base.allSatisfy(allowed.contains), ext.allSatisfy(allowed.contains) else { throw FATError.badName(name) }
        return Data(
            (base.padding(toLength: 8, withPad: " ", startingAt: 0)
                + ext.padding(toLength: 3, withPad: " ", startingAt: 0)).utf8)
    }
}
