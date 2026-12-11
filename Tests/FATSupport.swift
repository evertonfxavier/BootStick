import Foundation

/// Builds small, valid FAT16 images for the tests: 512-byte sectors, one sector per cluster, two FATs and 512 root
/// entries, which is how Ventoy's EFI partition is laid out. Files are written one after another, so nothing is
/// fragmented. Long names (anything that is not an upper-case 8.3 name) get real long-name entries.
enum FATImage {
    struct File {
        var path: String
        var data: Data
    }

    static func make(sectors: Int = 65_536, label: String = "VTOYEFI", files: [File]) -> Data {
        // fix the size of the FAT: it must hold one entry per cluster
        var sectorsPerFAT = 1
        while true {
            let clusters = sectors - 1 - 2 * sectorsPerFAT - 32
            let needed = ((clusters + 2) * 2 + 511) / 512
            if needed <= sectorsPerFAT { break }
            sectorsPerFAT = needed
        }
        let rootSectors = 32
        let dataStart = 1 + 2 * sectorsPerFAT + rootSectors
        var image = Data(count: sectors * 512)
        var fat = [UInt16](repeating: 0, count: sectorsPerFAT * 256)
        fat[0] = 0xFFF8
        fat[1] = 0xFFFF
        var nextCluster = 2

        func clusterOffset(_ c: Int) -> Int { (dataStart + c - 2) * 512 }

        func allocate(_ bytes: Data) -> Int {
            let count = max(1, (bytes.count + 511) / 512)
            let first = nextCluster
            for i in 0..<count {
                let c = first + i
                fat[c] = i == count - 1 ? 0xFFFF : UInt16(c + 1)
                let chunk = bytes.subdata(in: min(i * 512, bytes.count)..<min((i + 1) * 512, bytes.count))
                image.replaceSubrange(clusterOffset(c)..<clusterOffset(c) + chunk.count, with: chunk)
            }
            nextCluster += count
            return first
        }

        // a tree of folders: name → (children folders, files)
        final class Node {
            var folders: [String: Node] = [:]
            var order: [String] = []
            var files: [(String, Data)] = []
        }
        let root = Node()
        for f in files {
            let parts = f.path.split(separator: "/").map(String.init)
            var node = root
            for dir in parts.dropLast() {
                if let next = node.folders[dir] {
                    node = next
                } else {
                    let n = Node()
                    node.folders[dir] = n
                    node.order.append(dir)
                    node = n
                }
            }
            node.files.append((parts.last!, f.data))
        }

        func isShort(_ name: String) -> Bool {
            let parts = name.split(separator: ".", omittingEmptySubsequences: false)
            guard (1...2).contains(parts.count), parts[0].count <= 8, parts.last!.count <= 3 || parts.count == 1 else {
                return false
            }
            let ok = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
            return name == name.uppercased() && name.allSatisfy { $0 == "." || ok.contains($0) } && !parts[0].isEmpty
        }

        func shortBytes(_ name: String, used: inout Set<String>) -> Data {
            var base: String, ext: String
            if isShort(name) {
                let parts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
                base = parts[0]
                ext = parts.count > 1 ? parts[1] : ""
            } else {
                let parts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
                let stem = parts.count > 1 ? parts.dropLast().joined() : parts[0]
                let cleaned = stem.uppercased().filter { $0.isLetter || $0.isNumber || $0 == "_" }
                ext =
                    parts.count > 1
                    ? String(parts.last!.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(3)) : ""
                var n = 1
                repeat {
                    base = String(cleaned.prefix(6)) + "~\(n)"
                    n += 1
                } while used.contains(base + "." + ext)
            }
            used.insert(base + "." + ext)
            return Data(
                (base.padding(toLength: 8, withPad: " ", startingAt: 0)
                    + ext.padding(toLength: 3, withPad: " ", startingAt: 0)).utf8)
        }

        func checksum(_ short: Data) -> UInt8 {
            var sum: UInt8 = 0
            for b in short { sum = ((sum & 1) << 7) &+ (sum >> 1) &+ b }
            return sum
        }

        func slots(name: String, attr: UInt8, cluster: Int, size: Int, used: inout Set<String>) -> [Data] {
            let short = shortBytes(name, used: &used)
            var out: [Data] = []
            if !isShort(name) {
                let units = Array(name.utf16) + [0]
                let pieces = stride(from: 0, to: units.count, by: 13).map {
                    Array(units[$0..<min($0 + 13, units.count)])
                }
                for (i, piece) in pieces.enumerated().reversed() {
                    var d = Data(count: 32)
                    d[0] = UInt8(i + 1) | (i == pieces.count - 1 ? 0x40 : 0)
                    d[0x0B] = 0x0F
                    d[0x0D] = checksum(short)
                    var padded = piece
                    while padded.count < 13 { padded.append(0xFFFF) }
                    let offsets = [1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30]
                    for (k, o) in offsets.enumerated() {
                        d[o] = UInt8(padded[k] & 0xFF)
                        d[o + 1] = UInt8(padded[k] >> 8)
                    }
                    out.append(d)
                }
            }
            var d = Data(count: 32)
            d.replaceSubrange(0..<11, with: short)
            d[0x0B] = attr
            d[0x10] = 0x21  // date: 1980-01-01
            d[0x1A] = UInt8(cluster & 0xFF)
            d[0x1B] = UInt8(cluster >> 8)
            for i in 0..<4 { d[0x1C + i] = UInt8((size >> (8 * i)) & 0xFF) }
            out.append(d)
            return out
        }

        func dotEntries(selfCluster: Int, parentCluster: Int) -> [Data] {
            [(".", selfCluster), ("..", parentCluster)].map { name, cluster in
                var d = Data(count: 32)
                d.replaceSubrange(0..<11, with: Data(name.padding(toLength: 11, withPad: " ", startingAt: 0).utf8))
                d[0x0B] = 0x10
                d[0x1A] = UInt8(cluster & 0xFF)
                d[0x1B] = UInt8(cluster >> 8)
                return d
            }
        }

        // write a folder (its files and sub-folders first, so their clusters are known) and return its first cluster
        func writeFolder(_ node: Node, parent: Int) -> Int {
            var entries: [Data] = []
            var used = Set<String>()
            // reserve the folder's own clusters first, so "." can point to them
            let slotCount = 2 + node.order.count * 4 + node.files.count * 4 + 2
            let clusters = max(1, (slotCount * 32 + 511) / 512)
            let selfCluster = nextCluster
            nextCluster += clusters
            for i in 0..<clusters { fat[selfCluster + i] = i == clusters - 1 ? 0xFFFF : UInt16(selfCluster + i + 1) }
            entries += dotEntries(selfCluster: selfCluster, parentCluster: parent)
            for dir in node.order {
                let child = writeFolder(node.folders[dir]!, parent: selfCluster)
                entries += slots(name: dir, attr: 0x10, cluster: child, size: 0, used: &used)
            }
            for (name, data) in node.files {
                let c = data.isEmpty ? 0 : allocate(data)
                entries += slots(name: name, attr: 0x20, cluster: c, size: data.count, used: &used)
            }
            precondition(entries.count * 32 <= clusters * 512, "folder grew past its reserved clusters")
            let blob = entries.reduce(into: Data()) { $0.append($1) }
            image.replaceSubrange(clusterOffset(selfCluster)..<clusterOffset(selfCluster) + blob.count, with: blob)
            return selfCluster
        }

        // root: the volume label, then folders and files
        var rootEntries: [Data] = []
        var label11 = Data(label.padding(toLength: 11, withPad: " ", startingAt: 0).utf8)
        label11 = label11.prefix(11)
        var labelEntry = Data(count: 32)
        labelEntry.replaceSubrange(0..<11, with: label11)
        labelEntry[0x0B] = 0x08
        rootEntries.append(labelEntry)
        var used = Set<String>()
        for dir in root.order {
            let c = writeFolder(root.folders[dir]!, parent: 0)
            rootEntries += slots(name: dir, attr: 0x10, cluster: c, size: 0, used: &used)
        }
        for (name, data) in root.files {
            let c = data.isEmpty ? 0 : allocate(data)
            rootEntries += slots(name: name, attr: 0x20, cluster: c, size: data.count, used: &used)
        }
        precondition(rootEntries.count <= 512, "too many root entries")
        let rootStart = (1 + 2 * sectorsPerFAT) * 512
        for (i, e) in rootEntries.enumerated() {
            image.replaceSubrange(rootStart + i * 32..<rootStart + i * 32 + 32, with: e)
        }
        precondition(nextCluster - 2 < sectors - dataStart, "image too small for its files")

        // boot sector
        var boot = Data(count: 512)
        boot.replaceSubrange(0..<3, with: Data([0xEB, 0x3C, 0x90]))
        boot.replaceSubrange(3..<11, with: Data("MSDOS5.0".utf8))
        func put16(_ o: Int, _ v: Int) { boot[o] = UInt8(v & 0xFF); boot[o + 1] = UInt8((v >> 8) & 0xFF) }
        put16(0x0B, 512)
        boot[0x0D] = 1
        put16(0x0E, 1)
        boot[0x10] = 2
        put16(0x11, 512)
        if sectors < 65_536 {
            put16(0x13, sectors)
        } else {
            for i in 0..<4 { boot[0x20 + i] = UInt8((sectors >> (8 * i)) & 0xFF) }
        }
        boot[0x15] = 0xF8
        put16(0x16, sectorsPerFAT)
        put16(0x18, 63)
        put16(0x1A, 255)
        boot[0x24] = 0x80
        boot[0x26] = 0x29
        boot.replaceSubrange(0x27..<0x2B, with: Data([0x12, 0x34, 0x56, 0x78]))
        boot.replaceSubrange(0x2B..<0x36, with: label11)
        boot.replaceSubrange(0x36..<0x3E, with: Data("FAT16   ".utf8))
        boot[510] = 0x55
        boot[511] = 0xAA
        image.replaceSubrange(0..<512, with: boot)

        // the two FATs
        var fatBytes = Data()
        for v in fat { fatBytes.append(UInt8(v & 0xFF)); fatBytes.append(UInt8(v >> 8)) }
        image.replaceSubrange(512..<512 + fatBytes.count, with: fatBytes)
        image.replaceSubrange(512 + fatBytes.count..<512 + 2 * fatBytes.count, with: fatBytes)
        return image
    }

