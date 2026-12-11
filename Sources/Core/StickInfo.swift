import Foundation

/// What a Ventoy stick says about itself: how it is partitioned, which Ventoy it has, whether Secure Boot support is
/// on. Reading it takes read access to the raw disk, so a real disk needs administrator rights.
struct StickInfo: Equatable {
    var style: PartitionStyle
    var totalSectors: UInt64
    var dataStart: UInt64
    var efiStart: UInt64
    var version: String?
    var secureBoot: Bool
    /// The stick's random identity (sector 0, offset 384). Sticks made by older BootStick builds lack it.
    var hasDiskUUID: Bool

    var dataSectors: UInt64 { efiStart - dataStart }
    var dataBytes: UInt64 { dataSectors * DiskLayout.sectorSize }

    /// Free space after the EFI partition, in whole MiB (the backup GPT is not counted).
    var reserveMiB: UInt64 {
        let tail = totalSectors - (efiStart + DiskLayout.efiSectors) - (style == .gpt ? DiskLayout.gptBackupSectors : 0)
        return tail / 2_048
    }

    // MARK: - As JSON (what `bootstick info --json` prints and the window reads back)

    var jsonObject: [String: Any] {
        [
            "style": style.rawValue, "version": version ?? "", "secureBoot": secureBoot, "hasDiskUUID": hasDiskUUID,
            "reserveMiB": reserveMiB, "dataBytes": dataBytes, "efiStartLBA": efiStart, "totalSectors": totalSectors,
        ]
    }

    /// The last line of a command's output that is a JSON object (the command may print other things around it).
    static func parse(output: String) -> StickInfo? {
        for line in output.split(whereSeparator: \.isNewline).reversed() where line.hasPrefix("{") {
            if let object = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] {
                return StickInfo(json: object)
            }
        }
        return nil
    }

    static func read(_ store: BlockStore, totalSectors: UInt64) throws -> StickInfo {
        let sector0 = try store.read(at: 0, length: 512)
        let entries: [PartitionEntry]
        do { entries = try MBR.parse(sector0) } catch { throw InstallError.notVentoy(L.notVentoyNoMBR.string) }

        let style: PartitionStyle
        let dataStart: UInt64
        let efiStart: UInt64
        if entries[0].type == 0xEE {
            style = .gpt
            let table: GPT.Table
            do { table = try GPT.read(store, totalSectors: totalSectors).table } catch {
                throw InstallError.notVentoy(error.localizedDescription)
            }
            let data = table.entries[0], efi = table.entries[1]
            guard !data.isEmpty, data.first == DiskLayout.dataStart else {
                throw InstallError.notVentoy(L.notVentoyDataPartition.string)
            }
            guard efi.sectors == DiskLayout.efiSectors, efi.last < totalSectors, efi.name.hasPrefix("VTOY") else {
                throw InstallError.notVentoy(L.notVentoyNoEFI.string)
            }
            dataStart = data.first
            efiStart = efi.first
        } else {
            style = .mbr
            let data = entries[0], efi = entries[1]
            guard data.type == 0x07, UInt64(data.startLBA) == DiskLayout.dataStart else {
                throw InstallError.notVentoy(L.notVentoyDataPartition.string)
            }
            guard efi.type == 0xEF, UInt64(efi.sectors) == DiskLayout.efiSectors, efi.endLBA <= totalSectors else {
                throw InstallError.notVentoy(L.notVentoyNoEFI.string)
            }
            dataStart = UInt64(data.startLBA)
            efiStart = UInt64(efi.startLBA)
        }
        let label = try store.read(at: efiStart * DiskLayout.sectorSize, length: 512)
        guard VentoyAssets.isVentoyEFISector(label) else { throw InstallError.notVentoy(L.notVentoyNoLabel.string) }

        let efi = try? VentoyEFI.info(OffsetStore(store, base: efiStart * DiskLayout.sectorSize))
        let uuid = sector0.subdata(in: MBR.diskUUIDOffset..<MBR.diskUUIDOffset + MBR.diskUUIDSize)
        return StickInfo(
            style: style, totalSectors: totalSectors, dataStart: dataStart, efiStart: efiStart,
            version: efi?.version, secureBoot: efi?.secureBoot ?? true, hasDiskUUID: uuid.contains { $0 != 0 })
    }
}

extension StickInfo {
    init?(json o: [String: Any]) {
        guard let styleText = o["style"] as? String, let style = PartitionStyle(rawValue: styleText),
            let efi = (o["efiStartLBA"] as? NSNumber)?.uint64Value,
            let total = (o["totalSectors"] as? NSNumber)?.uint64Value, let secure = o["secureBoot"] as? Bool
        else { return nil }
        self.init(
            style: style, totalSectors: total, dataStart: DiskLayout.dataStart, efiStart: efi,
            version: (o["version"] as? String).flatMap { $0.isEmpty ? nil : $0 }, secureBoot: secure,
            hasDiskUUID: o["hasDiskUUID"] as? Bool ?? false)
    }
}
