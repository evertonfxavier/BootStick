import Foundation

private func usbInfo(_ overrides: [String: Any] = [:]) -> [String: Any] {
    var d: [String: Any] = [
        "Internal": false, "Removable": true, "RemovableMedia": true, "RemovableMediaOrExternalDevice": true,
        "BusProtocol": "USB", "MediaName": "Mass-Storage", "TotalSize": NSNumber(value: 31_457_280_000 as UInt64),
        "Size": NSNumber(value: 31_457_280_000 as UInt64), "DeviceBlockSize": 512, "VirtualOrPhysical": "Physical",
        "WholeDisk": true, "SystemImage": false,
    ]
    for (k, v) in overrides { d[k] = v }
    return d
}

private let listPlist: [String: Any] = [
    "WholeDisks": ["disk4"],
    "AllDisksAndPartitions": [
        [
            "DeviceIdentifier": "disk3",
            "Partitions": [["DeviceIdentifier": "disk3s1", "Content": "Apple_APFS", "Size": 1000]],
        ],
        [
            "DeviceIdentifier": "disk4",
            "Partitions": [
                [
                    "DeviceIdentifier": "disk4s1", "VolumeName": "Ventoy", "Content": "Windows_NTFS",
                    "Size": NSNumber(value: 31_422_676_992 as UInt64), "MountPoint": "/Volumes/Ventoy",
                ],
                ["DeviceIdentifier": "disk4s2", "Content": "0xEF", "Size": 33_554_432],
            ],
        ],
    ],
]

