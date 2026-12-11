import Foundation

/// What a Ventoy EFI partition (the FAT16 "VTOYEFI") says about the stick, and the one change a stick can have
/// there: Secure Boot support on or off.
///
/// Ventoy keeps its version as `VENTOY_VERSION="…"` in `/grub/grub.cfg`. With Secure Boot support on, `BOOTX64.EFI`
/// is a signed shim that loads the real GRUB, kept as `grubx64_real.efi`; with it off, the real GRUB *is*
/// `BOOTX64.EFI` and the shim, its key manager and the key to enroll are gone.
enum VentoyEFI {
    struct Info: Equatable {
        var version: String?
        var secureBoot: Bool
    }

    static let realGrub64 = "/EFI/BOOT/grubx64_real.efi"

    static func info(_ store: BlockStore) throws -> Info {
        let volume = try FAT16Volume(store: store)
        return Info(version: try version(in: volume), secureBoot: volume.exists(realGrub64))
    }

    static func version(in volume: FAT16Volume) throws -> String? {
        guard volume.exists("/grub/grub.cfg") else { return nil }
        let text = String(decoding: try volume.readFile("/grub/grub.cfg"), as: UTF8.self)
        guard let found = text.range(of: "VENTOY_VERSION=") else { return nil }
        let rest = text[found.upperBound...].drop { $0 == "\"" }
        let value = rest.prefix { $0 != "\"" && $0 != "\n" && $0 != "\r" }
        return value.isEmpty ? nil : String(value)
    }

    /// Turns Secure Boot support off in place: the real GRUB takes the place of the shim, for 64-bit and 32-bit
    /// firmware. A partition that already has it off is left alone.
    static func disableSecureBoot(_ store: BlockStore) throws {
        let volume = try FAT16Volume(store: store)
        for arch in [
            (
                boot: "/EFI/BOOT/BOOTX64.EFI", real: realGrub64,
                remove: [
                    "/EFI/BOOT/grubx64.efi", "/EFI/BOOT/MokManager.efi", "/EFI/BOOT/mmx64.efi",
                    "/ENROLL_THIS_KEY_IN_MOKMANAGER.cer",
                ]
            ),
            (
                boot: "/EFI/BOOT/BOOTIA32.EFI", real: "/EFI/BOOT/grubia32_real.efi",
                remove: ["/EFI/BOOT/grubia32.efi", "/EFI/BOOT/mmia32.efi"]
            ),
        ] {
            guard volume.exists(arch.real) else { continue }
            try volume.delete(arch.boot)
            for path in arch.remove { try volume.delete(path) }
            try volume.rename(arch.real, toShortName: URL(fileURLWithPath: arch.boot).lastPathComponent)
        }
    }

    /// A copy of the EFI image with Secure Boot support off, in `directory`. The original is never touched.
    static func imageWithoutSecureBoot(from image: URL, in directory: URL) throws -> URL {
        let copy = directory.appendingPathComponent("ventoy.disk.nosecureboot.img")
        try? FileManager.default.removeItem(at: copy)
        try FileManager.default.copyItem(at: image, to: copy)
        let io = try RawIO(path: copy.path, writable: true)
        defer { io.close() }
        try disableSecureBoot(io)
        io.sync()
        return copy
    }
}
