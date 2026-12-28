#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@Suite
struct MavenLocalRepositoryTransportTests {
    @Test
    func localRepositoryTransportBoundsRegularFileReads() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let first = root.appendingPathComponent("first", isDirectory: true)
        let cache = root.appendingPathComponent("cache", isDirectory: true)
        try fm.createDirectory(at: first, withIntermediateDirectories: true)
        let file = first.appendingPathComponent("file")
        let alias = first.appendingPathComponent("alias")
        let fifo = first.appendingPathComponent("fifo")
        let address = file.absoluteString
        func download(_ url: URL, limit: Int) throws -> Data? {
            try MavenRepositorySet.downloadLocalFile(url.path, address: address, maximumBytes: limit)
        }
        let exact = Data([0, 255, 17, 4, 3])
        try exact.write(to: file)
        try fm.createSymbolicLink(at: alias, withDestinationURL: file)
        #expect(try download(file, limit: 5) == exact)
        #expect(try download(alias, limit: 5) == exact)
        #expect(try download(first.appendingPathComponent("missing"), limit: 5) == nil)
        #expect(try download(first, limit: 5) == nil)
        try #require(mkfifo(fifo.path, 0o600) == 0)
        #expect(try download(fifo, limit: 5) == nil)
        for limit in [0, 4, 5] {
            try #require(truncate(file.path, off_t(limit + 1)) == 0)
            do {
                _ = try download(file, limit: limit)
                Issue.record("Expected local file above the limit to fail")
            } catch let MavenResolutionError.download(url, detail) {
                #expect(url == address)
                #expect(detail == "response exceeds \(limit) byte limit")
            }
        }
        try #require(truncate(file.path, 0) == 0)
        #expect(try download(file, limit: 0) == Data())
        // The real production-sized limit is exercised without allocating
        // a giant fixture payload.
        let productionLimit = 256 * 1024 * 1024
        try #require(truncate(file.path, off_t(productionLimit + 1)) == 0)
        do {
            _ = try download(alias, limit: productionLimit)
            Issue.record("Expected oversized sparse file to fail")
        } catch let MavenResolutionError.download(_, detail) {
            #expect(detail == "response exceeds \(productionLimit) byte limit")
        }
        let coordinate = try #require(MavenCoordinate(parsing: "example:large:1"))
        let directory = first.appendingPathComponent(coordinate.directory, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let artifact = directory.appendingPathComponent(coordinate.fileName(".jar"))
        try Data().write(to: artifact)
        try #require(truncate(artifact.path, off_t(productionLimit + 1)) == 0)
        let repository = MavenRepositorySet(
            repositories: [first.absoluteString], cacheDirectory: cache.path,
            offline: false, allowLocalRepositories: true
        )
        do {
            _ = try repository.require(coordinate, suffix: ".jar")
            Issue.record("Expected real local download to reject oversized input")
        } catch let MavenResolutionError.download(_, detail) {
            #expect(detail == "response exceeds \(productionLimit) byte limit")
        }
    }
}
#endif
