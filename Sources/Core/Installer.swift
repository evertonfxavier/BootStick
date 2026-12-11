import Foundation

enum InstallPhase: String, Codable {
    case checking, unmounting, writingBoot, writingEFI, formatting, styling, verifying, done
}

/// (phase, overall fraction 0…1, message for the person)
typealias ProgressHandler = (InstallPhase, Double, String) -> Void

enum Target: Equatable {
    case disk(String)  // "disk4"
    case image(URL)  // an .img file (tests, or to write later with dd)
}

struct InstallOptions {
    var label = "Ventoy"
    var reserveMiB: UInt64 = 0
    var style: PartitionStyle = .mbr
    /// Secure Boot support on (the default, as in Ventoy) or off.
    var secureBoot = true
    var diskSignature: UInt32?
    var diskUUID: Data?
    var keepImageAttached = false
    /// Apply the BootStick look of the boot menu (BootTheme) once the data volume is mounted.
    var theme = true
    /// The language of the boot menu footer and image lines.
    var language: Lang = .current
}

struct UpdateOptions {
    /// nil keeps what the stick has now; true or false changes it.
    var secureBoot: Bool?
    /// Rewrite even when the stick already has this Ventoy version (or a newer one).
    var force = false
}

enum InstallError: LocalizedError {
    case badLabel(String)
    case image(String)
    case formatFailed(String)
    case verifyFailed([String])
    case notVentoy(String)

    var errorDescription: String? {
        switch self {
        case .badLabel(let l): return L.installBadLabel.format(l)
        case .image(let why): return L.installImage.format(why)
        case .formatFailed(let why): return L.installFormatFailed.format(why)
        case .verifyFailed(let list): return L.installVerifyFailed.format(list.joined(separator: "; "))
        case .notVentoy(let why): return L.installNotVentoy.format(why)
        }
    }
}

struct InstallResult {
    var layout: DiskLayout
    var diskID: String
    var dataVolumeID: String
    var mountPoint: String?
    var ventoyVersion: String
    var secureBoot: Bool
    /// Why the BootStick boot menu look was not applied, when it was asked for and could not be. The stick works anyway.
    var themeNote: String?
}

struct UpdateResult: Equatable {
    var from: String?
    var to: String
    /// false when the stick was already up to date and nothing was written.
    var wrote: Bool
    var secureBoot: Bool
    var style: PartitionStyle
}

/// A stable identity for each check, so tests and tools do not depend on the localized wording.
enum CheckID: String, CaseIterable {
    case mbrTable, gptTable, dataPartition, efiPartition, emptyEntries, bootCode, diskUUID, fullSector0, coreImage
    case efiImage

    var title: String {
        switch self {
        case .mbrTable: return L.checkMBRTable.string
        case .gptTable: return L.checkGPTTable.string
        case .dataPartition: return L.checkDataPartition.string
        case .efiPartition: return L.checkEFIPartition.string
        case .emptyEntries: return L.checkEmptyEntries.string
        case .bootCode: return L.checkBootCode.string
        case .diskUUID: return L.checkDiskUUID.string
        case .fullSector0: return L.checkFullSector0.string
        case .coreImage: return L.checkCoreImage.string
        case .efiImage: return L.checkEFIImage.string
        }
    }
}

struct VerifyCheck: Equatable {
    var id: CheckID
    var ok: Bool
    var detail: String

    /// The localized name, for display.
    var name: String { id.title }
}

final class Installer {
    let assets: VentoyAssets
    private let progress: ProgressHandler

    init(assets: VentoyAssets, progress: @escaping ProgressHandler = { _, _, _ in }) {
        self.assets = assets
        self.progress = progress
    }

    // MARK: - Install (erases everything)

