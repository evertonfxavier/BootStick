import Foundation

/// Runs a command as administrator through macOS's standard dialog (password or Touch ID),
/// with no privileged helper installed: the app runs its own binary in CLI mode.
enum Elevation {
    struct Outcome {
        var status: Int32
        var output: String
        var cancelled: Bool
    }

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// argv → a shell line with every argument quoted; stderr goes along into the output.
    static func shellCommand(_ argv: [String]) -> String {
        argv.map(shellQuote).joined(separator: " ") + " 2>&1"
    }

    static func appleScriptLiteral(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    static func appleScript(for argv: [String]) -> String {
        "do shell script \(appleScriptLiteral(shellCommand(argv))) with administrator privileges"
    }

    /// Blocks until the command finishes. Call it off the main thread.
    static func runAsAdmin(_ argv: [String]) throws -> Outcome {
        let r = try Shell.run("/usr/bin/osascript", ["-e", appleScript(for: argv)])
        if r.status == 0 {
            return Outcome(status: 0, output: r.text, cancelled: false)
        }
        return interpretFailure(status: r.status, stderr: r.err)
    }

    /// osascript fails with "execution error: <command output> (<code>)"; -128 means the person cancelled the dialog.
    static func interpretFailure(status: Int32, stderr: String) -> Outcome {
        let message = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let cancelled = message.hasSuffix("(-128)")
        var code = status
        if let open = message.lastIndex(of: "("), let close = message.lastIndex(of: ")"), open < close,
            let parsed = Int32(message[message.index(after: open)..<close]), parsed != 0
        {
            code = parsed
        }
        return Outcome(status: code, output: message, cancelled: cancelled)
    }
}