func registerDiskAndCLITests() {
    test("raw open: 'not permitted' as root points at the privacy setting, as a user at the administrator rights") {
        let asRoot = RawIOError.openMessage(path: "/dev/rdisk4", code: EPERM, isRoot: true)
        try expect(asRoot.contains("/dev/rdisk4") && asRoot.contains(L.privacyPaneName.string), asRoot)
        try expect(!asRoot.contains(L.rawNeedsAdmin.string), "root does not need to be told to be administrator")
        let asUser = RawIOError.openMessage(path: "/dev/rdisk4", code: EPERM, isRoot: false)
        try expect(asUser.contains(L.rawNeedsAdmin.string) && !asUser.contains(L.privacyPaneName.string), asUser)
        let busy = RawIOError.openMessage(path: "/dev/rdisk4", code: EBUSY, isRoot: true)
        try expect(!busy.contains(L.privacyPaneName.string) && !busy.contains(L.rawNeedsAdmin.string), busy)
    }

    test("disk: the identifier accepts only a whole disk (disk4), no partition, path or injection") {
        for ok in ["disk0", "disk4", "disk12"] { try expect(DiskUtil.isValidWholeDiskID(ok), ok) }
        for bad in ["disk4s1", "disk", "disk4 ", "disk4;rm", "/dev/disk4", "Disk4", "", "disk-1", "disk4\n"] {
            try expect(!DiskUtil.isValidWholeDiskID(bad), "accepted \(bad.debugDescription)")
        }
    }

    test("disk: parsing diskutil info + volumes") {
        let vols = DiskUtil.parseVolumes(listPlist: listPlist, diskID: "disk4")
        try expectEqual(vols.map(\.id), ["disk4s1", "disk4s2"])
        try expectEqual(vols[0].mountPoint, "/Volumes/Ventoy")
        try expect(vols[1].mountPoint == nil)
        let d = DiskUtil.parseInfo(id: "disk4", info: usbInfo(), volumes: vols)
        try expectEqual(d.sizeBytes, 31_457_280_000)
        try expectEqual(d.sectors, 61_440_000)
        try expectEqual(d.bus, "USB")
        try expectEqual(d.rawNode, "/dev/rdisk4")
        try expect(d.hasData, "has a volume with data")
        try expect(DiskUtil.parseVolumes(listPlist: listPlist, diskID: "disk9").isEmpty)
    }

    test("safety: a normal USB drive passes") {
        try DiskSafety.check(DiskUtil.parseInfo(id: "disk4", info: usbInfo(), volumes: []))
    }

    test("safety: refuses internal, system, virtual, non-external, partition, 4Kn and zero size") {
        func refuses(_ why: String, _ o: [String: Any], vols: [VolumeInfo] = [], id: String = "disk4") throws {
            let d = DiskUtil.parseInfo(id: id, info: usbInfo(o), volumes: vols)
            try expectThrows({ try DiskSafety.check(d) }) {
                ($0 as? DiskError).map { if case .unsafe = $0 { true } else { false } } ?? false
            }
        }
        try refuses("internal", ["Internal": true])
        try refuses("system image", ["SystemImage": true])
        try refuses("virtual", ["VirtualOrPhysical": "Virtual"])
        try refuses(
            "not external", ["Removable": false, "RemovableMedia": false, "RemovableMediaOrExternalDevice": false])
        try refuses("not a whole disk", ["WholeDisk": false])
        try refuses("partition id", [:], id: "disk4s1")
        try refuses("4Kn", ["DeviceBlockSize": 4096])
        try refuses("no size", ["TotalSize": 0, "Size": 0])
        try refuses(
            "root volume", [:],
            vols: [VolumeInfo(id: "disk4s1", name: "Macintosh HD", content: "APFS", sizeBytes: 1, mountPoint: "/")])
        try refuses(
            "system data volume", [:],
            vols: [
                VolumeInfo(
                    id: "disk4s1", name: "Data", content: "APFS", sizeBytes: 1, mountPoint: "/System/Volumes/Data")
            ])
    }

    test("confirmation: a different or missing size blocks; an equal one allows; reading needs none") {
        let d = DiskUtil.parseInfo(id: "disk4", info: usbInfo(), volumes: [])
        try DiskSafety.checkConfirmation(info: d, confirmSizeBytes: 31_457_280_000, required: true)
        try DiskSafety.checkConfirmation(info: d, confirmSizeBytes: nil, required: false)
        try expectThrows({ try DiskSafety.checkConfirmation(info: d, confirmSizeBytes: nil, required: true) }) {
            ($0 as? DiskError).map { if case .confirmationRequired = $0 { true } else { false } } ?? false
        }
        try expectThrows({ try DiskSafety.checkConfirmation(info: d, confirmSizeBytes: 64_000_000_000, required: true) }
        ) { ($0 as? DiskError).map { if case .sizeMismatch = $0 { true } else { false } } ?? false }
    }

    test("version: the project VERSION and CLI.version are the same") {
        // runs from the project root (scripts/test.sh does the cd); elsewhere there is nothing to compare
        guard let v = try? String(contentsOfFile: "VERSION", encoding: .utf8) else { return }
        try expectEqual(v.trimmingCharacters(in: .whitespacesAndNewlines), CLI.version)
    }

    test("cli: target — disk4, /dev/disk4, /dev/rdisk4 are disks; diskNsM is an error; the rest is a file") {
        try expectEqual(try CLI.parseTarget("disk4"), .disk("disk4"))
        try expectEqual(try CLI.parseTarget("/dev/disk4"), .disk("disk4"))
        try expectEqual(try CLI.parseTarget("/dev/rdisk4"), .disk("disk4"))
        try expectThrows({ _ = try CLI.parseTarget("disk4s1") })
        try expectThrows({ _ = try CLI.parseTarget("/dev/disk4s2") })
        try expectEqual(try CLI.parseTarget("/tmp/x.img"), .image(URL(fileURLWithPath: "/tmp/x.img")))
    }

    test("cli: options — values, positionals and errors") {
        let o = try CLI.Options.parse(["disk4", "--label", "MINE", "--reserve", "512", "--confirm-size", "123"])
        try expectEqual(o.positional, ["disk4"])
        try expectEqual(o.value("label"), "MINE")
        try expectEqual(o.value("reserve"), "512")
        try expectThrows({ _ = try CLI.Options.parse(["--nope", "1"]) })
        try expectThrows({ _ = try CLI.Options.parse(["disk4", "--label"]) })
    }

    test("cli: no command → 64; unknown command → 64; help and version → 0") {
        try expectEqual(CLI.run(["bootstick"]), 64)
        try expectEqual(CLI.run(["bootstick", "xyz"]), 64)
        try expectEqual(CLI.run(["bootstick", "help"]), 0)
        try expectEqual(CLI.run(["bootstick", "version"]), 0)
        try expectEqual(CLI.run(["bootstick", "install"]), 64)
    }

    test("cli: JSON progress, one line per event, with an error and a final one") {
        let dir = try makeTempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("p.jsonl")
        let sink = CLI.ProgressSink(file: f.path)
        sink.emit(phase: .writingEFI, fraction: 0.25, message: "halfway")
        sink.finish(extra: ["mountPoint": "/Volumes/X"])
        sink.fail("broke")
        let lines = try String(contentsOf: f, encoding: .utf8).split(separator: "\n")
        try expectEqual(lines.count, 3)
        let objs = try lines.map { try JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any] }
        try expectEqual(objs[0]["phase"] as? String, "writingEFI")
        try expectEqual(objs[1]["mountPoint"] as? String, "/Volumes/X")
        try expectEqual(objs[2]["message"] as? String, "broke")
    }

    // --- Elevation ---

    test("admin: shell quoting — arguments arrive intact (a real test with /bin/sh)") {
        let args = ["a b", "it's", "$HOME", "`id`", "\"q\"", "back\\slash", "; echo PWNED", "ç ã"]
        let line = Elevation.shellCommand(["/usr/bin/printf", "%s\n"] + args)
        let r = try Shell.run("/bin/sh", ["-c", line])
        try expectEqual(r.text, args.joined(separator: "\n") + "\n")
        try expect(!r.text.contains("PWNED\nPWNED"))
    }

    test("admin: the AppleScript literal escapes backslash and quotes; the script asks for privileges") {
        try expectEqual(Elevation.appleScriptLiteral(#"a"b\c"#), #""a\"b\\c""#)
        let s = Elevation.appleScript(for: ["/x/y z", "it's"])
        try expect(s.hasPrefix("do shell script \"") && s.hasSuffix("\" with administrator privileges"), s)
        try expect(s.contains("2>&1"))
    }

    test("admin: interprets osascript's error (cancelled, exit code, generic)") {
        let cancel = Elevation.interpretFailure(status: 1, stderr: "0:123: execution error: User canceled. (-128)\n")
        try expect(cancel.cancelled)
        let failed = Elevation.interpretFailure(status: 1, stderr: "execution error: Error: disk refused (77)")
        try expect(!failed.cancelled)
        try expectEqual(failed.status, 77)
        let odd = Elevation.interpretFailure(status: 1, stderr: "something with no code")
        try expectEqual(odd.status, 1)
    }
}
