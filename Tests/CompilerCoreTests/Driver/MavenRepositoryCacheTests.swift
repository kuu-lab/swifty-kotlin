#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif

@Suite
struct MavenRepositoryCacheTests {
    @Test
    func portableLegacySHA1MatchesKnownVectors() {
        let vectors: [(Data, String)] = [
            (Data(), "da39a3ee5e6b4b0d3255bfef95601890afd80709"),
            (Data("abc".utf8), "a9993e364706816aba3e25717850c26c9cd0d89d"),
            (Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8),
             "84983e441c3bd26ebaae4aa1f95129e5e54670f1"),
            (Data(repeating: 0x61, count: 1_000_000), "34aa973cd4c4daa4f61eeb2bdbad27316534016f"),
        ]
        for (data, expected) in vectors {
            #expect(MavenRepositorySet.portableSHA1Hex(data) == expected)
        }
        let binaryVectors: [(Int, String)] = [
            (55, "336243d03df910f7914a14b13dd85f56c140660c"),
            (56, "f5cc93d5593579203ae8f3fc497baabf4fdfb417"),
            (63, "dba1c0f21c62eea4b5d19857487ded0db6095343"),
            (64, "4360095a2eea45a13a83190aeb049821aee57f46"),
            (65, "c0cfbc1b7f847964bf5e51ded17c7d0e2c0f4555"),
            (119, "99d71c308a6c094af624067e6db56482f887356f"),
            (120, "7b28fac5d8b376e2adc48146a698aea886e48f83"),
            (128, "fef8ef2712418d37f5464a974a0e769b24494dbe"),
        ]
        for (length, expected) in binaryVectors {
            let data = Data((0..<length).map { UInt8(truncatingIfNeeded: $0 &* 131) })
            #expect(MavenRepositorySet.portableSHA1Hex(data) == expected)
        }
        #if canImport(CryptoKit) || canImport(Crypto)
        for length in [0, 1, 55, 56, 57, 63, 64, 65, 119, 120, 127, 128, 255, 4096] {
            let data = Data((0..<length).map { UInt8(truncatingIfNeeded: $0 &* 131) })
            let expected = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
            #expect(MavenRepositorySet.portableSHA1Hex(data) == expected)
        }
        #endif
    }

    @Test
    func remoteChecksumsPreferSHA256AndFailClosed() throws {
        let address = "https://fixture.invalid/library.jar"
        let data = Data("abc".utf8)
        let sha256 = Data("BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD  library.jar\r\n".utf8)
        let sha1 = Data("a9993e364706816aba3e25717850c26c9cd0d89d".utf8)
        var requested: [String] = []
        try MavenRepositorySet.verifyDownloadedArtifact(data, address: address) { url in
            requested.append(url)
            return sha256
        }
        #expect(requested == [address + ".sha256"])

        for invalid in [Data(), Data([0xff]), Data("abc".utf8),
                        Data(String(repeating: "g", count: 64).utf8),
                        Data(String(repeating: "0", count: 64).utf8)] {
            requested = []
            do {
                try MavenRepositorySet.verifyDownloadedArtifact(data, address: address) { url in
                    requested.append(url)
                    return url.hasSuffix(".sha256") ? invalid : sha1
                }
                Issue.record("Expected an invalid SHA-256 sidecar to fail without fallback")
            } catch MavenResolutionError.checksum(let url) {
                #expect(url == address)
            }
            #expect(requested == [address + ".sha256"])
        }

        requested = []
        do {
            try MavenRepositorySet.verifyDownloadedArtifact(data, address: address) { url in
                requested.append(url)
                return nil
            }
            Issue.record("Expected absent remote checksums to fail")
        } catch MavenResolutionError.checksum(let url) {
            #expect(url == address)
        }
        #expect(requested == [address + ".sha256", address + ".sha1"])

        requested = []
        try MavenRepositorySet.verifyDownloadedArtifact(data, address: address) { url in
            requested.append(url)
            return url.hasSuffix(".sha1") ? sha1 : nil
        }
        #expect(requested == [address + ".sha256", address + ".sha1"])

        for invalid in [Data(), Data([0xff]), Data("abc".utf8),
                        Data(String(repeating: "z", count: 40).utf8),
                        Data(String(repeating: "0", count: 40).utf8)] {
            do {
                try MavenRepositorySet.verifyDownloadedArtifact(data, address: address) { url in
                    url.hasSuffix(".sha1") ? invalid : nil
                }
                Issue.record("Expected an invalid SHA-1 sidecar to fail")
            } catch MavenResolutionError.checksum(let url) {
                #expect(url == address)
            }
        }
    }

    @Test
    func localFixtureChecksumFailureDoesNotPublishArtifact() throws {
        try withRepositories { first, _, cache in
            let coordinate = try #require(MavenCoordinate(parsing: "example:library:1"))
            let repository = MavenRepositorySet(repositories: [first.absoluteString], cacheDirectory: cache.path, offline: false)
            try publish("abc", at: first, coordinate: coordinate, suffix: ".jar")
            try publish("invalid", at: first, coordinate: coordinate, suffix: ".jar.sha256")
            do {
                _ = try repository.require(coordinate, suffix: ".jar")
                Issue.record("Expected the invalid fixture checksum to fail")
            } catch MavenResolutionError.checksum {
                let relative = coordinate.directory + "/" + coordinate.fileName(".jar")
                let cached = repository.cacheDirectory.appendingPathComponent(relative)
                #expect(!FileManager.default.fileExists(atPath: cached.path))
            }
            try publish("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
                        at: first, coordinate: coordinate, suffix: ".jar.sha256")
            #expect(try contents(of: repository, coordinate: coordinate, suffix: ".jar") == "abc")
        }
    }

    @Test
    func cachedArtifactsRespectRepositoryOrderAndOfflineMode() throws {
        try withRepositories { first, second, cache in
            let coordinate = try #require(MavenCoordinate(parsing: "example:library:1"))
            try publish("first", at: first, coordinate: coordinate, suffix: ".jar")
            try publish("second", at: second, coordinate: coordinate, suffix: ".jar")

            let firstOrder = [first.absoluteString, second.absoluteString]
            let secondOrder = Array(firstOrder.reversed())
            let firstOrigin = MavenRepositorySet(repositories: firstOrder, cacheDirectory: cache.path, offline: false)
            let secondOriginOffline = MavenRepositorySet(
                repositories: secondOrder, cacheDirectory: cache.path, offline: true
            )
            #expect(try contents(of: firstOrigin, coordinate: coordinate, suffix: ".jar") == "first")
            #expect(throws: MavenResolutionError.self) { try secondOriginOffline.require(coordinate, suffix: ".jar") }

            let secondOrigin = MavenRepositorySet(repositories: secondOrder, cacheDirectory: cache.path, offline: false)
            #expect(try contents(of: secondOrigin, coordinate: coordinate, suffix: ".jar") == "second")
            #expect(try contents(of: secondOriginOffline, coordinate: coordinate, suffix: ".jar") == "second")

            let firstOriginOffline = MavenRepositorySet(
                repositories: firstOrder.map { String($0.dropLast()) }, cacheDirectory: cache.path, offline: true
            )
            #expect(try contents(of: firstOriginOffline, coordinate: coordinate, suffix: ".jar") == "first")
        }
    }

    @Test
    func missingMetadataMarkersStayWithinTheirRepositorySet() throws {
        try withRepositories { first, second, cache in
            let coordinate = try #require(MavenCoordinate(parsing: "example:library:1"))
            try publish("metadata", at: second, coordinate: coordinate, suffix: ".module")

            let firstOrigin = MavenRepositorySet(
                repositories: [first.absoluteString], cacheDirectory: cache.path, offline: false
            )
            #expect(try firstOrigin.fetch(coordinate, suffix: ".module") == nil)
            let firstOriginOffline = MavenRepositorySet(
                repositories: [first.absoluteString], cacheDirectory: cache.path, offline: true
            )
            #expect(try firstOriginOffline.fetch(coordinate, suffix: ".module") == nil)

            let secondOrigin = MavenRepositorySet(
                repositories: [second.absoluteString], cacheDirectory: cache.path, offline: false
            )
            #expect(try contents(of: secondOrigin, coordinate: coordinate, suffix: ".module") == "metadata")
        }
    }

    @Test
    func cacheEntriesWithoutRepositoryProvenanceAreIgnored() throws {
        try withRepositories { first, _, cache in
            let coordinate = try #require(MavenCoordinate(parsing: "example:library:1"))
            try publish("legacy", at: cache, coordinate: coordinate, suffix: ".jar")
            try publish("current", at: first, coordinate: coordinate, suffix: ".jar")

            let offline = MavenRepositorySet(repositories: [first.absoluteString], cacheDirectory: cache.path, offline: true)
            #expect(throws: MavenResolutionError.self) { try offline.require(coordinate, suffix: ".jar") }
            let online = MavenRepositorySet(repositories: [first.absoluteString], cacheDirectory: cache.path, offline: false)
            #expect(try contents(of: online, coordinate: coordinate, suffix: ".jar") == "current")
            #expect(try contents(of: offline, coordinate: coordinate, suffix: ".jar") == "current")
        }
    }

    func withRepositories(_ body: (URL, URL, URL) throws -> Void) rethrows {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(
            root.appendingPathComponent("first", isDirectory: true),
            root.appendingPathComponent("second", isDirectory: true),
            root.appendingPathComponent("cache", isDirectory: true)
        )
    }

    func publish(_ text: String, at root: URL, coordinate: MavenCoordinate, suffix: String) throws {
        let directory = root.appendingPathComponent(coordinate.directory, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: directory.appendingPathComponent(coordinate.fileName(suffix)))
    }

    func contents(of repositories: MavenRepositorySet, coordinate: MavenCoordinate, suffix: String) throws -> String {
        let url = try repositories.require(coordinate, suffix: suffix)
        return try String(contentsOf: url, encoding: .utf8)
    }
}

