import CryptoKit
import Foundation

enum PackageError: LocalizedError {
    case network(String)
    case noAsset
    case noChecksum
    case checksumMismatch(expected: String, actual: String)
    case extractFailed(String)
    case unrecognizedName(String)

    var errorDescription: String? {
        switch self {
        case .network(let why): return L.packageNetwork.format(why)
        case .noAsset: return L.packageNoAsset.string
        case .noChecksum: return L.packageNoChecksum.string
        case .checksumMismatch(let e, let a):
            return L.packageChecksumMismatch.format(String(e.prefix(12)), String(a.prefix(12)))
        case .extractFailed(let why): return L.packageExtractFailed.format(why)
        case .unrecognizedName(let n): return L.packageUnrecognizedName.format(n)
        }
    }
}

struct ReleaseInfo: Equatable {
    var tag: String
    var version: String
    var tarballName: String
    var tarballURL: URL
    var sha256: String
}

enum PackageStore {
    static let session = URLSession(configuration: .ephemeral)
    static let releasesAPI = URL(string: "https://api.github.com/repos/ventoy/Ventoy/releases/latest")!

    static func defaultCacheRoot() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("BootStick", isDirectory: true)
    }

    // MARK: - Parsing (pure, tested)

    /// "d86ff…  ventoy-1.1.18-linux.tar.gz" → the hash of the requested file.
    static func parseChecksum(_ text: String, file: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2 else { continue }
            let name = parts[parts.count - 1].trimmingCharacters(in: CharacterSet(charactersIn: "*"))
            let hash = parts[0].lowercased()
            if name == file, hash.count == 64, hash.allSatisfy(\.isHexDigit) { return hash }
        }
        return nil
    }

    static func versionFromName(_ name: String) -> String? {
        let prefix = "ventoy-", suffix = "-linux.tar.gz"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return nil }
        let v = String(name.dropFirst(prefix.count).dropLast(suffix.count))
        let ok = !v.isEmpty && v.allSatisfy { $0.isNumber || $0 == "." || $0.isLetter || $0 == "-" }
        return ok ? v : nil
    }

    /// Reads the JSON of GitHub's releases API. `checksumText` is the content of sha256.txt (if downloaded).
    static func parseRelease(json: Data, checksumText: String?) throws -> (info: ReleaseInfo, checksumURL: URL?) {
        guard let root = try JSONSerialization.jsonObject(with: json) as? [String: Any],
            let tag = root["tag_name"] as? String,
            let assets = root["assets"] as? [[String: Any]]
        else {
            throw PackageError.network(L.packageUnexpectedResponse.string)
        }
        guard let tar = assets.first(where: { ($0["name"] as? String)?.hasSuffix("-linux.tar.gz") == true }),
            let name = tar["name"] as? String,
            let urlString = tar["browser_download_url"] as? String,
            let url = URL(string: urlString),
            url.scheme == "https",
            let version = versionFromName(name)
        else { throw PackageError.noAsset }
        let checksumURL =
            assets
            .first(where: { ($0["name"] as? String) == "sha256.txt" })
            .flatMap { $0["browser_download_url"] as? String }
            .flatMap(URL.init(string:))

        var hash: String?
        if let text = checksumText { hash = parseChecksum(text, file: name) }
        if hash == nil, let digest = tar["digest"] as? String, digest.hasPrefix("sha256:") {
            hash = String(digest.dropFirst(7)).lowercased()
        }
        guard let sha = hash else {
            // No hash yet: the caller downloads sha256.txt and calls again.
            return (
                ReleaseInfo(tag: tag, version: version, tarballName: name, tarballURL: url, sha256: ""), checksumURL
            )
        }
        return (ReleaseInfo(tag: tag, version: version, tarballName: name, tarballURL: url, sha256: sha), checksumURL)
    }

    // MARK: - Network

    static func latestRelease() async throws -> ReleaseInfo {
        var request = URLRequest(url: releasesAPI, timeoutInterval: 20)
        request.setValue("BootStick", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let json = try await fetch(request)
        var parsed = try parseRelease(json: json, checksumText: nil)
        if parsed.info.sha256.isEmpty, let url = parsed.checksumURL {
            var req = URLRequest(url: url, timeoutInterval: 20)
            req.setValue("BootStick", forHTTPHeaderField: "User-Agent")
            let text = String(decoding: try await fetch(req), as: UTF8.self)
            parsed = try parseRelease(json: json, checksumText: text)
        }
        guard !parsed.info.sha256.isEmpty else { throw PackageError.noChecksum }
        return parsed.info
    }

    private static func fetch(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw PackageError.network("HTTP \(http.statusCode)")
            }
            return data
        } catch let e as PackageError {
            throw e
        } catch {
            throw PackageError.network(error.localizedDescription)
        }
    }

    /// Downloads (if needed), checks the official SHA-256, extracts and decompresses. The result lands in cacheRoot/<version>/.
    static func prepare(release: ReleaseInfo, cacheRoot: URL = defaultCacheRoot()) async throws -> VentoyAssets {
        if let cached = try? VentoyAssets.load(directory: cacheRoot.appendingPathComponent(release.version)) {
            return cached
        }
        try FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        var request = URLRequest(url: release.tarballURL, timeoutInterval: 120)
        request.setValue("BootStick", forHTTPHeaderField: "User-Agent")
        let downloaded: URL
        do {
            let (tmp, response) = try await session.download(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw PackageError.network("HTTP \(http.statusCode)")
            }
            downloaded = tmp
        } catch let e as PackageError {
            throw e
        } catch {
            throw PackageError.network(error.localizedDescription)
        }
        defer { try? FileManager.default.removeItem(at: downloaded) }
        return try prepare(
            tarball: downloaded, nameForVersion: release.tarballName, expectedSHA256: release.sha256,
            cacheRoot: cacheRoot)
    }

    // MARK: - Local

    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Prepares from a local .tar.gz. Without `expectedSHA256` the file is accepted on structural validation alone.
    static func prepare(
        tarball: URL, nameForVersion: String? = nil, expectedSHA256: String?, cacheRoot: URL = defaultCacheRoot()
    ) throws -> VentoyAssets {
        let name = nameForVersion ?? tarball.lastPathComponent
        guard let version = versionFromName(name) else { throw PackageError.unrecognizedName(name) }
        if let expected = expectedSHA256 {
            let actual = try sha256(of: tarball)
            guard actual == expected.lowercased() else {
                throw PackageError.checksumMismatch(expected: expected, actual: actual)
            }
        }
        let fm = FileManager.default
        try fm.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        let work = cacheRoot.appendingPathComponent(".work-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let root = "ventoy-\(version)"
        let members = ["\(root)/boot/boot.img", "\(root)/boot/core.img.xz", "\(root)/ventoy/ventoy.disk.img.xz"]
        let r = try Shell.run(Shell.tar, ["-xzf", tarball.path, "-C", work.path] + members)
        guard r.status == 0 else {
            throw PackageError.extractFailed(r.err.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let staged = cacheRoot.appendingPathComponent("\(version).partial-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staged, withIntermediateDirectories: true)
        do {
            try fm.copyItem(at: work.appendingPathComponent(members[0]), to: staged.appendingPathComponent("boot.img"))
            try XZ.decode(work.appendingPathComponent(members[1]), to: staged.appendingPathComponent("core.img"))
            try XZ.decode(work.appendingPathComponent(members[2]), to: staged.appendingPathComponent("ventoy.disk.img"))
            try version.write(to: staged.appendingPathComponent("version"), atomically: true, encoding: .utf8)
            _ = try VentoyAssets.load(directory: staged)  // validate before publishing to the cache
        } catch {
            try? fm.removeItem(at: staged)
            throw error
        }
        let final = cacheRoot.appendingPathComponent(version, isDirectory: true)
        try? fm.removeItem(at: final)
        try fm.moveItem(at: staged, to: final)
        return try VentoyAssets.load(directory: final)
    }

    /// The newest version already in the cache (for offline use).
    static func newestCached(cacheRoot: URL = defaultCacheRoot()) -> VentoyAssets? {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: nil)) ?? []
        let valid = dirs.compactMap { try? VentoyAssets.load(directory: $0) }
        return valid.max { compareVersions($0.version, $1.version) == .orderedAscending }
    }

    static func compareVersions(_ a: String, _ b: String) -> ComparisonResult {
        a.compare(b, options: .numeric)
    }
}