    func install(
        _ target: Target, options: InstallOptions = InstallOptions(), confirmSizeBytes: UInt64? = nil
    ) throws -> InstallResult {
        progress(.checking, 0.0, L.progressCheckingDisk.string)
        try Self.validateLabel(options.label)
        let r = try Self.resolve(target, confirmSizeBytes: confirmSizeBytes, requireConfirm: true)
        let layout = try DiskLayout(totalSectors: r.totalSectors, reserveMiB: options.reserveMiB, style: options.style)
        let sector0 = try MBR.build(
            template: assets.bootImage, layout: layout,
            diskSignature: options.diskSignature ?? UInt32.random(in: 1...UInt32.max),
            diskUUID: options.diskUUID ?? MBR.randomUUID())
        let gpt =
            layout.style == .gpt
            ? GPT.build(layout: layout, diskGUID: .random(), dataGUID: .random(), efiGUID: .random()) : nil

        let work = try Self.makeWorkDir()
        defer { try? FileManager.default.removeItem(at: work) }
        let efiImage = try efiImage(secureBoot: options.secureBoot, in: work)

        if let id = r.diskID {
            progress(.unmounting, 0.03, L.progressUnmounting.string)
            try DiskUtil.unmountAll(id: id)
        }

        progress(.writingBoot, 0.06, L.progressWritingBoot.string)
        let io = try RawIO(path: r.rawPath, writable: true)
        do {
            // The first MiB is all ours (sector 0, the GPT, GRUB): write it whole, so nothing old survives in it.
            var head = Data(count: Int(DiskLayout.dataStart * DiskLayout.sectorSize))
            head.replaceSubrange(0..<512, with: sector0)
            if let gpt { head.replaceSubrange(512..<512 + gpt.primary.count, with: gpt.primary) }
            let core = assets.coreArea(for: layout.style)
            let coreStart = Int(core.startLBA * DiskLayout.sectorSize)
            head.replaceSubrange(coreStart..<coreStart + core.data.count, with: core.data)
            try io.write(head, at: 0)

            progress(.writingEFI, 0.10, L.progressWritingEFI.string)
            try io.copy(from: efiImage, to: layout.efiStart * DiskLayout.sectorSize) { [progress] f in
                progress(.writingEFI, 0.10 + 0.45 * f, L.progressWritingEFI.string)
            }
            if let gpt {
                try io.write(
                    gpt.backup, at: (layout.totalSectors - DiskLayout.gptBackupSectors) * DiskLayout.sectorSize)
            } else {
                // Leftovers of an old GPT at the end of the disk would confuse macOS: zero what the EFI image does not cover.
                let tail = min(layout.reserveSectors, 34)
                if tail > 0 {
                    try io.write(
                        Data(count: Int(tail * DiskLayout.sectorSize)),
                        at: (layout.totalSectors - tail) * DiskLayout.sectorSize)
                }
            }
            io.sync()
        } catch {
            io.close()
            throw error
        }
        io.close()

        progress(.formatting, 0.60, L.progressFormatting.string)
        let diskID: String
        let attachedHere: Bool
        switch target {
        case .disk(let id): diskID = id; attachedHere = false
        case .image(let url): diskID = try DiskImage.attach(url); attachedHere = true
        }
        defer { if attachedHere && !options.keepImageAttached { DiskImage.detach(diskID) } }

        if !attachedHere { try? DiskUtil.unmountAll(id: diskID) }  // macOS may have remounted the old partition
        let slice = "\(diskID)s1"
        try Self.waitForPartition(slice, bytes: layout.dataBytes)
        try Self.erase(slice: slice, label: options.label)
        let mount = Self.mountPoint(of: slice)

        var themeNote: String?
        if options.theme {
            progress(.styling, 0.88, L.progressStyling.string)
            if let mount {
                do {
                    try BootTheme.apply(to: URL(fileURLWithPath: mount, isDirectory: true), language: options.language)
                } catch {
                    themeNote = error.localizedDescription
                }
            } else {
                themeNote = L.themeIO.format(slice)
            }
        }

        progress(.verifying, 0.92, L.progressVerifyingWrite.string)
        let reader = try RawIO(path: r.rawPath, writable: false)
        defer { reader.close() }
        let failed = try verifyChecks(
            io: reader, totalSectors: layout.totalSectors, exactSector0: sector0, efiImage: efiImage
        ).filter { !$0.ok }
        if !failed.isEmpty { throw InstallError.verifyFailed(failed.map { "\($0.name): \($0.detail)" }) }

        progress(.done, 1.0, L.progressDone.string)
        return InstallResult(
            layout: layout, diskID: diskID, dataVolumeID: slice, mountPoint: mount, ventoyVersion: assets.version,
            secureBoot: options.secureBoot, themeNote: themeNote)
    }

