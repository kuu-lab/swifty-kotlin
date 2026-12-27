import Foundation
import SHA256Support
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif

package enum MavenResolutionError: Error, CustomStringConvertible {
    case invalidCoordinate(String)
    case notFound(String, repositories: [String])
    case offline(String)
    case download(String, detail: String)
    case checksum(String)
    case metadata(String, detail: String)

    package var description: String {
        switch self {
        case let .invalidCoordinate(text):
            "Invalid Maven coordinate '\(text)'; expected group:artifact:version."
        case let .notFound(file, repositories):
            "\(file) was not found in \(repositories.joined(separator: ", "))."
        case let .offline(file):
            "\(file) is not in the Maven cache and --offline forbids downloading it."
        case let .download(url, detail):
            "Cannot download \(url): \(detail)"
        case let .checksum(url):
            "Missing, invalid, or mismatched checksum for \(url)."
        case let .metadata(coordinate, detail):
            "Cannot read Maven metadata for \(coordinate): \(detail)"
        }
    }
}

/// Fetches immutable release artifacts from Maven repositories into a local
/// cache laid out like a Maven repository. Release coordinates never change
/// content, so a cached file is reused without revalidation; a `.missing`
/// marker records files that no repository serves (for example `.module`
/// metadata that POM-only artifacts lack) so later builds skip the lookups.
package struct MavenRepositorySet: Sendable {
    /// Google's Maven repository hosts AndroidX; Maven Central the rest.
    /// This is the `google()` + `mavenCentral()` pair Android projects use.
    package static let defaultRepositories = [
        "https://dl.google.com/dl/android/maven2",
        "https://repo.maven.apache.org/maven2",
    ]

    package static var defaultCacheDirectory: String {
        if let path = ProcessInfo.processInfo.environment["KSWIFTK_MAVEN_CACHE"], !path.isEmpty {
            return path
        }
        return NSHomeDirectory() + "/.kswiftk/maven"
    }

    package let repositories: [String]
    package let cacheDirectory: URL
    package let offline: Bool

    package init(repositories: [String], cacheDirectory: String, offline: Bool) {
        let configuredRepositories = (repositories.isEmpty ? Self.defaultRepositories : repositories).map {
            $0.hasSuffix("/") ? String($0.dropLast()) : $0
        }
        self.repositories = configuredRepositories
        let identity = configuredRepositories.map { "\($0.utf8.count):\($0)" }.joined()
        self.cacheDirectory = URL(fileURLWithPath: cacheDirectory, isDirectory: true).standardizedFileURL
            .appendingPathComponent(".repositories-v1", isDirectory: true)
            .appendingPathComponent(FileFingerprint.sha256Hex(Data(identity.utf8)), isDirectory: true)
        self.offline = offline
    }

    /// Local path of `<artifact>-<version><suffix>`, or nil when no
    /// repository has it.
    package func fetch(_ coordinate: MavenCoordinate, suffix: String) throws -> URL? {
        let relative = coordinate.directory + "/" + coordinate.fileName(suffix)
        let cached = cacheDirectory.appendingPathComponent(relative)
        let missing = cached.appendingPathExtension("missing")
        let fileManager = FileManager.default
        switch requireLeanResult(LeanParser.mavenRepositoryCache(
            hasArtifact: fileManager.fileExists(atPath: cached.path),
            hasMarker: fileManager.fileExists(atPath: missing.path),
            offline: offline
        )) {
        case .returnCached: return cached
        case .returnMissing: return nil
        case .rejectOffline: throw MavenResolutionError.offline(relative)
        case .searchRepositories: break
        }

        try fileManager.createDirectory(at: cached.deletingLastPathComponent(), withIntermediateDirectories: true)
        let suffixBytes = Array(suffix.utf8)
        var nextIndex = repositories.startIndex
        var downloaded: (data: Data, address: String)?
        while true {
            switch requireLeanResult(LeanParser.mavenRepositorySearch(
                found: downloaded != nil, hasNext: nextIndex < repositories.endIndex, suffix: suffixBytes
            )) {
            case .tryRepository:
                let address = repositories[nextIndex] + "/" + relative
                nextIndex += 1
                downloaded = try download(address).map { ($0, address) }
            case .storeArtifact:
                guard let downloaded else { preconditionFailure("Lean selected a missing Maven download") }
                try Self.verifyDownloadedArtifact(downloaded.data, address: downloaded.address, download: download)
                // Write beside the destination and rename so a concurrent
                // build never observes a partially written artifact.
                let temporary = cached.appendingPathExtension("part-\(UUID().uuidString)")
                try downloaded.data.write(to: temporary)
                if fileManager.fileExists(atPath: cached.path) {
                    try? fileManager.removeItem(at: temporary)
                } else {
                    do {
                        try fileManager.moveItem(at: temporary, to: cached)
                    } catch where fileManager.fileExists(atPath: cached.path) {
                        try? fileManager.removeItem(at: temporary)
                    }
                }
                return cached
            case .markMissing:
                try? Data().write(to: missing)
                return nil
            case .returnMissing:
                return nil
            }
        }
    }

    /// Like `fetch`, but a missing file is an error.
    package func require(_ coordinate: MavenCoordinate, suffix: String) throws -> URL {
        guard let file = try fetch(coordinate, suffix: suffix) else {
            throw MavenResolutionError.notFound(coordinate.fileName(suffix), repositories: repositories)
        }
        return file
    }

    /// Returns nil for 404/410 (absent), throws for every other failure.
    private func download(_ address: String) throws -> Data? {
        guard let url = URL(string: address) else {
            throw MavenResolutionError.download(address, detail: "invalid URL")
        }
        if url.isFileURL {
            guard url.path.hasPrefix("/") else {
                throw MavenResolutionError.download(address, detail: "Maven file repository requires an absolute path")
            }
            return FileManager.default.contents(atPath: url.path)
        }
        let result = HTTPResult()
        let semaphore = DispatchSemaphore(value: 0)
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.setValue("kswiftc", forHTTPHeaderField: "User-Agent")
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            result.data = data
            result.status = (response as? HTTPURLResponse)?.statusCode
            result.error = error
            semaphore.signal()
        }
        task.resume()
        semaphore.wait()
        if let error = result.error {
            throw MavenResolutionError.download(address, detail: error.localizedDescription)
        }
        switch result.status ?? 0 {
        case 200: return result.data ?? Data()
        case 404, 410: return nil
        case let status: throw MavenResolutionError.download(address, detail: "HTTP \(status)")
        }
    }

    /// Verify before any artifact bytes are published into the cache.
    /// Local fixture repositories may omit sidecars; remote artifacts may not.
    static func verifyDownloadedArtifact(
        _ data: Data, address: String, download: (String) throws -> Data?
    ) throws {
        if let expected = try download(address + ".sha256") {
            try verifyChecksum(expected, actual: FileFingerprint.sha256Hex(data), url: address)
            return
        }
        if let expected = try download(address + ".sha1") {
            #if canImport(CryptoKit) || canImport(Crypto)
            let actual = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
            #else
            let actual = portableSHA1Hex(data)
            #endif
            try verifyChecksum(expected, actual: actual, url: address)
            return
        }
        guard URL(string: address)?.isFileURL == true else {
            throw MavenResolutionError.checksum(address)
        }
    }

    static func portableSHA1Hex(_ data: Data) -> String {
        CSHA256Support.compatibilitySHA1Digest(data).map { String(format: "%02x", $0) }.joined()
    }

    private static func verifyChecksum(_ expected: Data, actual: String, url: String) throws {
        // Maven sidecars hold a hex digest, sometimes followed by a path.
        guard let decoded = String(data: expected, encoding: .utf8),
              let text = decoded.utf8.split(whereSeparator: { $0 == 32 || $0 == 10 || $0 == 13 || $0 == 9 }).first,
              text.count == actual.utf8.count,
              text.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
              actual == String(decoding: text, as: UTF8.self).lowercased()
        else { throw MavenResolutionError.checksum(url) }
    }

    private final class HTTPResult: @unchecked Sendable {
        var data: Data?
        var status: Int?
        var error: Error?
    }
}
