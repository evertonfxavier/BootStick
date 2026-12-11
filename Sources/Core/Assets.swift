import Foundation

enum AssetsError: LocalizedError {
    case missing(String)
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .missing(let f): return L.assetsMissing.format(f)
        case .invalid(let why): return L.assetsInvalid.format(why)
        }
    }
}

/// The three Ventoy blobs the installer needs, already decompressed.
struct VentoyAssets {
    static let efiImageSize: UInt64 = DiskLayout.efiSectors * DiskLayout.sectorSize
    static let coreAreaSectors = 2_047
    static let efiLabel = Array("VTOYEFI    ".utf8)

    let version: String
    let bootImage: Data  // boot.img: 512 bytes, the template MBR
    let coreImage: Data  // core.img: GRUB, goes at sector 1
    let efiImage: URL  // ventoy.disk.img: 32 MiB FAT16 "VTOYEFI"

    static func load(directory: URL) throws -> VentoyAssets {
        func file(_ name: String) throws -> URL {
            let url = directory.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { throw AssetsError.missing(name) }
            return url
        }
        let versionText = try String(contentsOf: file("version"), encoding: .utf8).trimmingCharacters(
            in: .whitespacesAndNewlines)
        let boot = try Data(contentsOf: file("boot.img"))
        let core = try Data(contentsOf: file("core.img"))
        let efi = try file("ventoy.disk.img")

        guard !versionText.isEmpty else { throw AssetsError.invalid(L.assetsEmptyVersion.string) }
        do { try MBR.validateTemplate(boot) } catch { throw AssetsError.invalid(error.localizedDescription) }
        guard !core.isEmpty, core.count <= coreAreaSectors * Int(DiskLayout.sectorSize) else {
            throw AssetsError.invalid(L.assetsCoreTooBig.format(String(core.count)))
        }
        let efiSize = (try FileManager.default.attributesOfItem(atPath: efi.path)[.size] as? UInt64) ?? 0
        guard efiSize == efiImageSize else {
            throw AssetsError.invalid(L.assetsEFIWrongSize.format(String(efiSize), String(efiImageSize)))
        }
        let handle = try FileHandle(forReadingFrom: efi)
        defer { try? handle.close() }
        let head = try handle.read(upToCount: 512) ?? Data()
        guard isVentoyEFISector(head) else { throw AssetsError.invalid(L.assetsEFINoLabel.string) }
        return VentoyAssets(version: versionText, bootImage: boot, coreImage: core, efiImage: efi)
    }

    /// Sector 0 of a FAT partition labelled VTOYEFI, with the 55 AA signature.
    static func isVentoyEFISector(_ sector: Data) -> Bool {
        guard sector.count >= 512 else { return false }
        let base = sector.startIndex
        guard sector[base + 510] == 0x55, sector[base + 511] == 0xAA else { return false }
        return Array(sector[(base + 0x2B)..<(base + 0x2B + 11)]) == efiLabel
    }

    /// GRUB's core.img as it goes on the stick, and the sector where it starts.
    /// MBR: sectors 1…2047, followed by zeros. GPT: sectors 34…2047 (the first 2014 sectors of core.img), with the one
    /// byte that tells the first sector where the second starts changed from 2 to 35, as Ventoy's installer does.
    func coreArea(for style: PartitionStyle = .mbr) -> (data: Data, startLBA: UInt64) {
        switch style {
        case .mbr:
            var area = coreImage
            area.append(Data(count: Self.coreAreaSectors * Int(DiskLayout.sectorSize) - coreImage.count))
            return (area, 1)
        case .gpt:
            let sectors = Self.coreAreaSectors - 33  // 2014: from sector 34 to 2047
            var area = Data(coreImage.prefix(sectors * Int(DiskLayout.sectorSize)))
            area.append(Data(count: sectors * Int(DiskLayout.sectorSize) - area.count))
            area[Self.gptSecondSectorByte] = 0x23
            return (area, 34)
        }
    }

    /// Kept for the MBR layout: the area of sectors 1…2047.
    var coreArea: Data { coreArea(for: .mbr).data }

    /// Offset, in core.img, of the low byte of the sector where the second part of core.img is.
    static let gptSecondSectorByte = 500

    /// Sectors 2040…2047 hold data Ventoy keeps between updates: an update puts the old content back after GRUB.
    static let preservedSectors: ClosedRange<UInt64> = 2040...2047
}