    // MARK: - Update (keeps the data partition)

    /// Rewrites only the boot code, GRUB and the EFI partition. The partition table, the stick's identity, the
    /// sectors Ventoy keeps between versions and the ISOs stay intact. Does nothing when the stick already has this
    /// version (or a newer one), unless `force`.
    func update(
        _ target: Target, options: UpdateOptions = UpdateOptions(), confirmSizeBytes: UInt64? = nil
    ) throws -> UpdateResult {
        progress(.checking, 0.0, L.progressCheckingDrive.string)
        let r = try Self.resolve(target, confirmSizeBytes: confirmSizeBytes, requireConfirm: true)

        let probe = try RawIO(path: r.rawPath, writable: false)
        let current: StickInfo
        let oldSector0: Data
        let preserved: Data
        let entries: [PartitionEntry]
        do {
            defer { probe.close() }
            current = try StickInfo.read(probe, totalSectors: r.totalSectors)
            oldSector0 = try probe.read(at: 0, length: 512)
            entries = try MBR.parse(oldSector0)
            preserved = try probe.read(
                at: Self.preservedRange.lowerBound * DiskLayout.sectorSize, length: Self.preservedRange.count * 512)
        }
        let secureBoot = options.secureBoot ?? current.secureBoot

        if !options.force, let installed = current.version,
            PackageStore.compareVersions(installed, assets.version) != .orderedAscending,
            secureBoot == current.secureBoot
        {
            progress(.done, 1.0, L.progressUpToDate.format(installed))
            return UpdateResult(
                from: installed, to: assets.version, wrote: false, secureBoot: current.secureBoot, style: current.style)
        }

        let work = try Self.makeWorkDir()
        defer { try? FileManager.default.removeItem(at: work) }
        let efiImage = try efiImage(secureBoot: secureBoot, in: work)

        if let id = r.diskID {
            progress(.unmounting, 0.05, L.progressUnmounting.string)
            try DiskUtil.unmountAll(id: id)
        }

        // boot.img's code, with the stick's own identity put back (a stick made before this existed gets one now),
        // and the old signature and table after it
        var newSector0 = Data(assets.bootImage.prefix(MBR.codeSize))
        if current.style == .gpt { newSector0[MBR.kernelSectorOffset] = MBR.gptKernelSector }
        let oldUUID = oldSector0.subdata(in: MBR.diskUUIDOffset..<MBR.diskUUIDOffset + MBR.diskUUIDSize)
        newSector0.replaceSubrange(
            MBR.diskUUIDOffset..<MBR.diskUUIDOffset + MBR.diskUUIDSize,
            with: oldUUID.contains { $0 != 0 } ? oldUUID : MBR.randomUUID())
        newSector0.append(oldSector0.suffix(512 - MBR.codeSize))
        // Old Ventoy builds could leave the second partition active; the first must be.
        if current.style == .mbr, !entries[0].active, entries[1].active {
            newSector0[MBR.tableOffset] = 0x80
            newSector0[MBR.tableOffset + 16] = 0x00
        }

        progress(.writingBoot, 0.15, L.progressUpdatingGRUB.string)
        let io = try RawIO(path: r.rawPath, writable: true)
        do {
            try io.write(newSector0, at: 0)
            let core = assets.coreArea(for: current.style)
            try io.write(core.data, at: core.startLBA * DiskLayout.sectorSize)
            try io.write(preserved, at: Self.preservedRange.lowerBound * DiskLayout.sectorSize)
            try io.copy(from: efiImage, to: current.efiStart * DiskLayout.sectorSize) { [progress] f in
                progress(.writingEFI, 0.2 + 0.6 * f, L.progressUpdatingEFI.string)
            }
            if current.style == .gpt { try GPT.ensureEFIAttribute(io, totalSectors: r.totalSectors) }
            io.sync()
        } catch {
            io.close()
            throw error
        }
        io.close()

        progress(.verifying, 0.9, L.progressVerifying.string)
        let reader = try RawIO(path: r.rawPath, writable: false)
        defer { reader.close() }
        let failed = try verifyChecks(
            io: reader, totalSectors: r.totalSectors, exactSector0: newSector0, efiImage: efiImage
        ).filter { !$0.ok }
        if !failed.isEmpty { throw InstallError.verifyFailed(failed.map { "\($0.name): \($0.detail)" }) }
        progress(.done, 1.0, L.progressDone.string)
        return UpdateResult(
            from: current.version, to: assets.version, wrote: true, secureBoot: secureBoot, style: current.style)
    }

