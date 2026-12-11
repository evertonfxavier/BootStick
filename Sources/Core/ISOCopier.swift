import CryptoKit
import Foundation

enum CopyError: LocalizedError, Equatable {
    case notADirectory(String)
    case notAFile(String)
    case notEnoughSpace(needed: UInt64, free: UInt64)
    case verifyFailed(String)
    case cancelled
    case io(String)

    var errorDescription: String? {
        switch self {
        case .notADirectory(let p): return L.copyNotADirectory.format(p)
        case .notAFile(let p): return L.copyNotAFile.format(p)
        case .notEnoughSpace(let n, let f):
            return L.copyNotEnoughSpace.format(ByteFormat.string(n), ByteFormat.string(f))
        case .verifyFailed(let name): return L.copyVerifyFailed.format(name)
        case .cancelled: return L.copyCancelled.string
        case .io(let why): return L.copyIO.format(why)
        }
    }
}

struct CopyOptions {
    /// Replace a file with the same name (otherwise it is skipped).
    var overwrite = false
    /// Read the copy back and compare its SHA-256 with the original's.
    var verify = true
}

struct CopyItemResult: Equatable {
    enum Outcome: Equatable {
        case copied(sha256: String)
        case skippedExists
    }
    var name: String
    var bytes: UInt64
    var outcome: Outcome
}

/// Copies ISOs (and other images Ventoy boots) onto the stick's data volume, carefully:
/// the copy goes to a hidden temporary file, is flushed to the device, read back without the cache and compared with
/// the original's SHA-256, and only then takes its final name. A copy that fails or is cancelled leaves nothing behind,
/// so Ventoy never lists a half-written ISO.
final class ISOCopier {
    /// What Ventoy lists as bootable (lower case).
    static let imageExtensions: Set<String> = ["iso", "wim", "img", "vhd", "vhdx", "efi", "vtoy"]
    static let chunk = 4 << 20

    /// (file name, 1-based index, count, phase, fraction of this file 0…1, fraction of everything 0…1)
    typealias Progress = (String, Int, Int, Phase, Double, Double) -> Void
    enum Phase { case copying, verifying }

    private let options: CopyOptions
    private let progress: Progress
    private let isCancelled: () -> Bool
    /// Tests only: runs on the temporary copy after it is written and before it is read back, to damage it.
    var afterWriteForTesting: ((URL) -> Void)?

    init(
        options: CopyOptions = CopyOptions(), isCancelled: @escaping () -> Bool = { false },
        progress: @escaping Progress = { _, _, _, _, _, _ in }
    ) {
        self.options = options
        self.progress = progress
        self.isCancelled = isCancelled
    }

    /// A folder name inside the stick: relative, with no "." or ".." component, so a copy can never leave the volume.
    static func isSafeSubfolder(_ name: String) -> Bool {
        let t = name.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !t.hasPrefix("/"), !t.contains("\0") else { return false }
        return !t.split(separator: "/").contains { $0 == "." || $0 == ".." }
    }

    static func isImage(_ url: URL) -> Bool { imageExtensions.contains(url.pathExtension.lowercased()) }

    /// Free space on the volume right now. statfs, not the volume capacity resource value: the system caches that one
    /// and it can be stale right after a copy.
    static func freeSpace(at directory: URL) -> UInt64 {
        var info = statfs()
        guard statfs(directory.path, &info) == 0 else { return 0 }
        return UInt64(info.f_bavail) * UInt64(info.f_bsize)
    }

