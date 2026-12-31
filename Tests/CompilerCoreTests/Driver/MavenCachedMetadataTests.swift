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
#endif