extension MavenRepositoryCacheTests {
    @Test
    func repositoryDecisionTransportPreservesUnusualSuffixes() {
        #expect(LeanParser.mavenRepositoryCache(hasArtifact: true, hasMarker: true, offline: true) == .returnCached)
        for bytes: [UInt8] in [[], [0xff], Array(".module".utf8) + [0], Array("モジュール".utf8)] {
            #expect(LeanParser.mavenRepositorySearch(found: false, hasNext: false, suffix: bytes) == .returnMissing)
            #expect(LeanParser.mavenRepositorySearch(found: true, hasNext: false, suffix: bytes) == .storeArtifact)
        }
        #expect(LeanParser.mavenRepositorySearch(found: false, hasNext: false, suffix: Array(".module".utf8)) == .markMissing)
    }

    @Test
    func repositoryMissFallsThroughAndCachedMetadataWinsOverItsMarkerOffline() throws {
        try withRepositories { first, second, cache in
            let coordinate = try #require(MavenCoordinate(parsing: "example:library:1"))
            let repositories = [first.absoluteString, second.absoluteString]
            let online = MavenRepositorySet(repositories: repositories, cacheDirectory: cache.path, offline: false)
            let offline = MavenRepositorySet(repositories: repositories, cacheDirectory: cache.path, offline: true)
            try publish("metadata", at: second, coordinate: coordinate, suffix: ".module")

            do {
                _ = try offline.fetch(coordinate, suffix: ".module")
                Issue.record("Expected the offline cache miss to throw")
            } catch MavenResolutionError.offline {
                #expect(!FileManager.default.fileExists(atPath: offline.cacheDirectory.path))
            }

            let cached = try online.require(coordinate, suffix: ".module")
            let marker = cached.appendingPathExtension("missing")
            #expect(!FileManager.default.fileExists(atPath: marker.path))
            try Data().write(to: marker)
            #expect(try contents(of: offline, coordinate: coordinate, suffix: ".module") == "metadata")
        }
    }

