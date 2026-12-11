import Foundation

/// Exit codes: 0 ok · 1 error · 64 incorrect usage · 77 administrator rights missing.
enum CLI {
    static let version = "0.3.0"

    static var usage: String { L.cliUsage.format(version) }

    static func run(_ argv: [String]) -> Int32 {
        var args = Array(argv.dropFirst())
        guard let command = args.first else { print(usage); return 64 }
        args.removeFirst()
        do {
            switch command {
            case "help", "-h", "--help": print(usage); return 0
            case "version", "--version": print("bootstick \(version)\n\(L.cliBasedOn.string)"); return 0
            case "list": return try list()
            case "fetch": return try fetch()
            case "install", "update", "verify", "info": return try runDisk(command, args)
            case "copy": return try copyFiles(args)
            case "theme": return try theme(args)
            default:
                FileHandle.standardError.write(Data("\(L.cliUnknownCommand.format(command))\n\n\(usage)\n".utf8))
                return 64
            }
        } catch let e as UsageError {
            FileHandle.standardError.write(Data("\(e.message)\n".utf8))
            return 64
        } catch {
            FileHandle.standardError.write(Data("\(L.cliErrorPrefix.format(error.localizedDescription))\n".utf8))
            return 1
        }
    }

    struct UsageError: Error { var message: String }

    // MARK: - list / fetch

    static func list() throws -> Int32 {
        let disks = try DiskUtil.listExternal()
        if disks.isEmpty { print(L.cliNoExternalDisks.string); return 0 }
        for d in disks {
            let state = d.hasData ? L.cliHasData.string : L.cliEmpty.string
            print("\(d.id)\t\(d.sizeText)\t\(d.bus)\t\(d.title)\t\(state)")
            for v in d.volumes { print("  \(v.id)\t\(ByteFormat.string(v.sizeBytes))\t\(v.content)\t\(v.name)") }
        }
        return 0
    }

    static func fetch() throws -> Int32 {
        let assets = try blocking { () -> VentoyAssets in
            let release = try await PackageStore.latestRelease()
            print(L.cliFetching.format(release.version))
            return try await PackageStore.prepare(release: release)
        }
        print(L.cliFetched.format(assets.version, assets.efiImage.deletingLastPathComponent().path))
        return 0
    }

    // MARK: - install / update / verify

