// Opens the real window with sample data and saves it as a PNG (scripts/make-screenshot.sh compiles and runs this).
// Not part of the app or the tests. Usage: screenshot <output.png>
import AppKit
import SwiftUI

/// A window that always draws as the active one, so the capture does not depend on which app has the focus.
final class ActiveWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
func run() {
    guard CommandLine.arguments.count > 1 else { fatalError("usage: screenshot <output.png>") }
    let output = CommandLine.arguments[1]
    guard let assets = PackageStore.newestCached() else {
        fatalError("no Ventoy package in the cache: run `bootstick fetch` first")
    }

    let model = AppModel()
    model.disks = [
        DiskInfo(
            id: "disk4", mediaName: "SanDisk Cruzer", sizeBytes: 32_000_000_000, blockSize: 512, bus: "USB",
            isInternal: false, isRemovable: true, isExternal: true, isWhole: true, isVirtual: false,
            isSystemImage: false,
            volumes: [
                VolumeInfo(
                    id: "disk4s1", name: "UNTITLED", content: "Windows_NTFS", sizeBytes: 31_900_000_000, mountPoint: nil
                )
            ]),
        DiskInfo(
            id: "disk6", mediaName: "Kingston DataTraveler", sizeBytes: 64_000_000_000, blockSize: 512, bus: "USB",
            isInternal: false, isRemovable: true, isExternal: true, isWhole: true, isVirtual: false,
            isSystemImage: false, volumes: []),
    ]
    model.selectedID = "disk4"
    model.ventoy = .ready(assets, offline: false)
    // optional third argument: the mode to show (install, update, copy, settings)
    if CommandLine.arguments.count > 2, let mode = AppModel.Mode(rawValue: CommandLine.arguments[2]) {
        model.mode = mode
        if mode == .update {
            model.stick = .known(
                StickInfo(
                    style: .mbr, totalSectors: 62_500_000, dataStart: 2048, efiStart: 62_434_464, version: "1.1.17",
                    secureBoot: true, hasDiskUUID: false))
        }
        if mode == .copy {
            model.disks[0].volumes[0].mountPoint = "/tmp"
            model.isoFiles = ["Ubuntu-24.04.iso", "Win11_24H2_x64.iso", "notes.txt"].map {
                URL(fileURLWithPath: "/tmp/\($0)")
            }
        }
        if mode == .settings { model.disks[0].volumes[0].mountPoint = "/tmp" }
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let window = ActiveWindow(
        contentRect: NSRect(x: 200, y: 200, width: 600, height: 840), styleMask: [.titled, .closable],
        backing: .buffered, defer: false)
    window.title = "BootStick"
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = NSHostingView(
        rootView: ContentView().environmentObject(model).environment(\.controlActiveState, .key))
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)

    // The window polls the real disks every 3 s and would replace the sample ones: capture before that.
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-l", String(window.windowNumber), output]
        try? task.run()
        task.waitUntilExit()
        exit(task.terminationStatus)
    }
    app.run()
}

MainActor.assumeIsolated { run() }
