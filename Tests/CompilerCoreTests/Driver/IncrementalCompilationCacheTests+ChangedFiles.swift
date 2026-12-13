#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension IncrementalCompilationCacheTests {
    @Test
    func testChangedFilesBatchesMissingAddedModifiedRemovedAndUnchangedPaths() throws {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: directory) }

        let cachePath = directory.appendingPathComponent("cache").path
        let modified = directory.appendingPathComponent("modified.kt").path
        let removed = directory.appendingPathComponent("removed.kt").path
        let missing = directory.appendingPathComponent("missing.kt").path
        let unchanged = directory.appendingPathComponent("unchanged.kt").path
        let added = directory.appendingPathComponent("added.kt").path

        let previousPaths = [modified, removed, missing, unchanged]
        for path in previousPaths {
            try "fun before() = 1".write(toFile: path, atomically: true, encoding: .utf8)
        }
        let firstBuild = IncrementalCompilationCache(cachePath: cachePath)
        firstBuild.computeCurrentFingerprints(for: previousPaths)
        firstBuild.saveState(dependencyGraph: DependencyGraph())

        try files.removeItem(atPath: missing)
        try "fun after() = 2".write(toFile: modified, atomically: true, encoding: .utf8)
        try "fun new() = 3".write(toFile: added, atomically: true, encoding: .utf8)
        try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000)], ofItemAtPath: unchanged)

        let secondBuild = IncrementalCompilationCache(cachePath: cachePath)
        secondBuild.loadPreviousState()
        try #require(secondBuild.hasPreviousCache)
        secondBuild.computeCurrentFingerprints(for: [unchanged, modified, missing, added, removed])

        #expect(secondBuild.changedFiles(allPaths: [unchanged, modified, missing, added, modified]) ==
            [modified, missing, added, removed])
        #expect(secondBuild.changedFiles(allPaths: []) == Set(previousPaths))
    }
}
#endif
