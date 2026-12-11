import Foundation

enum LayoutError: LocalizedError, Equatable {
    case tooSmall(minBytes: UInt64)
    case tooLargeForMBR
    case reserveTooLarge

    var errorDescription: String? {
        switch self {
        case .tooSmall(let min):
            return L.layoutTooSmall.format(ByteFormat.string(min))
        case .tooLargeForMBR:
            return L.layoutTooLargeForMBR.string
        case .reserveTooLarge:
            return L.layoutReserveTooLarge.string
        }
    }
}

enum PartitionStyle: String, Equatable, CaseIterable {
    case mbr, gpt
}

/// Geometry of a Ventoy-format drive (512-byte sectors), in either partition style:
///
///     MBR                                            GPT
///     sector 0      MBR: boot code + table           sector 0      protective MBR: boot code + one 0xEE entry
///     sectors 1…    GRUB's core.img (to 2047)        sectors 1…33  GPT header and 128 entries
///                                                    sectors 34…   GRUB's core.img (to 2047)
///     sector 2048…  partition 1: data (exFAT), where the ISOs live
///     …             partition 2: EFI "VTOYEFI", 32 MiB, FAT16
///     …             reserved space (optional, never touched)
///                                                    last 33       the backup GPT
struct DiskLayout: Equatable {
    static let sectorSize: UInt64 = 512
    static let efiSectors: UInt64 = 65_536  // 32 MiB
    static let dataStart: UInt64 = 2_048  // 1 MiB
    static let minDataSectors: UInt64 = 131_072  // 64 MiB
    static let maxMBRSectors: UInt64 = 0xFFFF_FFFF  // the MBR's 32-bit limit
    static let gptBackupSectors: UInt64 = 33  // the backup table (32 sectors) and its header

    let style: PartitionStyle
    let totalSectors: UInt64
    let dataSectors: UInt64
    let efiStart: UInt64
    /// Free sectors after the EFI partition (the requested reserve, alignment slack, and for GPT the backup table).
    let reserveSectors: UInt64

    var dataBytes: UInt64 { dataSectors * Self.sectorSize }
    var efiEnd: UInt64 { efiStart + Self.efiSectors }

    static func minTotalBytes(_ style: PartitionStyle = .mbr) -> UInt64 {
        (dataStart + efiSectors + minDataSectors + (style == .gpt ? gptBackupSectors + 1 : 0)) * sectorSize
    }

    init(totalSectors: UInt64, reserveMiB: UInt64 = 0, style: PartitionStyle = .mbr) throws {
        if style == .mbr { guard totalSectors <= Self.maxMBRSectors else { throw LayoutError.tooLargeForMBR } }
        let backup = style == .gpt ? Self.gptBackupSectors : 0
        guard totalSectors >= Self.minTotalBytes(style) / Self.sectorSize else {
            throw LayoutError.tooSmall(minBytes: Self.minTotalBytes(style))
        }
        let (reserve, overflow) = reserveMiB.multipliedReportingOverflow(by: 2_048)
        guard !overflow, reserve <= totalSectors else { throw LayoutError.reserveTooLarge }
        let available = totalSectors - Self.dataStart - Self.efiSectors - backup
        guard reserve <= available, available - reserve >= Self.minDataSectors else {
            throw LayoutError.reserveTooLarge
        }
        var start = totalSectors - reserve - backup - Self.efiSectors
        start -= start % 8  // 4 KiB aligned
        self.style = style
        self.totalSectors = totalSectors
        self.efiStart = start
        self.dataSectors = start - Self.dataStart
        self.reserveSectors = totalSectors - start - Self.efiSectors
    }
}

enum ByteFormat {
    static func string(_ bytes: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var i = 0
        while value >= 1000, i < units.count - 1 { value /= 1000; i += 1 }
        return i == 0 ? "\(bytes) B" : String(format: "%.1f %@", value, units[i])
    }
}
