import Foundation

struct VolumeInfo: Equatable {
    var id: String
    var name: String
    var content: String
    var sizeBytes: UInt64
    var mountPoint: String?
}

struct DiskInfo: Identifiable, Equatable {
    var id: String  // "disk4"
    var mediaName: String
    var sizeBytes: UInt64
    var blockSize: Int
    var bus: String
    var isInternal: Bool
    var isRemovable: Bool
    var isExternal: Bool  // RemovableMediaOrExternalDevice
    var isWhole: Bool
    var isVirtual: Bool
    var isSystemImage: Bool
    var volumes: [VolumeInfo]

    var node: String { "/dev/\(id)" }
    var rawNode: String { "/dev/r\(id)" }
    var sectors: UInt64 { sizeBytes / UInt64(max(blockSize, 1)) }
    var sizeText: String { ByteFormat.string(sizeBytes) }
    var title: String { mediaName.isEmpty ? id : mediaName }
    var hasData: Bool { volumes.contains { !$0.content.isEmpty && $0.content != "EFI" } }
}

enum DiskError: LocalizedError {
    case invalidIdentifier(String)
    case diskutil(String)
    case unsafe(String)
    case sizeMismatch(expected: UInt64, actual: UInt64)
    case confirmationRequired

    var errorDescription: String? {
        switch self {
        case .invalidIdentifier(let id): return L.diskInvalidID.format(id)
        case .diskutil(let msg): return L.diskutilFailed.format(msg)
        case .unsafe(let why): return L.diskUnsafe.format(why)
        case .sizeMismatch(let e, let a): return L.diskSizeMismatch.format(String(e), String(a))
        case .confirmationRequired: return L.diskConfirmationRequired.string
        }
    }
}

enum DiskUtil {
    static func isValidWholeDiskID(_ id: String) -> Bool {
        id.range(of: #"^disk[0-9]+$"#, options: .regularExpression) != nil
    }

    // MARK: - Parsing (pure, tested)

    static func parseInfo(id: String, info: [String: Any], volumes: [VolumeInfo]) -> DiskInfo {
        func bool(_ k: String) -> Bool { info[k] as? Bool ?? false }
        func uint(_ k: String) -> UInt64 {
            if let n = info[k] as? NSNumber { return n.uint64Value }
            return 0
        }
        let size = max(uint("TotalSize"), uint("Size"))
        return DiskInfo(
            id: id,
            mediaName: (info["MediaName"] as? String) ?? "",
            sizeBytes: size,
            blockSize: Int(uint("DeviceBlockSize")),
            bus: (info["BusProtocol"] as? String) ?? "",
            isInternal: bool("Internal"),
            isRemovable: bool("Removable") || bool("RemovableMedia"),
            isExternal: bool("RemovableMediaOrExternalDevice"),
            isWhole: bool("WholeDisk"),
            isVirtual: (info["VirtualOrPhysical"] as? String) == "Virtual",
            isSystemImage: bool("SystemImage"),
            volumes: volumes
        )
    }

    /// The partitions of a disk, from `diskutil list -plist <disk>`.
    static func parseVolumes(listPlist: [String: Any], diskID: String) -> [VolumeInfo] {
        let all = listPlist["AllDisksAndPartitions"] as? [[String: Any]] ?? []
        guard let disk = all.first(where: { ($0["DeviceIdentifier"] as? String) == diskID }) else { return [] }
        let parts = disk["Partitions"] as? [[String: Any]] ?? []
        return parts.map {
            VolumeInfo(
                id: $0["DeviceIdentifier"] as? String ?? "",
                name: $0["VolumeName"] as? String ?? "",
                content: $0["Content"] as? String ?? "",
                sizeBytes: ($0["Size"] as? NSNumber)?.uint64Value ?? 0,
                mountPoint: $0["MountPoint"] as? String
            )
        }
    }

    // MARK: - diskutil

    private static func plist(_ args: [String]) throws -> [String: Any] {
        let r = try Shell.run(Shell.diskutil, args)
        guard r.status == 0 else { throw DiskError.diskutil(r.err.trimmingCharacters(in: .whitespacesAndNewlines)) }
        guard let obj = try PropertyListSerialization.propertyList(from: r.out, format: nil) as? [String: Any] else {
            throw DiskError.diskutil(L.diskutilUnexpectedPlist.string)
        }
        return obj
    }

    static func info(id: String) throws -> DiskInfo {
        guard isValidWholeDiskID(id) else { throw DiskError.invalidIdentifier(id) }
        let info = try plist(["info", "-plist", id])
        let list = (try? plist(["list", "-plist", id])) ?? [:]
        return parseInfo(id: id, info: info, volumes: parseVolumes(listPlist: list, diskID: id))
    }

    /// Physical external disks (candidates to become a Ventoy drive).
    static func listExternal() throws -> [DiskInfo] {
        let list = try plist(["list", "-plist", "external", "physical"])
        let ids = (list["WholeDisks"] as? [String]) ?? []
        return try ids.filter(isValidWholeDiskID).map { id in
            let info = try plist(["info", "-plist", id])
            return parseInfo(id: id, info: info, volumes: parseVolumes(listPlist: list, diskID: id))
        }
    }

    static func unmountAll(id: String) throws {
        guard isValidWholeDiskID(id) else { throw DiskError.invalidIdentifier(id) }
        let r = try Shell.run(Shell.diskutil, ["unmountDisk", "force", "/dev/\(id)"])
        guard r.status == 0 else {
            throw DiskError.diskutil((r.err.isEmpty ? r.text : r.err).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

/// Guards that apply to any write to a real disk.
enum DiskSafety {
    /// The person saw a size on screen; write only if the disk still has exactly that size.
    static func checkConfirmation(info: DiskInfo, confirmSizeBytes: UInt64?, required: Bool) throws {
        guard required else { return }
        guard let confirm = confirmSizeBytes else { throw DiskError.confirmationRequired }
        guard confirm == info.sizeBytes else { throw DiskError.sizeMismatch(expected: confirm, actual: info.sizeBytes) }
    }

    static func check(_ d: DiskInfo) throws {
        guard DiskUtil.isValidWholeDiskID(d.id), d.isWhole else {
            throw DiskError.unsafe(L.unsafeNotWhole.format(d.id))
        }
        if d.isInternal { throw DiskError.unsafe(L.unsafeInternal.format(d.id)) }
        if d.isSystemImage { throw DiskError.unsafe(L.unsafeSystemImage.format(d.id)) }
        if !d.isExternal && !d.isRemovable { throw DiskError.unsafe(L.unsafeNotExternal.format(d.id)) }
        if d.isVirtual { throw DiskError.unsafe(L.unsafeVirtual.format(d.id)) }
        if d.volumes.contains(where: { $0.mountPoint == "/" || ($0.mountPoint ?? "").hasPrefix("/System/") }) {
            throw DiskError.unsafe(L.unsafeSystemVolume.format(d.id))
        }
        guard d.blockSize == 512 else {
            throw DiskError.unsafe(L.unsafeBlockSize.format(String(d.blockSize)))
        }
        guard d.sizeBytes > 0 else { throw DiskError.unsafe(L.unsafeUnknownSize.string) }
    }
}
