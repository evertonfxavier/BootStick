import Compression
import Foundation

enum XZError: LocalizedError {
    case initFailed
    case corrupt
    case empty

    var errorDescription: String? {
        switch self {
        case .initFailed: return L.xzInitFailed.string
        case .corrupt: return L.xzCorrupt.string
        case .empty: return L.xzEmpty.string
        }
    }
}

/// macOS ships no `xz` binary, but the Compression framework reads the .xz container (COMPRESSION_LZMA).
enum XZ {
    static func decode(_ input: URL, to output: URL) throws {
        let data = try Data(contentsOf: input, options: .alwaysMapped)
        FileManager.default.createFile(atPath: output.path, contents: nil)
        let out = try FileHandle(forWritingTo: output)
        defer { try? out.close() }

        let chunk = 1 << 20
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
        defer { dst.deallocate() }

        var stream = compression_stream(dst_ptr: dst, dst_size: 0, src_ptr: UnsafePointer(dst), src_size: 0, state: nil)
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_LZMA) == COMPRESSION_STATUS_OK
        else {
            throw XZError.initFailed
        }
        defer { compression_stream_destroy(&stream) }

        var total = 0
        var status = COMPRESSION_STATUS_OK
        var failure: Error?
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            stream.src_ptr = base
            stream.src_size = data.count
            repeat {
                stream.dst_ptr = dst
                stream.dst_size = chunk
                status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunk - stream.dst_size
                if produced > 0 {
                    do { try out.write(contentsOf: Data(bytes: dst, count: produced)) } catch {
                        failure = error; return
                    }
                    total += produced
                }
                // Truncated input: the decoder may return OK without consuming or producing anything. Do not spin forever.
                if status == COMPRESSION_STATUS_OK, produced == 0, stream.src_size == 0 { break }
            } while status == COMPRESSION_STATUS_OK
        }
        if let failure { throw failure }
        guard status == COMPRESSION_STATUS_END else { throw XZError.corrupt }
        guard total > 0 else { throw XZError.empty }
    }
}
