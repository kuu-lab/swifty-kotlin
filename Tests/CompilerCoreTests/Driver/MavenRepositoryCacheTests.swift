#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct MavenRepositoryCacheTests {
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

    private func withRepositories(_ body: (URL, URL, URL) throws -> Void) rethrows {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(
            root.appendingPathComponent("first", isDirectory: true),
            root.appendingPathComponent("second", isDirectory: true),
            root.appendingPathComponent("cache", isDirectory: true)
        )
    }

    private func publish(_ text: String, at root: URL, coordinate: MavenCoordinate, suffix: String) throws {
        let directory = root.appendingPathComponent(coordinate.directory, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: directory.appendingPathComponent(coordinate.fileName(suffix)))
    }

    private func contents(of repositories: MavenRepositorySet, coordinate: MavenCoordinate, suffix: String) throws -> String {
        let url = try repositories.require(coordinate, suffix: suffix)
        return try String(contentsOf: url, encoding: .utf8)
    }
}
#endif
