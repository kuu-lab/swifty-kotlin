import Foundation
import SHA256Support
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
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
    private let allowLocalRepositories: Bool

    package init(repositories: [String], cacheDirectory: String, offline: Bool, allowLocalRepositories: Bool = false) {
        let configuredRepositories = (repositories.isEmpty ? Self.defaultRepositories : repositories).map {
            $0.hasSuffix("/") ? String($0.dropLast()) : $0
        }
        self.repositories = configuredRepositories
        let identity = configuredRepositories.map { "\($0.utf8.count):\($0)" }.joined()
        self.cacheDirectory = URL(fileURLWithPath: cacheDirectory, isDirectory: true).standardizedFileURL
            .appendingPathComponent(".repositories-v1", isDirectory: true)
            .appendingPathComponent(FileFingerprint.sha256Hex(Data(identity.utf8)), isDirectory: true)
        self.offline = offline
        self.allowLocalRepositories = allowLocalRepositories
    }

    /// Local path of `<artifact>-<version><suffix>`, or nil when no
    /// repository has it.
    package func fetch(_ coordinate: MavenCoordinate, suffix: String) throws -> URL? {
        let relative = coordinate.directory + "/" + coordinate.fileName(suffix)
        // Reject disallowed configured repositories before touching the cache,
        // including offline lookups of artifacts written by local fixtures.
        for repository in repositories {
            _ = try checkedRepositoryURL(repository + "/" + relative)
        }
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
        let url = try checkedRepositoryURL(address)
        if url.isFileURL {
            guard url.path.hasPrefix("/") else {
                throw MavenResolutionError.download(address, detail: "Maven file repository requires an absolute path")
            }
            return try Self.downloadLocalFile(
                url.path, address: address, maximumBytes: Self.maximumDownloadBytes
            )
        }
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.setValue("kswiftc", forHTTPHeaderField: "User-Agent")
        return try Self.downloadHTTP(
            request, address: address, configuration: URLSession.shared.configuration,
            maximumBytes: Self.maximumDownloadBytes
        )
    }

    private func checkedRepositoryURL(_ address: String) throws -> URL {
        guard let url = URL(string: address) else {
            throw MavenResolutionError.download(address, detail: "invalid URL")
        }
        if Self.isHTTPSRepositoryURL(url) { return url }
        if allowLocalRepositories, url.isFileURL,
           url.host == nil || url.host == "" || url.host?.lowercased() == "localhost"
        {
            return url
        }
        throw MavenResolutionError.download(address, detail: "Maven repositories must use HTTPS")
    }

    static func isHTTPSRepositoryURL(_ url: URL?) -> Bool {
        guard let url, url.scheme?.lowercased() == "https", let host = url.host else { return false }
        return !host.isEmpty
    }

    static let maximumDownloadBytes = 256 * 1024 * 1024

    /// The internal file-repository opt-in uses the same download budget as
    /// HTTP. Missing/unreadable entries remain repository misses, including
    /// non-regular files. Follow ordinary symlinks to regular local fixtures,
    /// then validate and read the same opened descriptor.
    static func downloadLocalFile(_ path: String, address: String, maximumBytes: Int) throws -> Data? {
        guard maximumBytes >= 0 else {
            throw MavenResolutionError.download(address, detail: "invalid response byte limit")
        }
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { return nil }
        var expected = stat()
        guard stat(path, &expected) == 0, (expected.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            return nil
        }
        let oversized = MavenResolutionError.download(address, detail: "response exceeds \(maximumBytes) byte limit")
        guard expected.st_size >= 0, expected.st_size <= off_t(maximumBytes) else { throw oversized }

        let fd = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var actual = stat()
        guard fstat(fd, &actual) == 0, (actual.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              actual.st_dev == expected.st_dev, actual.st_ino == expected.st_ino
        else { return nil }
        guard actual.st_size >= 0, actual.st_size <= off_t(maximumBytes) else { throw oversized }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let remaining = maximumBytes - data.count
            // Probe one byte at the boundary to reject growth after fstat,
            // rather than returning a silently truncated local artifact.
            let request = max(1, min(buffer.count, remaining))
            let (count, readError) = buffer.withUnsafeMutableBytes { bytes -> (Int, Int32) in
                let count = read(fd, bytes.baseAddress, request)
                return (count, errno)
            }
            if count == 0 { return data }
            if count < 0 {
                if readError == EINTR { continue }
                return nil
            }
            guard count <= remaining else { throw oversized }
            data.append(contentsOf: buffer.prefix(count))
        }
    }

    // The configuration/limit parameters also allow transport regression
    // fixtures without real network traffic or multi-megabyte allocations.
    static func downloadHTTP(
        _ request: URLRequest, address: String, configuration: URLSessionConfiguration, maximumBytes: Int,
        allowFixtureTransport: Bool = false
    ) throws -> Data? {
        let requiresHTTPS = isHTTPSRepositoryURL(request.url)
        guard requiresHTTPS || (allowFixtureTransport && request.url?.scheme == "maven-fixture") else {
            throw MavenResolutionError.download(address, detail: "Maven repositories must use HTTPS")
        }
        guard maximumBytes >= 0 else {
            throw MavenResolutionError.download(address, detail: "invalid response byte limit")
        }
        let result = BoundedHTTPResult(maximumBytes: maximumBytes, requiresHTTPS: requiresHTTPS)
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: configuration, delegate: result, delegateQueue: queue)
        defer { session.finishTasksAndInvalidate() }
        session.dataTask(with: request).resume()
        // Only the terminal delegate callback signals completion, including
        // cancellation. Read the delegate's state after that synchronization.
        result.completed.wait()
        if let rejection = result.rejection {
            throw MavenResolutionError.download(address, detail: rejection)
        }
        if let error = result.error {
            throw MavenResolutionError.download(address, detail: error.localizedDescription)
        }
        switch result.status ?? 0 {
        case 200: return result.data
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

    private final class BoundedHTTPResult: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let maximumBytes: Int
        let requiresHTTPS: Bool
        let completed = DispatchSemaphore(value: 0)
        // All mutation happens on the session's serial delegate queue.
        var data = Data()
        var status: Int?
        var error: Error?
        var rejection: String?

        init(maximumBytes: Int, requiresHTTPS: Bool) {
            self.maximumBytes = maximumBytes
            self.requiresHTTPS = requiresHTTPS
            super.init()
        }

        private var limitMessage: String { "response exceeds \(maximumBytes) bytes" }

        private func responseRejection(_ response: URLResponse) -> String? {
            if response.expectedContentLength > Int64(maximumBytes) {
                return limitMessage
            }
            guard let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Length")
            else { return nil }

            // A missing length is allowed; an explicitly malformed length
            // cannot be trusted. Identical comma-separated lengths are valid.
            var declared: UInt64?
            for field in header.split(separator: ",", omittingEmptySubsequences: false) {
                let text = String(field).trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty, text.utf8.allSatisfy({ (48 ... 57).contains($0) }) else {
                    return "invalid Content-Length"
                }
                guard let count = UInt64(text), count <= UInt64(maximumBytes) else {
                    return limitMessage
                }
                if let declared, declared != count { return "invalid Content-Length" }
                declared = count
            }
            return declared == nil ? "invalid Content-Length" : nil
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            // A redirect is a new network request; never follow a downgrade
            // or a redirect into a local/non-HTTPS scheme.
            guard rejection == nil else { completionHandler(nil); return }
            guard MavenRepositorySet.isHTTPSRepositoryURL(request.url) else {
                rejection = "Maven repository redirects must use HTTPS"
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }

        func urlSession(
            _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
            completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
        ) {
            guard rejection == nil else { completionHandler(.cancel); return }
            if requiresHTTPS, !MavenRepositorySet.isHTTPSRepositoryURL(response.url) {
                rejection = "Maven repository responses must use HTTPS"
                completionHandler(.cancel)
                return
            }
            status = (response as? HTTPURLResponse)?.statusCode
            if let reason = responseRejection(response) {
                rejection = reason
                completionHandler(.cancel)
            } else {
                completionHandler(.allow)
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
            guard rejection == nil else { return }
            guard chunk.count <= maximumBytes - data.count else {
                rejection = limitMessage
                dataTask.cancel()
                return
            }
            data.append(chunk)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            self.error = error
            completed.signal()
        }
    }
}
