import Foundation

enum TestAssets {
    /// A Ventoy package for tests: boot.img and core.img from the synthetic fixture, and an EFI partition that is a real
    /// FAT16 volume with the given version and the Secure Boot files, so version and Secure Boot logic can be exercised.
    static func make(in dir: URL, version: String = "9.9.9", secureBoot: Bool = true) throws -> VentoyAssets {
        let tarball = try Fixture.writeTarball(into: dir)
        let base = try PackageStore.prepare(
            tarball: tarball, expectedSHA256: nil, cacheRoot: dir.appendingPathComponent("cache-\(UUID().uuidString)"))
        let out = dir.appendingPathComponent("assets-\(version)-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: base.efiImage.deletingLastPathComponent(), to: out)
        try VentoyEFIFixture.image(version: version, secureBoot: secureBoot).write(
            to: out.appendingPathComponent("ventoy.disk.img"))
        try version.write(to: out.appendingPathComponent("version"), atomically: true, encoding: .utf8)
        return try VentoyAssets.load(directory: out)
    }
}
