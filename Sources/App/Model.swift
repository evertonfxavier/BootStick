import AppKit
import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case install, update, copy, settings
        var id: String { rawValue }
        /// The command line verb for the modes that run as administrator.
        var verb: String { rawValue }
        var title: String {
            switch self {
            case .install: return L.modeInstall.string
            case .update: return L.modeUpdate.string
            case .copy: return L.modeCopy.string
            case .settings: return L.modeSettings.string
            }
        }
    }

    enum SecureBootChoice: String, CaseIterable, Identifiable {
        case keep, on, off
        var id: String { rawValue }
        var title: String {
            switch self {
            case .keep: return L.optionKeep.string
            case .on: return L.optionOn.string
            case .off: return L.optionOff.string
            }
        }
    }

    enum VentoyState {
        case checking
        case ready(VentoyAssets, offline: Bool)
        case failed(String)
    }

    enum StickState {
        case unknown
        case checking
        case known(StickInfo)
        case failed(String)
    }

    struct Summary {
        var mode: Mode
        var diskID: String
        var mountPoint: String?
        var version: String
        var fromVersion: String?
        var wrote = true
        var copied: [CopyItemResult] = []
        /// Why the BootStick boot menu look (or the image info) was not applied, if it was not.
        var themeNote: String?
    }

    enum RunState {
        case idle
        case running(fraction: Double, message: String)
        case done(Summary)
        case failed(String)
    }

    @Published var disks: [DiskInfo] = []
    @Published var selectedID: String? {
        didSet { if selectedID != oldValue { stick = .unknown } }
    }
    @Published var mode: Mode = .install
    @Published var label = L.defaultLabel.string
    @Published var reserveGB = 0
    @Published var style: PartitionStyle = .mbr
    @Published var secureBoot = true
    /// What the last "apply look" / "refresh info" in Settings said.
    @Published var lookMessage: String?
    @Published var updateSecureBoot: SecureBootChoice = .keep
    @Published var forceUpdate = false
    @Published var stick: StickState = .unknown
    @Published var isoFiles: [URL] = []
    @Published var copyOverwrite = false
    @Published var copyVerify = true
    @Published var copySubfolder = ""
    @Published var ventoy: VentoyState = .checking
    @Published var run: RunState = .idle
    @Published var isCopying = false
    @Published var showConfirm = false
    @Published var showConfig = false
    @Published var diskListError: String?

    private var copyCancel: FinishFlag?

    var selectedDisk: DiskInfo? { disks.first { $0.id == selectedID } }

    var isRunning: Bool { if case .running = run { return true } else { return false } }

    var labelIsValid: Bool { (try? Installer.validateLabel(label)) != nil }

    var assets: VentoyAssets? {
        if case .ready(let a, _) = ventoy { return a }
        return nil
    }

    /// The stick's data volume, when macOS has it mounted (the EFI partition is not it).
    var dataVolume: URL? {
        guard
            let mount = selectedDisk?.volumes.first(where: { $0.mountPoint != nil && $0.name != "VTOYEFI" })?.mountPoint
        else { return nil }
        return URL(fileURLWithPath: mount)
    }

    var copyFolderIsValid: Bool {
        let sub = copySubfolder.trimmingCharacters(in: .whitespaces)
        return sub.isEmpty || ISOCopier.isSafeSubfolder(sub)
    }

    var isoTotalBytes: UInt64 {
        isoFiles.reduce(0) { total, url in
            total
                + (((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.uint64Value
                    ?? 0)
        }
    }

    var canStart: Bool {
        guard selectedDisk != nil, !isRunning else { return false }
        switch mode {
        case .install: return assets != nil && labelIsValid
        case .update: return assets != nil
        case .copy: return dataVolume != nil && !isoFiles.isEmpty && copyFolderIsValid
        case .settings: return dataVolume != nil
        }
    }

    /// What a check of the stick says about updating, given the downloaded package.
    var updateAdvice: String? {
        guard case .known(let info) = stick, let assets, let installed = info.version else { return nil }
        switch PackageStore.compareVersions(installed, assets.version) {
        case .orderedAscending: return L.stickUpdateAvailable.format(installed, assets.version)
        case .orderedSame: return L.stickUpToDate.string
        case .orderedDescending: return L.stickNewer.string
        }
    }

    // MARK: - Disks

    func refreshDisks() {
        guard !isRunning else { return }
        Task {
            let result = await Task.detached { Result { try DiskUtil.listExternal() } }.value
            switch result {
            case .success(let list):
                diskListError = nil
                if list != disks { disks = list }
                if let sel = selectedID, !list.contains(where: { $0.id == sel }) { selectedID = nil }
                if selectedID == nil, list.count == 1 { selectedID = list[0].id }
            case .failure(let e):
                diskListError = e.localizedDescription
            }
        }
    }

    // MARK: - Ventoy

    func prepareVentoy() {
        ventoy = .checking
        Task {
            do {
                let release = try await PackageStore.latestRelease()
                let assets = try await PackageStore.prepare(release: release)
                ventoy = .ready(assets, offline: false)
            } catch {
                if let cached = PackageStore.newestCached() {
                    ventoy = .ready(cached, offline: true)
                } else {
                    ventoy = .failed(error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Reading the stick (needs administrator rights: it reads the raw disk)

    func checkStick() {
        guard let disk = selectedDisk, !isRunning else { return }
        stick = .checking
        let exe = Bundle.main.executablePath ?? CommandLine.arguments[0]
        Task { [weak self] in
            let outcome = await Task.detached { Result { try Elevation.runAsAdmin([exe, "info", disk.id, "--json"]) } }
                .value
            guard let self, self.selectedID == disk.id else { return }
            switch outcome {
            case .failure(let e):
                self.stick = .failed(e.localizedDescription)
            case .success(let o) where o.cancelled:
                self.stick = .unknown
            case .success(let o):
                if o.status == 0, let info = StickInfo.parse(output: o.output) {
                    self.stick = .known(info)
                } else {
                    self.stick = .failed(Self.tail(o.output))
                }
            }
        }
    }

    // MARK: - Write (install and update): runs its own binary in CLI mode as administrator

    func start() {
        guard let disk = selectedDisk, let assets, canStart, mode == .install || mode == .update else { return }
        let mode = self.mode
        let exe = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "bootstick-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let progressFile = dir.appendingPathComponent("progress.jsonl")
        FileManager.default.createFile(atPath: progressFile.path, contents: nil)

        var argv = [
            exe, mode.verb, disk.id,
            "--package", assets.efiImage.deletingLastPathComponent().path,
            "--confirm-size", String(disk.sizeBytes),
            "--progress-file", progressFile.path,
        ]
        if mode == .install {
            argv += ["--label", label, "--reserve", String(reserveGB * 1024)]
            if style == .gpt { argv.append("--gpt") }
            if !secureBoot { argv.append("--no-secure-boot") }
            argv += ["--language", Lang.current.rawValue]  // the process that runs as root may not know the person's
        } else {
            if forceUpdate { argv.append("--force") }
            switch updateSecureBoot {
            case .keep: break
            case .on: argv.append("--secure-boot")
            case .off: argv.append("--no-secure-boot")
            }
        }

        run = .running(fraction: 0, message: L.appWaitingAuthorization.string)
        let finished = FinishFlag()

        let poller = Task { [weak self] in
            while !finished.value, !Task.isCancelled {
                if let self, let last = ProgressFile.lastEvent(at: progressFile), last.phase != "error" {
                    if case .running = self.run { self.run = .running(fraction: last.fraction, message: last.message) }
                }
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }

        Task { [weak self] in
            let outcome = await Task.detached { Result { try Elevation.runAsAdmin(argv) } }.value
            finished.value = true
            poller.cancel()
            let last = ProgressFile.lastEvent(at: progressFile)
            try? FileManager.default.removeItem(at: dir)
            guard let self else { return }
            switch outcome {
            case .failure(let e):
                self.run = .failed(e.localizedDescription)
            case .success(let o) where o.cancelled:
                self.run = .idle
            case .success(let o) where o.status == 0:
                self.run = .done(
                    Summary(
                        mode: mode, diskID: disk.id, mountPoint: last?.mountPoint,
                        version: last?.version ?? assets.version, fromVersion: last?.from, wrote: last?.wrote ?? true,
                        themeNote: last?.themeNote))
            case .success(let o):
                let reason = last?.phase == "error" ? last?.message : nil
                self.run = .failed(reason ?? Self.tail(o.output))
            }
            self.stick = .unknown
            self.refreshDisks()
        }
    }

    // MARK: - Copy ISOs (no administrator rights: the volume is the person's)

    func chooseISOs() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = L.copyPanelPrompt.string
        panel.message = L.copyPanelMessage.string
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !isoFiles.contains(url) { isoFiles.append(url) }
    }

    func removeISO(_ url: URL) { isoFiles.removeAll { $0 == url } }

    func startCopy() {
        guard canStart, mode == .copy, let base = dataVolume else { return }
        let sub = copySubfolder.trimmingCharacters(in: .whitespaces)
        let destination = sub.isEmpty ? base : base.appendingPathComponent(sub, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        } catch {
            run = .failed(error.localizedDescription)
            return
        }
        let files = isoFiles
        let options = CopyOptions(overwrite: copyOverwrite, verify: copyVerify)
        let cancel = FinishFlag()
        copyCancel = cancel
        isCopying = true
        run = .running(
            fraction: 0,
            message: L.copyProgressCopying.format(files[0].lastPathComponent, "1", String(files.count)))
        let diskID = selectedID ?? ""
        let model = self
        Task.detached {
            let copier = ISOCopier(
                options: options, isCancelled: { cancel.value },
                progress: { name, index, count, phase, _, overall in
                    Task { @MainActor in model.copyProgress(name, index, count, phase, overall) }
                })
            let result = Result { try copier.copy(files, toDirectory: destination) }
            var note: String?
            if case .success(let items) = result,
                items.contains(where: { if case .copied = $0.outcome { true } else { false } })
            {
                do { _ = try BootTheme.refreshInfo(on: base) } catch {
                    note = L.cliInfoRefreshNote.format(error.localizedDescription)
                }
            }
            await model.finishCopy(result, destination: destination, diskID: diskID, note: note)
        }
    }

    func cancelCopy() { copyCancel?.value = true }

    // MARK: - Boot menu look on a mounted stick (Settings; no administrator rights)

    func applyLook() { runLook(apply: true) }
    func refreshImageInfo() { runLook(apply: false) }

    private func runLook(apply: Bool) {
        guard let volume = dataVolume else { return }
        lookMessage = nil
        Task {
            let outcome = await Task.detached { () -> Result<Int, Error> in
                Result {
                    if apply { return try BootTheme.apply(to: volume).infoLines }
                    return try BootTheme.refreshInfo(on: volume) ?? 0
                }
            }.value
            switch outcome {
            case .success(let lines):
                lookMessage = (apply ? L.settingsLookApplied : L.settingsInfoRefreshed).format(String(lines))
            case .failure(let error):
                lookMessage = error.localizedDescription
            }
        }
    }

    private func copyProgress(_ name: String, _ index: Int, _ count: Int, _ phase: ISOCopier.Phase, _ overall: Double) {
        guard case .running = run, isCopying else { return }
        let text = phase == .copying ? L.copyProgressCopying : L.copyProgressVerifying
        run = .running(fraction: overall, message: text.format(name, String(index), String(count)))
    }

    private func finishCopy(
        _ result: Result<[CopyItemResult], Error>, destination: URL, diskID: String, note: String? = nil
    ) {
        isCopying = false
        copyCancel = nil
        switch result {
        case .success(let results):
            isoFiles = []
            run = .done(
                Summary(
                    mode: .copy, diskID: diskID, mountPoint: destination.path, version: "", copied: results,
                    themeNote: note))
        case .failure(let error):
            if (error as? CopyError) == .cancelled { run = .idle } else { run = .failed(error.localizedDescription) }
        }
        refreshDisks()
    }

    // MARK: - Misc

    func reset() {
        run = .idle
        refreshDisks()
    }

    func eject(_ diskID: String) {
        Task.detached { _ = try? Shell.run(Shell.diskutil, ["eject", "/dev/\(diskID)"]) }
    }

    static func tail(_ output: String) -> String {
        let lines = output.split(whereSeparator: \.isNewline).suffix(3).joined(separator: "\n")
        return lines.isEmpty ? L.appNoMessage.string : lines
    }
}

/// A flag shared between tasks (the UI only reads/writes it from the main actor or from short tasks).
final class FinishFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = false
    var value: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _value
        }
        set {
            lock.lock()
            _value = newValue
            lock.unlock()
        }
    }
}

/// Reads the JSON-lines file that the CLI (running as root) writes.
enum ProgressFile {
    struct Event {
        var phase: String
        var fraction: Double
        var message: String
        var mountPoint: String?
        var version: String?
        var from: String?
        var wrote: Bool?
        var themeNote: String?
    }

    static func lastEvent(at url: URL) -> Event? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() {
            guard let obj = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                let phase = obj["phase"] as? String
            else { continue }
            let mp = obj["mountPoint"] as? String
            let from = obj["from"] as? String
            let themeNote = obj["themeNote"] as? String
            return Event(
                phase: phase,
                fraction: (obj["fraction"] as? NSNumber)?.doubleValue ?? 0,
                message: obj["message"] as? String ?? "",
                mountPoint: (mp?.isEmpty ?? true) ? nil : mp,
                version: obj["version"] as? String,
                from: (from?.isEmpty ?? true) ? nil : from,
                wrote: obj["wrote"] as? Bool,
                themeNote: (themeNote?.isEmpty ?? true) ? nil : themeNote
            )
        }
        return nil
    }
}
