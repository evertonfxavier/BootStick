import Foundation

/// The result of an external process.
struct ShellResult {
    var status: Int32
    var out: Data
    var err: String

    var text: String { String(decoding: out, as: UTF8.self) }
}

enum Shell {
    /// Runs a binary and waits for it. Reads stdout and stderr in parallel so large outputs cannot block it.
    @discardableResult
    static func run(_ executable: String, _ args: [String] = []) throws -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        var outData = Data()
        var errData = Data()
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "bootstick.shell", attributes: .concurrent)

        try process.run()
        group.enter()
        queue.async {
            outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        queue.async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        process.waitUntilExit()
        group.wait()
        return ShellResult(
            status: process.terminationStatus, out: outData, err: String(decoding: errData, as: UTF8.self))
    }

    static let diskutil = "/usr/sbin/diskutil"
    static let hdiutil = "/usr/bin/hdiutil"
    static let tar = "/usr/bin/tar"
}