    // MARK: - Verify and info (read-only)

    func verify(_ target: Target) throws -> [VerifyCheck] {
        let r = try Self.resolve(target, confirmSizeBytes: nil, requireConfirm: false)
        let io = try RawIO(path: r.rawPath, writable: false)
        defer { io.close() }
        // Compare with the image that matches what the stick says about Secure Boot.
        let secureBoot = (try? StickInfo.read(io, totalSectors: r.totalSectors))?.secureBoot ?? true
        let work = try Self.makeWorkDir()
        defer { try? FileManager.default.removeItem(at: work) }
        let efiImage = try efiImage(secureBoot: secureBoot, in: work)
        return try verifyChecks(io: io, totalSectors: r.totalSectors, exactSector0: nil, efiImage: efiImage)
    }

    /// Needs no Ventoy package: it only reads the stick.
    static func info(_ target: Target) throws -> StickInfo {
        let r = try resolve(target, confirmSizeBytes: nil, requireConfirm: false)
        let io = try RawIO(path: r.rawPath, writable: false)
        defer { io.close() }
        return try StickInfo.read(io, totalSectors: r.totalSectors)
    }

    // MARK: - Internals

    /// Sectors 2040…2047, preserved across updates.
    private static let preservedRange = VentoyAssets.preservedSectors

    private struct Resolved {
        let rawPath: String
        let totalSectors: UInt64
        let diskID: String?
    }

