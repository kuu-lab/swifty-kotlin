@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ArtifactGenerationPruningTests {

    @Test
    func saveStatePrunesOldestDirectoryAndKeepsCurrentAndRecentGenerations() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("ArtifactGenerationPruningTests-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        let cacheDirectory = root.appendingPathComponent("cache")
        let artifacts = cacheDirectory.appendingPathComponent("artifacts")
        try fm.createDirectory(
            at: artifacts, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let cache = IncrementalCompilationCache(cachePath: cacheDirectory.path)
        let options = CompilerOptions(
            moduleName: "Current", inputs: [], outputPath: root.appendingPathComponent("missing.kir").path,
            emit: .kirDump, target: .hostDefault(), includeStdlib: false,
            incrementalCachePath: cacheDirectory.path
        )
        let currentHash = cache.buildConfigurationHash(for: options)
        let now = Date()
        let oldNames = (0 ..< 7).map { "old-\($0)" }
        let names = [currentHash] + oldNames
        for (offset, name) in names.enumerated() {
            let directory = artifacts.appendingPathComponent(name)
            try fm.createDirectory(at: directory, withIntermediateDirectories: false)
            try fm.setAttributes(
                [.modificationDate: now.addingTimeInterval(-1_000 + Double(offset) * 10)],
                ofItemAtPath: directory.path
            )
        }
        let recent = artifacts.appendingPathComponent("recent")
        try fm.createDirectory(at: recent, withIntermediateDirectories: false)
        let target = root.appendingPathComponent("symlink-target")
        try fm.createDirectory(at: target, withIntermediateDirectories: false)
        try fm.createSymbolicLink(at: artifacts.appendingPathComponent("link"), withDestinationURL: target)

        cache.saveState(dependencyGraph: DependencyGraph(), options: options)

        let entries = try fm.contentsOfDirectory(atPath: artifacts.path)
        #expect(Set(entries) == Set([currentHash, "recent", "link"] + Array(oldNames.dropFirst())))
        #expect(fm.fileExists(atPath: target.path))
    }
}

#if canImport(Testing)
@Suite
struct ManagedIncrementalCacheTests {
    @Test
    func evictsLeastRecentlyUsedNamespaceAfterEachSave() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let first = try fixture.save("a", size: 1_280 * 1024)
        let second = try fixture.save("b", size: 1_280 * 1024)
        let past = Date().addingTimeInterval(-3600)
        try fixture.setModificationDate(past, of: first.cachePath + "/manifest.json")
        try fixture.setModificationDate(past.addingTimeInterval(60), of: second.cachePath + "/manifest.json")
        first.withCacheLock { first.recordOutcome(.restored) }

        let third = try fixture.save("c", size: 1_280 * 1024)
        #expect(fixture.exists(first.cachePath))
        #expect(!fixture.exists(second.cachePath))
        #expect(fixture.exists(third.cachePath))

        try fixture.setModificationDate(past, of: first.cachePath + "/stats.json")
        let fourth = try fixture.save("d", size: 1_280 * 1024)
        #expect(!fixture.exists(first.cachePath))
        #expect(fixture.exists(third.cachePath))
        #expect(fixture.exists(fourth.cachePath))
    }

    @Test
    func oversizedNamespaceDiscardsOnlyItsCache() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let small = try fixture.save("a", size: 128 * 1024)
        let oversized = try fixture.save("b", size: 4 * 1024 * 1024)

        #expect(fixture.exists(small.cachePath))
        #expect(!fixture.exists(oversized.cachePath))
        #expect(fixture.exists(fixture.outputPath("b")))
    }

    @Test
    func concurrentSavesShareTheSameBudget() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let digits = ["a", "b", "c", "d"]
        try await withThrowingTaskGroup(of: Void.self) { group in
            for digit in digits {
                group.addTask {
                    _ = try fixture.save(digit, size: 1_280 * 1024)
                }
            }
            try await group.waitForAll()
        }

        let manifests = digits.filter { fixture.exists(fixture.namespacePath($0) + "/manifest.json") }
        #expect(manifests.count == 2)
        #expect(digits.allSatisfy { fixture.exists(fixture.outputPath($0)) })
    }

    @Test
    func expiresOldNamespacesAndLeavesUnmanagedEntriesAlone() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let old = try fixture.save("a", size: 128 * 1024)
        let past = Date().addingTimeInterval(-31 * 24 * 3600)
        try fixture.setModificationDate(past, of: old.cachePath + "/manifest.json")

        let unmanaged = fixture.basePath + "/incremental/other"
        let files = FileManager.default
        try files.createDirectory(atPath: unmanaged, withIntermediateDirectories: false)
        try fixture.setModificationDate(past, of: unmanaged)
        let link = fixture.namespacePath("b")
        try files.createSymbolicLink(atPath: link, withDestinationPath: unmanaged)

        let new = try fixture.save("c", size: 128 * 1024)
        #expect(!fixture.exists(old.cachePath))
        #expect(fixture.exists(new.cachePath))
        #expect(fixture.exists(unmanaged))
        #expect(try files.destinationOfSymbolicLink(atPath: link) == unmanaged)
    }

    @Test(arguments: [false, true])
    func failedRemovalRemainsInBudget(expired: Bool) throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let newest = try fixture.save("c", size: 128 * 1024)
        let next = try fixture.save("b", size: 128 * 1024)
        let blocked = try fixture.save("a", size: 128 * 1024)
        let recent = Date().addingTimeInterval(-3600)
        let oldest = expired ? recent.addingTimeInterval(-31 * 24 * 3600) : recent
        try fixture.setModificationDate(oldest, of: blocked.cachePath + "/manifest.json")
        try fixture.setModificationDate(recent, of: next.cachePath + "/manifest.json")

        let cache = ManagedIncrementalCache(basePath: fixture.basePath, byteLimit: 320 * 1024)
        let blockedName = URL(fileURLWithPath: blocked.cachePath).lastPathComponent
        let nextName = URL(fileURLWithPath: next.cachePath).lastPathComponent
        var attempts: [String] = []

        try #require(cache.withLock { rootFD in
            cache.prune(in: rootFD) { fd, name in
                attempts.append(name)
                guard name != blockedName else { return false }
                return CacheSecurity.removeEntryIfPresent(in: fd, name: name)
            }
        })

        #expect(attempts == (expired ? [blockedName, blockedName, nextName] : [blockedName, nextName]))
        #expect(fixture.exists(blocked.cachePath))
        #expect(!fixture.exists(next.cachePath))
        #expect(fixture.exists(newest.cachePath))
    }

    private struct Fixture: Sendable {
        let directory: URL
        var basePath: String { directory.appendingPathComponent("cache").path }

        init() throws {
            let directory = FileManager.default.temporaryDirectory
                .resolvingSymlinksInPath()
                .appendingPathComponent("ManagedIncrementalCacheTests-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            self.directory = directory
        }

        func namespacePath(_ digit: String) -> String {
            basePath + "/incremental/" + String(repeating: digit, count: 64)
        }

        func outputPath(_ digit: String) -> String {
            directory.appendingPathComponent("output-\(digit).kir").path
        }

        func save(_ digit: String, size: Int) throws -> IncrementalCompilationCache {
            let options = CompilerOptions(
                moduleName: "CacheBudget", inputs: [], outputPath: outputPath(digit),
                emit: .kirDump, target: .hostDefault(), includeStdlib: false
            )
            try Data(repeating: 0x41, count: size).write(to: URL(fileURLWithPath: options.outputPath), options: .atomic)
            let cache = IncrementalCompilationCache(
                cachePath: namespacePath(digit),
                managedAncestorBase: basePath,
                managedCacheByteLimit: 3 * 1024 * 1024
            )
            cache.saveState(dependencyGraph: DependencyGraph(), options: options)
            return cache
        }

        func setModificationDate(_ date: Date, of path: String) throws {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
        }

        func exists(_ path: String) -> Bool {
            FileManager.default.fileExists(atPath: path)
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: directory)
        }
    }
}
#endif