    static func runDisk(_ command: String, _ rest: [String]) throws -> Int32 {
        let opts = try Options.parse(rest)
        guard let targetArg = opts.positional.first else { throw UsageError(message: L.cliMissingTarget.format(usage)) }
        let target = try parseTarget(targetArg)
        let sink = ProgressSink(file: opts.value("progress-file"))

        do {
            if case .disk(let id) = target {
                // Refuse dangerous disks before asking for a password: info/safety work without root.
                try DiskSafety.check(try DiskUtil.info(id: id))
                if geteuid() != 0 { throw RootRequired(hint: "sudo bootstick \(command) \(targetArg)") }
            }
            if case .image(let url) = target, let mib = opts.value("create-size"), command == "install" {
                guard let size = UInt64(mib), size >= 200 else {
                    throw UsageError(message: L.cliCreateSizeInvalid.string)
                }
                guard !FileManager.default.fileExists(atPath: url.path) else {
                    throw UsageError(message: L.cliFileExists.format(url.path))
                }
                try DiskImage.createBlank(at: url, mebibytes: size)
            }
            if command == "info" {
                let info = try Installer.info(target)
                let sink = sink
                sink.finish(extra: [:])
                printInfo(info, json: opts.has("json"))
                return 0
            }
            let assets = try loadAssets(opts)
            let installer = Installer(assets: assets) { phase, fraction, message in
                sink.emit(phase: phase, fraction: fraction, message: message)
            }

            switch command {
            case "install":
                if opts.has("secure-boot") && opts.has("no-secure-boot") {
                    throw UsageError(message: L.cliBothSecureFlags.string)
                }
                let confirm = try confirmation(for: target, opts: opts, verb: L.cliVerbErase.string)
                var o = InstallOptions()
                if let l = opts.value("label") { o.label = l }
                if let r = opts.value("reserve") {
                    guard let n = UInt64(r) else { throw UsageError(message: L.cliReserveInvalid.string) }
                    o.reserveMiB = n
                }
                if opts.has("gpt") { o.style = .gpt }
                o.secureBoot = !opts.has("no-secure-boot")
                o.theme = !opts.has("no-theme")
                if let name = opts.value("language") {
                    guard let lang = Lang(rawValue: name.lowercased()) else {
                        throw UsageError(message: L.cliUnknownOption.format("--language \(name)"))
                    }
                    o.language = lang
                }
                let result = try installer.install(target, options: o, confirmSizeBytes: confirm)
                sink.finish(extra: [
                    "mountPoint": result.mountPoint ?? "", "version": result.ventoyVersion,
                    "volume": result.dataVolumeID, "secureBoot": result.secureBoot,
                    "themeNote": result.themeNote ?? "",
                ])
                print(
                    L.cliInstalled.format(
                        result.ventoyVersion, result.diskID, result.mountPoint ?? result.dataVolumeID,
                        ByteFormat.string(result.layout.dataBytes)))
                if let note = result.themeNote { print(L.cliThemeNote.format(note)) }
            case "update":
                if opts.has("gpt") { throw UsageError(message: L.cliGPTOnlyInstall.string) }
                if opts.has("secure-boot") && opts.has("no-secure-boot") {
                    throw UsageError(message: L.cliBothSecureFlags.string)
                }
                let confirm = try confirmation(for: target, opts: opts, verb: L.cliVerbUpdate.string)
                var u = UpdateOptions()
                u.force = opts.has("force")
                if opts.has("no-secure-boot") { u.secureBoot = false }
                if opts.has("secure-boot") { u.secureBoot = true }
                let done = try installer.update(target, options: u, confirmSizeBytes: confirm)
                sink.finish(extra: [
                    "version": done.to, "from": done.from ?? "", "wrote": done.wrote, "secureBoot": done.secureBoot,
                ])
                if done.wrote {
                    print(L.cliUpdatedFrom.format(done.from ?? L.cliUnknownVersion.string, done.to))
                } else {
                    print(L.progressUpToDate.format(done.from ?? done.to))
                }
            default:
                let checks = try installer.verify(target)
                for c in checks { print("\(c.ok ? "✓" : "✗") \(c.name): \(c.detail)") }
                let ok = checks.allSatisfy(\.ok)
                sink.finish(extra: ["ok": ok])
                print(ok ? L.cliAllMatch.format(assets.version) : L.cliDifferences.string)
                return ok ? 0 : 1
            }
            return 0
        } catch let e as RootRequired {
            sink.fail(e.localizedDescription)
            FileHandle.standardError.write(Data("\(L.cliErrorPrefix.format(e.localizedDescription))\n".utf8))
            return 77
        } catch let e as UsageError {
            sink.fail(e.message)
            throw e
        } catch {
            sink.fail(error.localizedDescription)
            throw error
        }
    }

    // MARK: - info / copy