    @Test
    func exhaustionOnlyNegativeCachesOptionalModuleMetadata() throws {
        try withRepositories { first, second, cache in
            let coordinate = try #require(MavenCoordinate(parsing: "example:library:1"))
            let repositories = [first.absoluteString, second.absoluteString]
            let online = MavenRepositorySet(repositories: repositories, cacheDirectory: cache.path, offline: false)
            let offline = MavenRepositorySet(repositories: repositories, cacheDirectory: cache.path, offline: true)

            #expect(try online.fetch(coordinate, suffix: ".module") == nil)
            #expect(try offline.fetch(coordinate, suffix: ".module") == nil)

            for suffix in [".jar", ".pom"] {
                do {
                    _ = try online.require(coordinate, suffix: suffix)
                    Issue.record("Expected the missing required file to throw")
                } catch let MavenResolutionError.notFound(file, searched) {
                    #expect(file == coordinate.fileName(suffix))
                    #expect(searched == online.repositories)
                }
                do {
                    _ = try offline.fetch(coordinate, suffix: suffix)
                    Issue.record("Expected the uncached required file to throw")
                } catch let MavenResolutionError.offline(relative) {
                    #expect(relative == coordinate.directory + "/" + coordinate.fileName(suffix))
                }
                try publish(suffix, at: second, coordinate: coordinate, suffix: suffix)
                #expect(try contents(of: online, coordinate: coordinate, suffix: suffix) == suffix)
            }
        }
    }

    @Test
    func failedFileDownloadPropagatesWithoutMarkingMetadataMissing() throws {
        try withRepositories { _, second, cache in
            let coordinate = try #require(MavenCoordinate(parsing: "example:library:1"))
            let repositories = ["file:relative", second.absoluteString]
            let online = MavenRepositorySet(repositories: repositories, cacheDirectory: cache.path, offline: false)
            let offline = MavenRepositorySet(repositories: repositories, cacheDirectory: cache.path, offline: true)
            try publish("metadata", at: second, coordinate: coordinate, suffix: ".module")

            do {
                _ = try online.fetch(coordinate, suffix: ".module")
                Issue.record("Expected the invalid file repository to throw")
            } catch let MavenResolutionError.download(address, _) {
                #expect(address == "file:relative/" + coordinate.directory + "/" + coordinate.fileName(".module"))
            }
            do {
                _ = try offline.fetch(coordinate, suffix: ".module")
                Issue.record("Expected the failed lookup to leave the metadata uncached")
            } catch let MavenResolutionError.offline(relative) {
                #expect(relative == coordinate.directory + "/" + coordinate.fileName(".module"))
            }
        }
    }
}
#endif