    @discardableResult
    func copy(_ sources: [URL], toDirectory directory: URL) throws -> [CopyItemResult] {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else {
            throw CopyError.notADirectory(directory.path)
        }
        // What will really be written: skipped files do not count. A replacement is written next to the old file and
        // swapped in at the end, so it needs its full size free even though the old copy is about to go.
        var plan: [(url: URL, size: UInt64)] = []
        var skipped: [CopyItemResult] = []
        for url in sources {
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            guard let type = attrs?[.type] as? FileAttributeType, type == .typeRegular,
                let size = (attrs?[.size] as? NSNumber)?.uint64Value
            else { throw CopyError.notAFile(url.path) }
            let dest = directory.appendingPathComponent(url.lastPathComponent)
            if FileManager.default.fileExists(atPath: dest.path), !options.overwrite {
                skipped.append(CopyItemResult(name: url.lastPathComponent, bytes: size, outcome: .skippedExists))
            } else {
                plan.append((url, size))
            }
        }
        let needed = plan.reduce(0) { $0 + $1.size }
        let free = Self.freeSpace(at: directory)
        guard needed + 1_048_576 <= free else { throw CopyError.notEnoughSpace(needed: needed, free: free) }

        var results = skipped
        var doneBytes: UInt64 = 0
        for (index, item) in plan.enumerated() {
            let overall: (Double) -> Double = { f in
                needed == 0 ? 1 : (Double(doneBytes) + f * Double(item.size)) / Double(needed)
            }
            let name = item.url.lastPathComponent
            let hash = try copyOne(item.url, size: item.size, to: directory.appendingPathComponent(name)) { phase, f in
                self.progress(
                    name, index + 1, plan.count, phase, f, overall(phase == .copying ? f * 0.5 : 0.5 + f * 0.5))
            }
            doneBytes += item.size
            results.append(CopyItemResult(name: name, bytes: item.size, outcome: .copied(sha256: hash)))
        }
        return results
    }

    // MARK: - One file

    private func copyOne(
        _ source: URL, size: UInt64, to destination: URL, report: (Phase, Double) -> Void
    ) throws -> String {
        let temp = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).bootstick-part")
        try? FileManager.default.removeItem(at: temp)
        do {
            let hash = try write(source, size: size, to: temp, report: report)
            afterWriteForTesting?(temp)
            if options.verify {
                let readBack = try hashFile(temp, size: size) { report(.verifying, $0) }
                guard readBack == hash else { throw CopyError.verifyFailed(destination.lastPathComponent) }
            }
            guard rename(temp.path, destination.path) == 0 else { throw CopyError.io(String(cString: strerror(errno))) }
            return hash
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
    }

    private func write(_ source: URL, size: UInt64, to temp: URL, report: (Phase, Double) -> Void) throws -> String {
        let inFD = open(source.path, O_RDONLY)
        guard inFD >= 0 else { throw CopyError.io("\(source.lastPathComponent): \(String(cString: strerror(errno)))") }
        defer { close(inFD) }
        let outFD = open(temp.path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
        guard outFD >= 0 else { throw CopyError.io("\(temp.lastPathComponent): \(String(cString: strerror(errno)))") }
        defer { close(outFD) }
        _ = fcntl(inFD, F_NOCACHE, 1)  // big files: do not push everything else out of the cache
        _ = fcntl(outFD, F_NOCACHE, 1)

        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: Self.chunk)
        var done: UInt64 = 0
        while true {
            if isCancelled() { throw CopyError.cancelled }
            let n = read(inFD, &buffer, buffer.count)
            if n < 0 { throw CopyError.io(String(cString: strerror(errno))) }
            if n == 0 { break }
            buffer.withUnsafeBytes { hasher.update(bufferPointer: UnsafeRawBufferPointer(rebasing: $0.prefix(n))) }
            var written = 0
            while written < n {
                let w = buffer.withUnsafeBytes { Darwin.write(outFD, $0.baseAddress! + written, n - written) }
                if w < 0 { throw CopyError.io(String(cString: strerror(errno))) }
                written += w
            }
            done += UInt64(n)
            report(.copying, size == 0 ? 1 : Double(done) / Double(size))
        }
        guard done == size else { throw CopyError.io(L.copyChanged.format(source.lastPathComponent)) }
        _ = fcntl(outFD, F_FULLFSYNC)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func hashFile(_ url: URL, size: UInt64, report: (Double) -> Void) throws -> String {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { throw CopyError.io(String(cString: strerror(errno))) }
        defer { close(fd) }
        _ = fcntl(fd, F_NOCACHE, 1)  // really read the device, not what we just wrote
        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: Self.chunk)
        var done: UInt64 = 0
        while true {
            if isCancelled() { throw CopyError.cancelled }
            let n = read(fd, &buffer, buffer.count)
            if n < 0 { throw CopyError.io(String(cString: strerror(errno))) }
            if n == 0 { break }
            buffer.withUnsafeBytes { hasher.update(bufferPointer: UnsafeRawBufferPointer(rebasing: $0.prefix(n))) }
            done += UInt64(n)
            report(size == 0 ? 1 : Double(done) / Double(size))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