    static func printInfo(_ info: StickInfo, json: Bool) {
        if json {
            let object = info.jsonObject
            if let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) {
                print(String(decoding: data, as: UTF8.self))
            }
            return
        }
        func word(_ on: Bool) -> String { on ? L.wordOn.string : L.wordOff.string }
        print(L.cliInfoVersion.format(info.version ?? L.cliUnknownVersion.string))
        print(L.cliInfoStyle.format(info.style.rawValue.uppercased()))
        print(L.cliInfoSecureBoot.format(word(info.secureBoot)))
        print(L.cliInfoUUID.format(info.hasDiskUUID ? L.wordPresent.string : L.wordMissing.string))
        print(L.cliInfoData.format(ByteFormat.string(info.dataBytes)))
        print(L.cliInfoReserve.format("\(info.reserveMiB) MiB"))
    }

    static func copyFiles(_ rest: [String]) throws -> Int32 {
        let opts = try Options.parse(rest)
        guard let to = opts.value("to") else { throw UsageError(message: L.cliCopyNeedsTo.string) }
        guard !opts.positional.isEmpty else { throw UsageError(message: L.cliCopyNeedsFiles.string) }
        let sources = opts.positional.map { URL(fileURLWithPath: $0) }
        for url in sources where !ISOCopier.isImage(url) { print(L.cliCopyNotImage.format(url.lastPathComponent)) }

        var last = ("", -1)
        let copyOptions = CopyOptions(overwrite: opts.has("overwrite"), verify: !opts.has("no-verify"))
        let copier = ISOCopier(
            options: copyOptions,
            progress: { name, index, count, phase, fraction, _ in
                let pct = Int(fraction * 100)
                guard (name, pct) != last else { return }
                last = (name, pct)
                let what = phase == .copying ? L.cliCopyCopying.string : L.cliCopyVerifying.string
                print(
                    "\r\(L.cliCopyProgress.format(what, String(index), String(count), "\(name) \(pct)%"))",
                    terminator: "")
                fflush(stdout)
            })
        let results = try copier.copy(sources, toDirectory: URL(fileURLWithPath: to))
        print("")
        var copied = 0, skipped = 0
        for r in results {
            switch r.outcome {
            case .copied(let sha):
                copied += 1
                print(L.cliCopied.format(r.name, ByteFormat.string(r.bytes), sha))
            case .skippedExists:
                skipped += 1
                print(L.cliCopySkipped.format(r.name))
            }
        }
        print(L.cliCopyDone.format(String(copied), String(skipped)))
        if copied > 0, let volume = try? URL(fileURLWithPath: to).resourceValues(forKeys: [.volumeURLKey]).volume {
            do { _ = try BootTheme.refreshInfo(on: volume, language: parseLanguage(opts)) } catch {
                print(L.cliInfoRefreshNote.format(error.localizedDescription))
            }
        }
        return 0
    }

    static func parseLanguage(_ opts: Options) -> Lang {
        opts.value("language").flatMap { Lang(rawValue: $0.lowercased()) } ?? .current
    }

    /// `bootstick theme <volume>`: the BootStick look on a mounted drive (no administrator rights needed).
    static func theme(_ rest: [String]) throws -> Int32 {
        let opts = try Options.parse(rest)
        guard let path = opts.positional.first else { throw UsageError(message: L.cliThemeNeedsVolume.string) }
        let volume = URL(fileURLWithPath: path, isDirectory: true)
        guard FileManager.default.fileExists(atPath: volume.appendingPathComponent("ventoy").path) else {
            throw UsageError(message: L.cliThemeNotVentoy.format(path))
        }
        let language = parseLanguage(opts)
        if opts.has("remove") {
            try BootTheme.remove(from: volume)
            print(L.cliThemeRemoved.format(path))
        } else if opts.has("refresh") {
            let lines = try BootTheme.refreshInfo(on: volume, language: language) ?? 0
            print(L.cliThemeRefreshed.format(String(lines)))
        } else {
            let summary = try BootTheme.apply(to: volume, language: language)
            print(L.cliThemeApplied.format(path, String(summary.files), String(summary.infoLines)))
        }
        return 0
    }

    struct RootRequired: LocalizedError {
        var hint: String
        var errorDescription: String? { L.cliRootRequired.format(hint) }
    }

    static func parseTarget(_ arg: String) throws -> Target {
        var id = arg
        if id.hasPrefix("/dev/r") {
            id = String(id.dropFirst(6))
        } else if id.hasPrefix("/dev/") {
            id = String(id.dropFirst(5))
        }
        if DiskUtil.isValidWholeDiskID(id) { return .disk(id) }
        if id.hasPrefix("disk") { throw DiskError.invalidIdentifier(arg) }  // diskNsM and the like
        return .image(URL(fileURLWithPath: arg))
    }

    static func loadAssets(_ opts: Options) throws -> VentoyAssets {
        if let p = opts.value("package") {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: p, isDirectory: &isDir) else {
                throw UsageError(message: L.cliPackageMissing.format(p))
            }
            if isDir.boolValue { return try VentoyAssets.load(directory: URL(fileURLWithPath: p)) }
            let cache = FileManager.default.temporaryDirectory.appendingPathComponent("bootstick-\(UUID().uuidString)")
            return try PackageStore.prepare(
                tarball: URL(fileURLWithPath: p), expectedSHA256: opts.value("sha256"), cacheRoot: cache)
        }
        if let online = try? blocking({ () -> VentoyAssets in
            let release = try await PackageStore.latestRelease()
            return try await PackageStore.prepare(release: release)
        }) {
            return online
        }
        if let cached = PackageStore.newestCached() { return cached }
        throw PackageError.network(L.packageOfflineNoCopy.string)
    }

    /// For a real disk: --confirm-size, or typing the identifier. Images need neither.
    static func confirmation(for target: Target, opts: Options, verb: String) throws -> UInt64? {
        guard case .disk(let id) = target else { return nil }
        if let s = opts.value("confirm-size") {
            guard let n = UInt64(s) else { throw UsageError(message: L.cliConfirmSizeInvalid.string) }
            return n
        }
        guard isatty(STDIN_FILENO) != 0 else {
            throw UsageError(message: L.cliNoTerminal.string)
        }
        let info = try DiskUtil.info(id: id)
        try DiskSafety.check(info)
        print(L.cliConfirmHeader.format(verb, info.id, info.title, info.sizeText, info.bus))
        for v in info.volumes {
            print("   \(v.id)  \(v.name.isEmpty ? L.cliUnnamed.string : v.name)  \(ByteFormat.string(v.sizeBytes))")
        }
        print(L.cliConfirmPrompt.format(id), terminator: "")
        fflush(stdout)
        guard readLine()?.trimmingCharacters(in: .whitespaces) == id else {
            throw UsageError(message: L.cliCancelled.string)
        }
        return info.sizeBytes
    }

    // MARK: - Utilities

    struct Options {
        var positional: [String] = []
        var values: [String: String] = [:]
        var flags: Set<String> = []

        func value(_ key: String) -> String? { values[key] }
        func has(_ flag: String) -> Bool { flags.contains(flag) }

        static let withValue: Set<String> = [
            "label", "reserve", "package", "sha256", "confirm-size", "create-size", "progress-file", "to", "language",
        ]
        static let booleans: Set<String> = [
            "gpt", "secure-boot", "no-secure-boot", "force", "overwrite", "no-verify", "json", "no-theme", "refresh",
            "remove",
        ]

        static func parse(_ args: [String]) throws -> Options {
            var o = Options()
            var i = 0
            while i < args.count {
                let a = args[i]
                if a.hasPrefix("--") {
                    let key = String(a.dropFirst(2))
                    if booleans.contains(key) {
                        o.flags.insert(key)
                        i += 1
                        continue
                    }
                    guard withValue.contains(key) else { throw UsageError(message: L.cliUnknownOption.format(a)) }
                    guard i + 1 < args.count else { throw UsageError(message: L.cliOptionNeedsValue.format(a)) }
                    o.values[key] = args[i + 1]
                    i += 2
                } else {
                    o.positional.append(a)
                    i += 1
                }
            }
            return o
        }
    }

    /// Prints progress on screen and, if asked, as JSON line by line (read by the app).
    final class ProgressSink {
        private let file: FileHandle?
        private var lastPrinted = -1

        init(file path: String?) {
            if let path {
                FileManager.default.createFile(atPath: path, contents: nil)
                file = FileHandle(forWritingAtPath: path)
                file?.seekToEndOfFile()
            } else {
                file = nil
            }
        }

        func emit(phase: InstallPhase, fraction: Double, message: String) {
            let pct = Int((fraction * 100).rounded())
            if pct != lastPrinted || phase == .done {
                lastPrinted = pct
                print(String(format: "[%3d%%] %@", pct, message))
                fflush(stdout)
            }
            write(["phase": phase.rawValue, "fraction": fraction, "message": message])
        }

        func finish(extra: [String: Any]) {
            var d: [String: Any] = ["phase": "done", "fraction": 1.0, "message": L.progressDone.string]
            d.merge(extra) { $1 }
            write(d)
        }

        func fail(_ message: String) { write(["phase": "error", "message": message]) }

        private func write(_ object: [String: Any]) {
            guard let file, let data = try? JSONSerialization.data(withJSONObject: object) else { return }
            file.write(data + Data("\n".utf8))
        }
    }
}

/// A synchronous bridge to async APIs (the CLI runs start to finish on one thread).
func blocking<T>(_ op: @escaping () async throws -> T) throws -> T {
    var result: Result<T, Error>?
    let sem = DispatchSemaphore(value: 0)
    Task {
        do { result = .success(try await op()) } catch { result = .failure(error) }
        sem.signal()
    }
    sem.wait()
    return try result!.get()
}
