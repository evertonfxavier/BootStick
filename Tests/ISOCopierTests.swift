import CryptoKit
import Foundation

private func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

private func makeFile(_ dir: URL, _ name: String, _ data: Data) throws -> URL {
    let url = dir.appendingPathComponent(name)
    try data.write(to: url)
    return url
}

/// A small real exFAT volume (raw image, attached, erased by diskutil), like the data partition of a stick.
private func withExFATVolume(mebibytes: UInt64 = 24, _ body: (URL) throws -> Void) throws {
    let dir = try makeTempDir("bootstick-exfat")
    defer { try? FileManager.default.removeItem(at: dir) }
    let img = dir.appendingPathComponent("v.img")
    try DiskImage.createBlank(at: img, mebibytes: mebibytes)
    let id = try DiskImage.attach(img)
    defer { DiskImage.detach(id) }
    let r = try Shell.run(Shell.diskutil, ["eraseDisk", "ExFAT", "BSCOPY", "MBR", "/dev/\(id)"])
    guard r.status == 0, let mount = Installer.mountPoint(of: "\(id)s1") else {
        throw TestFailure(description: "could not make an exFAT volume: \(r.err)")
    }
    try body(URL(fileURLWithPath: mount))
}

private func leftovers(_ dir: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter {
        $0.hasSuffix(".bootstick-part") || $0.hasPrefix("._")
    }
}