    /// Distinct, recognisable bytes for a file of a given size (so a wrong copy cannot pass for the right one).
    static func blob(_ tag: String, _ size: Int) -> Data {
        var d = Data()
        var i = 0
        while d.count < size {
            d.append(contentsOf: "\(tag)#\(i);".utf8)
            i += 1
        }
        return d.prefix(size)
    }
}

/// A Ventoy-like EFI partition: a version in grub.cfg and the Secure Boot files for 64- and 32-bit firmware.
enum VentoyEFIFixture {
    static func files(version: String, secureBoot: Bool = true, ia32: Bool = true) -> [FATImage.File] {
        var f: [FATImage.File] = [
            .init(
                path: "grub/grub.cfg", data: Data("set timeout=0\nset VENTOY_VERSION=\"\(version)\"\nset foo=1\n".utf8)),
            .init(path: "ventoy/ventoy.cpio", data: FATImage.blob("cpio", 1500)),
            .init(path: "EFI/BOOT/BOOTAA64.EFI", data: FATImage.blob("aa64", 1200)),
        ]
        if secureBoot {
            f += [
                .init(path: "EFI/BOOT/BOOTX64.EFI", data: FATImage.blob("shim64", 1800)),
                .init(path: "EFI/BOOT/grubx64_real.efi", data: FATImage.blob("grub64", 4000)),
                .init(path: "EFI/BOOT/mmx64.efi", data: FATImage.blob("mm64", 1300)),
                .init(path: "ENROLL_THIS_KEY_IN_MOKMANAGER.cer", data: FATImage.blob("cer", 700)),
            ]
        } else {
            f.append(.init(path: "EFI/BOOT/BOOTX64.EFI", data: FATImage.blob("grub64", 4000)))
        }
        if ia32 {
            if secureBoot {
                f += [
                    .init(path: "EFI/BOOT/BOOTIA32.EFI", data: FATImage.blob("shim32", 1100)),
                    .init(path: "EFI/BOOT/grubia32_real.efi", data: FATImage.blob("grub32", 3000)),
                    .init(path: "EFI/BOOT/grubia32.efi", data: FATImage.blob("g32", 600)),
                    .init(path: "EFI/BOOT/mmia32.efi", data: FATImage.blob("mm32", 900)),
                ]
            } else {
                f.append(.init(path: "EFI/BOOT/BOOTIA32.EFI", data: FATImage.blob("grub32", 3000)))
            }
        }
        return f
    }

    static func image(version: String, secureBoot: Bool = true, ia32: Bool = true) -> Data {
        FATImage.make(files: files(version: version, secureBoot: secureBoot, ia32: ia32))
    }
}
