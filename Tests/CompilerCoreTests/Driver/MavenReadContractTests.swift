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
struct MavenCachedMetadataTests {
    @Test
    func metadataReaderBoundsExactAndSpecialFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("fixture")
        let bytes = Data([0, 255, 3])
        try bytes.write(to: file)
        #expect(try MavenDependencyResolver.readCachedMetadata(file, maximumBytes: 3) == bytes)
        #expect(throws: MavenResolutionError.self) {
            _ = try MavenDependencyResolver.readCachedMetadata(file, maximumBytes: 2)
        }
        let fifo = root.appendingPathComponent("fifo")
        try #require(mkfifo(fifo.path, 0o600) == 0)
        for invalid in [root, fifo, root.appendingPathComponent("missing")] {
            #expect(throws: CocoaError.self) {
                _ = try MavenDependencyResolver.readCachedMetadata(invalid, maximumBytes: 3)
            }
        }
    }

    @Test(arguments: [".pom", ".module"])
    func offlineMetadataHitsAreBoundedBeforeParsing(_ suffix: String) throws {
        let fm = FileManager.default
        let cache = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: cache) }
        let coordinate = try #require(MavenCoordinate(parsing: "g:fixture:1"))
        let repository = MavenRepositorySet(
            repositories: ["https://fixture.invalid"], cacheDirectory: cache.path, offline: true
        )
        let directory = repository.cacheDirectory.appendingPathComponent(coordinate.directory, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let metadata = directory.appendingPathComponent(coordinate.fileName(suffix))
        let jar = directory.appendingPathComponent(coordinate.fileName(".jar"))
        try Data("fixture".utf8).write(to: jar)
        if suffix == ".pom" {
            // A prior missing-module marker allows ordinary POM fallback
            // offline; no repository request is required.
            let module = directory.appendingPathComponent(coordinate.fileName(".module"))
            try Data().write(to: module.appendingPathExtension("missing"))
            try Data("<project><groupId>g</groupId><artifactId>fixture</artifactId><version>1</version></project>".utf8)
                .write(to: metadata)
        } else {
            let module = """
            {"formatVersion":"1.1","variants":[{"name":"runtime","attributes":{"org.gradle.category":"library","org.gradle.usage":"java-runtime","org.jetbrains.kotlin.platform.type":"androidJvm"},"files":[{"name":"fixture-1.jar","url":"fixture-1.jar"}]}]}
            """
            try Data(module.utf8).write(to: metadata)
        }

        func resolve() throws -> [MavenResolvedArtifact] {
            // Fresh resolver so descriptor memoization cannot hide a changed
            // cache file between the valid, malformed and oversized controls.
            try MavenDependencyResolver(repositories: repository).resolve([coordinate])
        }
        let artifacts = try resolve()
        #expect(artifacts.map { $0.coordinate.description } == [coordinate.description])
        #expect(artifacts.map { $0.file.lastPathComponent } == [jar.lastPathComponent])

        try Data([0xff]).write(to: metadata)
        do {
            _ = try resolve()
            Issue.record("Expected malformed cached metadata to fail")
        } catch let MavenResolutionError.metadata(name, _) {
            #expect(name == coordinate.description)
        }

        let limit = MavenRepositorySet.maximumDownloadBytes
        try #require(truncate(metadata.path, off_t(limit + 1)) == 0)
        do {
            _ = try resolve()
            Issue.record("Expected oversized cached metadata to fail before parsing")
        } catch let MavenResolutionError.metadata(name, detail) {
            #expect(name == coordinate.description)
            #expect(detail.contains("response exceeds \(limit) byte limit"))
        }
        #expect((try fm.attributesOfItem(atPath: metadata.path)[.size] as? NSNumber)?.int64Value == Int64(limit + 1))

        try fm.removeItem(at: metadata)
        do {
            _ = try resolve()
            Issue.record("Expected offline metadata miss")
        } catch MavenResolutionError.offline {}
    }
}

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