    private static func resolve(_ target: Target, confirmSizeBytes: UInt64?, requireConfirm: Bool) throws -> Resolved {
        switch target {
        case .disk(let id):
            let info = try DiskUtil.info(id: id)
            try DiskSafety.check(info)
            try DiskSafety.checkConfirmation(info: info, confirmSizeBytes: confirmSizeBytes, required: requireConfirm)
            return Resolved(rawPath: info.rawNode, totalSectors: info.sectors, diskID: id)
        case .image(let url):
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? UInt64) ?? 0
            guard size > 0 else { throw InstallError.image(L.imageMissing.format(url.lastPathComponent)) }
            guard size % DiskLayout.sectorSize == 0 else { throw InstallError.image(L.imageBadSize.string) }
            return Resolved(rawPath: url.path, totalSectors: size / DiskLayout.sectorSize, diskID: nil)
        }
    }

    static func makeWorkDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bootstick-work-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// The EFI image to write: the package's, or a copy of it with Secure Boot support off.
    private func efiImage(secureBoot: Bool, in work: URL) throws -> URL {
        secureBoot ? assets.efiImage : try VentoyEFI.imageWithoutSecureBoot(from: assets.efiImage, in: work)
    }

    static func validateLabel(_ label: String) throws {
        let banned = CharacterSet(charactersIn: "/:\\\"'`*?<>|").union(.controlCharacters)
        guard (1...11).contains(label.count), label.rangeOfCharacter(from: banned) == nil else {
            throw InstallError.badLabel(label)
        }
    }

    private func verifyChecks(
        io: RawIO, totalSectors: UInt64, exactSector0: Data?, efiImage: URL
    ) throws -> [VerifyCheck] {
        var out: [VerifyCheck] = []
        func add(
            _ id: CheckID, _ ok: Bool, ok okDetail: @autoclosure () -> String, bad badDetail: @autoclosure () -> String
        ) {
            out.append(VerifyCheck(id: id, ok: ok, detail: ok ? okDetail() : badDetail()))
        }
        let s0 = try io.read(at: 0, length: 512)
        let entries: [PartitionEntry]
        do { entries = try MBR.parse(s0) } catch {
            add(.mbrTable, false, ok: "", bad: L.detailNoSignature.string)
            return out
        }
        let isGPT = entries[0].type == 0xEE
        let style: PartitionStyle = isGPT ? .gpt : .mbr
        var efiStart: UInt64?

        if isGPT {
            add(.mbrTable, entries[0].startLBA == 1, ok: L.detailProtectiveOK.string, bad: L.detailProtectiveBad.string)
            do {
                let (table, backupOK) = try GPT.read(io, totalSectors: totalSectors)
                add(.gptTable, backupOK, ok: L.detailGPTOK.string, bad: L.detailGPTBackupBad.string)
                let data = table.entries[0], efi = table.entries[1]
                add(
                    .dataPartition,
                    data.type == .basicData && data.first == DiskLayout.dataStart && data.name == "Ventoy",
                    ok: L.detailDataOKGPT.string, bad: L.detailDataBadGPT.format(String(data.first)))
                let efiOK =
                    efi.sectors == DiskLayout.efiSectors && efi.last < totalSectors && efi.name == "VTOYEFI"
                    && efi.attributes == GPT.noAutomount
                add(.efiPartition, efiOK, ok: L.detailEFIOKGPT.string, bad: L.detailEFIBadGPT.string)
                add(
                    .emptyEntries, table.entries.dropFirst(2).allSatisfy(\.isEmpty), ok: L.detailYes.string,
                    bad: L.detailExtraPartitions.string)
                if efiOK { efiStart = efi.first }
            } catch {
                add(.gptTable, false, ok: "", bad: error.localizedDescription)
            }
        } else {
            let data = entries[0], efi = entries[1]
            add(.mbrTable, true, ok: L.detailMBROK.string, bad: "")
            add(
                .dataPartition, data.type == 0x07 && data.active && UInt64(data.startLBA) == DiskLayout.dataStart,
                ok: L.detailDataOK.string,
                bad: L.detailDataBad.format(String(data.type, radix: 16), String(data.startLBA)))
            let efiOK =
                efi.type == 0xEF && UInt64(efi.sectors) == DiskLayout.efiSectors && efi.endLBA <= totalSectors
            add(.efiPartition, efiOK, ok: L.detailEFIOK.string, bad: L.detailEFIBad.string)
            add(
                .emptyEntries, entries[2].type == 0 && entries[3].type == 0,
                ok: L.detailYes.string, bad: L.detailExtraPartitions.string)
            if efiOK { efiStart = UInt64(efi.startLBA) }
        }

        // The boot code, except the stick's own identity (it differs from stick to stick)
        var expectedCode = Data(assets.bootImage.prefix(MBR.codeSize))
        if style == .gpt { expectedCode[MBR.kernelSectorOffset] = MBR.gptKernelSector }
        var actualCode = Data(s0.prefix(MBR.codeSize))
        let uuidRange = MBR.diskUUIDOffset..<MBR.diskUUIDOffset + MBR.diskUUIDSize
        expectedCode.replaceSubrange(uuidRange, with: Data(count: MBR.diskUUIDSize))
        actualCode.replaceSubrange(uuidRange, with: Data(count: MBR.diskUUIDSize))
        add(.bootCode, actualCode == expectedCode, ok: L.detailBootOK.string, bad: L.detailBootBad.string)
        add(
            .diskUUID, s0[uuidRange].contains { $0 != 0 }, ok: L.detailUUIDOK.string, bad: L.detailUUIDMissing.string)
        if let exact = exactSector0 {
            add(.fullSector0, s0 == exact, ok: L.detailIdentical.string, bad: L.detailSector0Bad.string)
        }

        // GRUB, up to the sectors Ventoy keeps between versions
        let core = assets.coreArea(for: style)
        let comparable = Int(Self.preservedRange.lowerBound - core.startLBA) * 512
        let onDisk = try io.read(at: core.startLBA * DiskLayout.sectorSize, length: comparable)
        add(
            .coreImage, onDisk == core.data.prefix(comparable), ok: L.detailIdentical.string,
            bad: L.detailCoreBad.string)

        if let start = efiStart {
            let off = try io.firstMismatch(against: efiImage, at: start * DiskLayout.sectorSize)
            add(
                .efiImage, off == nil,
                ok: L.detailEFIImageOK.format(assets.version),
                bad: L.detailEFIImageBad.format(String(off ?? 0)))
        }
        return out
    }

    static func waitForPartition(_ slice: String, bytes: UInt64, timeout: TimeInterval = 30) throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let r = try? Shell.run(Shell.diskutil, ["info", "-plist", "/dev/\(slice)"]), r.status == 0,
                let p = try? PropertyListSerialization.propertyList(from: r.out, format: nil) as? [String: Any],
                let size = (p["TotalSize"] as? NSNumber ?? p["Size"] as? NSNumber)?.uint64Value, size == bytes
            {
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        throw InstallError.formatFailed(L.formatPartitionMissing.format(slice))
    }

    static func erase(slice: String, label: String) throws {
        let r = try Shell.run(Shell.diskutil, ["eraseVolume", "ExFAT", label, "/dev/\(slice)"])
        guard r.status == 0 else {
            throw InstallError.formatFailed(
                (r.err.isEmpty ? r.text : r.err).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    static func mountPoint(of slice: String) -> String? {
        guard let r = try? Shell.run(Shell.diskutil, ["info", "-plist", "/dev/\(slice)"]), r.status == 0,
            let p = try? PropertyListSerialization.propertyList(from: r.out, format: nil) as? [String: Any],
            let mp = p["MountPoint"] as? String, !mp.isEmpty
        else { return nil }
        return mp
    }
}

/// Raw disk images: they let us test without hardware and produce an .img.
enum DiskImage {
    static func createBlank(at url: URL, mebibytes: UInt64) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        try h.truncate(atOffset: mebibytes * 1_048_576)
    }

    static func attach(_ url: URL) throws -> String {
        let r = try Shell.run(
            Shell.hdiutil, ["attach", "-nomount", "-nobrowse", "-imagekey", "diskimage-class=CRawDiskImage", url.path])
        guard r.status == 0 else {
            throw InstallError.image(L.imageAttachFailed.format(r.err.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        for line in r.text.split(whereSeparator: \.isNewline) {
            let token = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
            if token.hasPrefix("/dev/") {
                let id = String(token.dropFirst(5))
                if DiskUtil.isValidWholeDiskID(id) { return id }
            }
        }
        throw InstallError.image(L.imageNoDevice.string)
    }

    static func detach(_ id: String) {
        guard DiskUtil.isValidWholeDiskID(id) else { return }
        // Spotlight/Finder may hold the volume for a moment; retry before giving up.
        for attempt in 0..<8 {
            if let r = try? Shell.run(Shell.hdiutil, ["detach", "/dev/\(id)", "-force"]), r.status == 0 { return }
            // gone already? then it is detached
            if let r = try? Shell.run(Shell.diskutil, ["info", "/dev/\(id)"]), r.status != 0 { return }
            if attempt < 7 { Thread.sleep(forTimeInterval: 0.5) }
        }
    }
}
