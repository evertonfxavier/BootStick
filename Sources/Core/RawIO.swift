import Foundation

enum RawIOError: LocalizedError {
    case open(String, Int32)
    case shortRead(offset: UInt64)

    var errorDescription: String? {
        switch self {
        case .open(let path, let code):
            return Self.openMessage(path: path, code: code, isRoot: geteuid() == 0)
        case .shortRead(let o): return L.rawShortRead.format(String(o))
        }
    }
}

extension RawIOError {
    /// The text for a failed open. As root, "Operation not permitted" is not about the administrator password: macOS
    /// itself blocks raw access to a disk (its privacy protection) until the app that runs this is given Full Disk Access.
    static func openMessage(path: String, code: Int32, isRoot: Bool) -> String {
        let why = String(cString: strerror(code))
        if code == EPERM && isRoot { return L.rawBlockedByPrivacy.format(path, why, L.privacyPaneName.string) }
        let hint = (code == EACCES || code == EPERM) ? L.rawNeedsAdmin.string : ""
        return L.rawOpenFailed.format(path, why, hint)
    }
}

/// Offset-based access to a raw device (/dev/rdiskN) or an image file.
/// Every operation uses multiples of 512 bytes, as the raw device requires.
final class RawIO {
    private let handle: FileHandle
    let path: String
    static let chunk = 1 << 20

    init(path: String, writable: Bool) throws {
        self.path = path
        let fd = open(path, writable ? O_RDWR : O_RDONLY)
        guard fd >= 0 else { throw RawIOError.open(path, errno) }
        handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    func write(_ data: Data, at offset: UInt64) throws {
        try handle.seek(toOffset: offset)
        try handle.write(contentsOf: data)
    }

    func read(at offset: UInt64, length: Int) throws -> Data {
        try handle.seek(toOffset: offset)
        var out = Data()
        while out.count < length {
            let part = try handle.read(upToCount: length - out.count) ?? Data()
            if part.isEmpty { throw RawIOError.shortRead(offset: offset + UInt64(out.count)) }
            out.append(part)
        }
        return out
    }

    /// Copies a file to `offset`, in 1 MiB blocks.
    func copy(from url: URL, to offset: UInt64, progress: (Double) -> Void = { _ in }) throws {
        let size = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? UInt64) ?? 0
        let src = try FileHandle(forReadingFrom: url)
        defer { try? src.close() }
        var done: UInt64 = 0
        while let part = try src.read(upToCount: Self.chunk), !part.isEmpty {
            try write(part, at: offset + done)
            done += UInt64(part.count)
            progress(size == 0 ? 1 : Double(done) / Double(size))
        }
    }

    /// Compares `url` with the content at `offset`. Returns the first differing offset, or nil.
    func firstMismatch(against url: URL, at offset: UInt64) throws -> UInt64? {
        let src = try FileHandle(forReadingFrom: url)
        defer { try? src.close() }
        var done: UInt64 = 0
        while let part = try src.read(upToCount: Self.chunk), !part.isEmpty {
            let mine = try read(at: offset + done, length: part.count)
            if mine != part {
                let i = zip(mine, part).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? 0
                return done + UInt64(i)
            }
            done += UInt64(part.count)
        }
        return nil
    }

    func sync() {
        _ = fcntl(handle.fileDescriptor, F_FULLFSYNC)  // best effort: character devices may refuse
        fsync(handle.fileDescriptor)
    }

    func close() { try? handle.close() }
}
