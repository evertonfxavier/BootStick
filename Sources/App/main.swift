import Foundation

// One binary, two faces: with a verb (install, list…) it is the CLI, which is how the app runs as
// administrator; with no arguments it opens the window.
let cliVerbs: Set<String> = [
    "list", "fetch", "install", "update", "verify", "help", "version", "--help", "-h", "--version",
]

if CommandLine.arguments.count > 1, cliVerbs.contains(CommandLine.arguments[1]) {
    exit(CLI.run(CommandLine.arguments))
}
BootStickApp.main()
