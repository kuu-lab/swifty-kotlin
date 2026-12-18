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