func registerISOCopierTests() {
    test("copy: one file arrives identical, with its SHA-256, and no temporary file is left") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let dest = dir.appendingPathComponent("stick");
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let data = FATImage.blob("iso", 9 * 1024 * 1024 + 123)  // not a multiple of the 4 MiB chunk
        let src = try makeFile(dir, "debian.iso", data)
        let results = try ISOCopier().copy([src], toDirectory: dest)
        try expectEqual(
            results,
            [CopyItemResult(name: "debian.iso", bytes: UInt64(data.count), outcome: .copied(sha256: sha256(data)))])
        try expectEqual(try Data(contentsOf: dest.appendingPathComponent("debian.iso")), data)
        try expectEqual(try FileManager.default.contentsOfDirectory(atPath: dest.path), ["debian.iso"])
    }

    test("copy: several files, empty files and names with spaces and accents") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let dest = dir.appendingPathComponent("d");
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let a = try makeFile(dir, "Ubuntu 24.04 – edição.iso", FATImage.blob("a", 5000))
        let b = try makeFile(dir, "empty.img", Data())
        let c = try makeFile(dir, "win11.wim", FATImage.blob("c", 4_300_000))
        let results = try ISOCopier().copy([a, b, c], toDirectory: dest)
        try expectEqual(results.map(\.name), ["Ubuntu 24.04 – edição.iso", "empty.img", "win11.wim"])
        for src in [a, b, c] {
            try expectEqual(
                try Data(contentsOf: dest.appendingPathComponent(src.lastPathComponent)), try Data(contentsOf: src))
        }
        try expectEqual(results[1].outcome, .copied(sha256: sha256(Data())))
    }

    test("copy: a file that already exists is skipped, or replaced when asked, and the old copy survives a failure") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let dest = dir.appendingPathComponent("d");
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let existing = try makeFile(dest, "x.iso", Data("old".utf8))
        let src = try makeFile(dir, "x.iso", Data("new content".utf8))
        let skipped = try ISOCopier().copy([src], toDirectory: dest)
        try expectEqual(skipped.map(\.outcome), [.skippedExists])
        try expectEqual(try Data(contentsOf: existing), Data("old".utf8))

        var cancel = false
        let big = try makeFile(dir, "big.iso", Data(count: 9 << 20))
        try Data("old big".utf8).write(to: dest.appendingPathComponent("big.iso"))
        var calls = 0
        let copier = ISOCopier(
            options: CopyOptions(overwrite: true),
            isCancelled: {
                calls += 1; return calls > 2
            }, progress: { _, _, _, _, _, _ in cancel = true })
        try expectThrows({ _ = try copier.copy([big], toDirectory: dest) }) { ($0 as? CopyError) == .cancelled }
        try expect(cancel)
        try expectEqual(
            try Data(contentsOf: dest.appendingPathComponent("big.iso")), Data("old big".utf8),
            "a cancelled replace must keep the old file")
        try expectEqual(leftovers(dest), [])

        let replaced = try ISOCopier(options: CopyOptions(overwrite: true)).copy([src], toDirectory: dest)
        try expectEqual(replaced.map(\.name), ["x.iso"])
        try expectEqual(try Data(contentsOf: existing), Data("new content".utf8))
    }

    test("copy: cancelling mid-file leaves neither the file nor a temporary behind") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let dest = dir.appendingPathComponent("d");
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let src = try makeFile(dir, "big.iso", Data(count: 20 << 20))
        var polls = 0
        let copier = ISOCopier(isCancelled: {
            polls += 1; return polls > 3
        })
        try expectThrows({ _ = try copier.copy([src], toDirectory: dest) }) { ($0 as? CopyError) == .cancelled }
        try expectEqual(try FileManager.default.contentsOfDirectory(atPath: dest.path), [])
    }

    test("copy: refuses a missing folder, a folder as source, and a missing source — before copying anything") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let dest = dir.appendingPathComponent("d");
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let good = try makeFile(dir, "ok.iso", Data("x".utf8))
        try expectThrows({ _ = try ISOCopier().copy([good], toDirectory: dir.appendingPathComponent("nope")) }) {
            ($0 as? CopyError).map { if case .notADirectory = $0 { true } else { false } } ?? false
        }
        try expectThrows({ _ = try ISOCopier().copy([good], toDirectory: good) }) {
            ($0 as? CopyError).map { if case .notADirectory = $0 { true } else { false } } ?? false
        }
        for bad in [dir, dir.appendingPathComponent("ghost.iso")] {
            try expectThrows({ _ = try ISOCopier().copy([good, bad], toDirectory: dest) }) {
                ($0 as? CopyError).map { if case .notAFile = $0 { true } else { false } } ?? false
            }
        }
        try expectEqual(
            try FileManager.default.contentsOfDirectory(atPath: dest.path), [],
            "nothing may be copied when the list is bad")
    }

    test("copy: progress is monotonic and ends at 1, through both the copy and the read-back") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let dest = dir.appendingPathComponent("d");
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let a = try makeFile(dir, "a.iso", Data(count: 9 << 20))
        let b = try makeFile(dir, "b.iso", Data(count: 3 << 20))
        var seen: [(Int, Double, Double, ISOCopier.Phase)] = []
        _ = try ISOCopier(progress: { _, index, _, phase, fileFraction, overall in
            seen.append((index, fileFraction, overall, phase))
        })
        .copy([a, b], toDirectory: dest)
        try expect(zip(seen, seen.dropFirst()).allSatisfy { $0.2 <= $1.2 + 1e-9 }, "overall progress went backwards")
        try expect(abs(seen.last!.2 - 1) < 1e-9, "did not end at 1: \(seen.last!.2)")
        try expect(seen.contains { $0.3 == .verifying }, "the read-back was not reported")
        try expectEqual(Set(seen.map(\.0)), [1, 2])
        let unverified = try ISOCopier(
            options: CopyOptions(overwrite: true, verify: false),
            progress: { _, _, _, phase, _, _ in
                if phase == .verifying { seen.append((0, 0, 0, phase)) }
            }
        ).copy([a], toDirectory: dest)
        try expectEqual(unverified.count, 1)
        try expect(!seen.dropFirst(seen.count - 1).contains { $0.0 == 0 }, "verify:false must not read back")
    }

    test("copy: on a real exFAT volume it is identical, leaves no ._ files and the volume sees it") {
        try withExFATVolume { volume in
            let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
            let a = try makeFile(dir, "linux.iso", FATImage.blob("linux", 5 * 1024 * 1024 + 7))
            let b = try makeFile(dir, "tools.img", FATImage.blob("tools", 1_000_001))
            // like a file from the Internet: with extended attributes, which Finder would turn into ._ files
            _ = try Shell.run("/usr/bin/xattr", ["-w", "com.apple.quarantine", "0081;00000000;Safari;", a.path])
            let results = try ISOCopier().copy([a, b], toDirectory: volume)
            try expectEqual(results.count, 2)
            try expectEqual(try Data(contentsOf: volume.appendingPathComponent("linux.iso")), try Data(contentsOf: a))
            try expectEqual(try Data(contentsOf: volume.appendingPathComponent("tools.img")), try Data(contentsOf: b))
            try expectEqual(leftovers(volume), [], "temporary or ._ files on the stick")
            let listed = try FileManager.default.contentsOfDirectory(atPath: volume.path).filter { !$0.hasPrefix(".") }
                .sorted()
            try expectEqual(listed, ["linux.iso", "tools.img"])
        }
    }

    test("copy: not enough space is refused up front, also when replacing a file") {
        try withExFATVolume(mebibytes: 24) { volume in
            let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
            let huge = try makeFile(dir, "huge.iso", Data(count: 40 << 20))
            try expectThrows({ _ = try ISOCopier().copy([huge], toDirectory: volume) }) {
                ($0 as? CopyError).map { if case .notEnoughSpace = $0 { true } else { false } } ?? false
            }
            try expectEqual(
                try FileManager.default.contentsOfDirectory(atPath: volume.path).filter { !$0.hasPrefix(".") }, [])
            // 15 MiB fits in 24, but not twice
            let mid = try makeFile(dir, "mid.iso", Data(count: 15 << 20))
            _ = try ISOCopier().copy([mid], toDirectory: volume)
            let other = try makeFile(dir, "other.iso", Data(count: 15 << 20))
            try expectThrows({ _ = try ISOCopier().copy([other], toDirectory: volume) }) {
                ($0 as? CopyError).map { if case .notEnoughSpace = $0 { true } else { false } } ?? false
            }
            // replacing mid.iso needs its full size free next to the old copy (it is swapped in at the end): refused up
            // front, and the old file is untouched
            try expectThrows({
                _ = try ISOCopier(options: CopyOptions(overwrite: true)).copy([mid], toDirectory: volume)
            }) {
                ($0 as? CopyError).map { if case .notEnoughSpace = $0 { true } else { false } } ?? false
            }
            try expectEqual(try Data(contentsOf: volume.appendingPathComponent("mid.iso")), try Data(contentsOf: mid))
        }
    }

    test("copy: image types are the ones Ventoy lists") {
        for name in ["a.iso", "A.ISO", "w.wim", "d.img", "v.vhd", "v.vhdx", "b.efi", "x.vtoy"] {
            try expect(ISOCopier.isImage(URL(fileURLWithPath: "/x/\(name)")), name)
        }
        for name in ["a.txt", "a.zip", "iso", "a.iso.part", "a.dmg"] {
            try expect(!ISOCopier.isImage(URL(fileURLWithPath: "/x/\(name)")), name)
        }
    }

    test("cli: copy — usage errors, a real copy, and the skip/overwrite flags") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let dest = dir.appendingPathComponent("d");
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let src = try makeFile(dir, "a.iso", Data("v1".utf8))
        try expectEqual(CLI.run(["bootstick", "copy", src.path]), 64, "no --to")
        try expectEqual(CLI.run(["bootstick", "copy", "--to", dest.path]), 64, "no files")
        try expectEqual(CLI.run(["bootstick", "copy", src.path, "--to", dest.path]), 0)
        try expectEqual(try Data(contentsOf: dest.appendingPathComponent("a.iso")), Data("v1".utf8))
        try Data("v2".utf8).write(to: src)
        try expectEqual(CLI.run(["bootstick", "copy", src.path, "--to", dest.path]), 0)
        try expectEqual(
            try Data(contentsOf: dest.appendingPathComponent("a.iso")), Data("v1".utf8), "skipped without --overwrite")
        try expectEqual(CLI.run(["bootstick", "copy", src.path, "--to", dest.path, "--overwrite", "--no-verify"]), 0)
        try expectEqual(try Data(contentsOf: dest.appendingPathComponent("a.iso")), Data("v2".utf8))
        try expectEqual(
            CLI.run(["bootstick", "copy", src.path, "--to", dir.appendingPathComponent("missing").path]), 1)
    }
}
