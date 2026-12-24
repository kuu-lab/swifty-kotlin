#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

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
