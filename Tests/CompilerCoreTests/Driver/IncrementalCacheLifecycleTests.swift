@testable import CompilerCore
import Foundation
import Testing
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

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

        let unmanaged = fixture.basePath + "/incremental-v2/other"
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

    @Test
    func versionedManagedRootDoesNotPruneLegacyNamespaces() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let oldRoot = fixture.basePath + "/incremental/" + String(repeating: "a", count: 64)
        let oldManifest = oldRoot + "/manifest.json"
        let fm = FileManager.default
        try fm.createDirectory(atPath: oldRoot, withIntermediateDirectories: true)
        let oldBytes = Data("old cache".utf8)
        try oldBytes.write(to: URL(fileURLWithPath: oldManifest))
        try fixture.setModificationDate(Date().addingTimeInterval(-31 * 24 * 3600), of: oldManifest)
        let cache = ManagedIncrementalCache(basePath: fixture.basePath, byteLimit: 0)
        try #require(cache.withLock(repairPermissions: true) { rootFD in
            cache.prune(in: rootFD)
        })
        #expect(fixture.exists(fixture.basePath + "/incremental-v2"))
        #expect(try Data(contentsOf: URL(fileURLWithPath: oldManifest)) == oldBytes)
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
            basePath + "/incremental-v2/" + String(repeating: digit, count: 64)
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

@Suite
struct IncrementalBuildConfigurationTests {
    @Test
    func matchesLegacyKeyAcrossManifestSourcesAndOptionalFields() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let env = ["env-v1", "ordered/Z", "ordered/A", "null\u{0}separator"]
        let artifact = directory.appendingPathComponent("stdlib.kklib")
        var options = makeOptions(in: directory)

        func compare(manifestHash: String) throws {
            let legacy = try LegacyConfiguration(options, env: env, manifestHash: manifestHash).hash()
            #expect(IncrementalBuildConfiguration.hash(for: options, environmentFingerprint: env) == legacy)
        }

        try compare(manifestHash: "")
        options.entryPointFQName = "p.run"
        options.target = TargetTriple(arch: "aarch64", vendor: "apple", os: "macosx", osVersion: "13.0")
        options.includeStdlib = true
        options.stdlibProfile = .minimal
        try compare(manifestHash: BundledStdlib.manifestHash(profile: .minimal))
        options.includeStdlib = false
        options.stdlibOnly = true
        try compare(manifestHash: BundledStdlib.manifestHash(profile: .minimal))
        options.stdlibLibraryPath = artifact.path
        try compare(manifestHash: "missing")
        try FileManager.default.createDirectory(at: artifact, withIntermediateDirectories: true)
        let manifest = artifact.appendingPathComponent("manifest.json")
        try Data(#"{"stdlibManifestHash":"first"}"#.utf8).write(to: manifest)
        try compare(manifestHash: "first")
        try Data(#"{"stdlibManifestHash":"replacement"}"#.utf8).write(to: manifest)
        try compare(manifestHash: "replacement")
    }

    @Test
    func restoresLegacyArtifactAndInvalidatesOutputAffectingChanges() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let options = makeOptions(in: directory)
        var env = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: ProcessInfo.processInfo.environment
        )
        if let provider = IncrementalCompilationCache.environmentFingerprintProvider {
            env.append(contentsOf: provider(options))
        }
        let legacy = try LegacyConfiguration(options, env: env, manifestHash: "").hash()
        let cacheRoot = directory.appendingPathComponent("cache")
        let relativePath = "artifacts/\(legacy)/output"
        let artifact = cacheRoot.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: artifact.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cacheRoot.path)
        try Data("legacy output".utf8).write(to: artifact)
        let manifest = """
        {
          "version": 1,
          "fingerprints": [],
          "buildConfigurationHash": "\(legacy)",
          "outputArtifact": {"kind": "file", "relativePath": "\(relativePath)"}
        }
        """
        try Data(manifest.utf8).write(to: cacheRoot.appendingPathComponent("manifest.json"))
        try #require(IncrementalCacheTrust.writeIntegrityIndex(cachePath: cacheRoot.path) != nil)

        let cache = IncrementalCompilationCache(cachePath: cacheRoot.path)
        cache.loadPreviousState()
        var diagnosticsOnly = options
        diagnosticsOnly.frontendFlags += ["no-incremental", "time-phases", "jobs=16", "incremental-stats"]
        #expect(cache.buildConfigurationHash(for: options) == legacy)
        #expect(cache.buildConfigurationHash(for: diagnosticsOnly) == legacy)
        #expect(cache.restoreCachedOutput(for: diagnosticsOnly))
        #expect(try String(contentsOfFile: options.outputPath, encoding: .utf8) == "legacy output")

        let changes: [(String, (inout CompilerOptions) -> Void)] = [
            ("optimization", { $0.optLevel = .O2 }),
            ("debug info", { $0.debugInfo = true }),
            ("entry point", { $0.entryPointFQName = "p.main" }),
            ("profile", { $0.stdlibProfile = .minimal }),
            ("input order", { $0.inputs.reverse() }),
            ("search order", { $0.searchPaths.reverse() }),
            ("library path order", { $0.libraryPaths.reverse() }),
            ("link library order", { $0.linkLibraries.reverse() }),
            ("frontend flag order", { $0.frontendFlags.reverse() }),
            ("frontend flag value", { $0.frontendFlags.append("opt-in=another") }),
            ("IR flag order", { $0.irFlags.reverse() }),
            ("runtime flag order", { $0.runtimeFlags.reverse() }),
        ]
        for (name, change) in changes {
            var changed = options
            change(&changed)
            #expect(cache.buildConfigurationHash(for: changed) != legacy, "\(name)")
            #expect(!cache.restoreCachedOutput(for: changed), "\(name)")
        }
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func makeOptions(in directory: URL) -> CompilerOptions {
        CompilerOptions(
            moduleName: "M/\"\\é\u{2028}\u{0000}",
            inputs: ["z.kt", "é/a.kt"],
            outputPath: directory.appendingPathComponent("output").path,
            emit: .executable,
            searchPaths: [directory.appendingPathComponent("z").path, directory.appendingPathComponent("a").path],
            libraryPaths: ["/nonexistent/z", "/nonexistent/a"],
            linkLibraries: ["z", "a"],
            target: .hostDefault(),
            frontendFlags: [
                "jobs=4", "opt-in=B", "incremental", "opt-in=A", "opt-in=B", "",
                "jobs=\u{0301}", "jobs", "incremental-stats-extra", "time-phases\u{0301}", "\u{0}embedded",
            ],
            irFlags: ["z", "a"],
            runtimeFlags: ["z", "a"],
            includeStdlib: false
        )
    }

    private struct LegacyConfiguration: Encodable {
        struct Target: Encodable {
            let arch: String
            let vendor: String
            let os: String
            let osVersion: String?
        }

        let schemaVersion = IncrementalFrontendState.supportedVersion
        let environmentFingerprint: [String]
        let moduleName: String
        let inputPaths: [String]
        let emit: String
        let searchPaths: [String]
        let libraryPaths: [String]
        let linkLibraries: [String]
        let target: Target
        let optLevel: Int
        let debugInfo: Bool
        let frontendFlags: [String]
        let irFlags: [String]
        let runtimeFlags: [String]
        let stdlibOnly: Bool
        let stdlibLibraryPath: String?
        let stdlibManifestHash: String
        let stdlibProfile: String
        let entryPointFQName: String?

        init(_ options: CompilerOptions, env: [String], manifestHash: String) {
            environmentFingerprint = env
            moduleName = options.moduleName
            inputPaths = options.inputs
            emit = options.emit.rawValue
            searchPaths = options.effectiveLibrarySearchPaths
            libraryPaths = options.libraryPaths
            linkLibraries = options.linkLibraries
            target = Target(
                arch: options.target.arch, vendor: options.target.vendor,
                os: options.target.os, osVersion: options.target.osVersion
            )
            optLevel = options.optLevel.rawValue
            debugInfo = options.debugInfo
            frontendFlags = options.frontendFlags.filter {
                $0 != "incremental" && $0 != "no-incremental" && $0 != "incremental-stats"
                    && $0 != "time-phases" && !$0.hasPrefix("jobs=")
            }
            irFlags = options.irFlags
            runtimeFlags = options.runtimeFlags
            stdlibOnly = options.stdlibOnly
            stdlibLibraryPath = options.stdlibLibraryPath
            stdlibManifestHash = manifestHash
            stdlibProfile = options.stdlibProfile.rawValue
            entryPointFQName = options.entryPointFQName
        }

        func hash() throws -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return StableFNV1a64.hex(String(decoding: try encoder.encode(self), as: UTF8.self))
        }
    }
}

#if canImport(Testing)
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

@Suite
struct ContainedIntegrityIndexWriterTests {
    @Test
    func writesSortedIndexWithoutFollowingLinksAndRejectsUnsafeTree() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let nested = root.appendingPathComponent("nested")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        defer { try? fm.removeItem(at: root) }
        let a = nested.appendingPathComponent("a")
        let z = root.appendingPathComponent("z")
        try Data("a".utf8).write(to: a)
        try Data("z".utf8).write(to: z)
        try fm.createSymbolicLink(at: root.appendingPathComponent("alias"), withDestinationURL: nested)
        try fm.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: z)
        let key = Data(repeating: 0x19, count: 32)
        let expected = ["nested/a": FileFingerprint.sha256Hex(Data("a".utf8)),
                        "z": FileFingerprint.sha256Hex(Data("z".utf8))]
        let indexURL = root.appendingPathComponent(IncrementalCacheTrust.integrityIndexName)
        #expect(IncrementalCacheTrust.writeIntegrityIndex(cachePath: root.path, key: key) == expected)
        #expect(IncrementalCacheTrust.readIntegrityIndex(cachePath: root.path, key: key) == expected)
        let first = try Data(contentsOf: indexURL)
        let object = try #require(JSONSerialization.jsonObject(with: first) as? [String: Any])
        let entries = try #require(object["entries"] as? [[String: String]])
        #expect(entries.compactMap { $0["path"] } == ["nested/a", "z"])
        #expect(IncrementalCacheTrust.writeIntegrityIndex(cachePath: root.path, key: key) == expected)
        #expect(try Data(contentsOf: indexURL) == first)

        try fm.setAttributes([.posixPermissions: 0o666], ofItemAtPath: a.path)
        #expect(IncrementalCacheTrust.writeIntegrityIndex(cachePath: root.path, key: key) == nil)
        #expect(try Data(contentsOf: indexURL) == first)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: a.path)
        try fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: nested.path)
        #expect(IncrementalCacheTrust.writeIntegrityIndex(cachePath: root.path, key: key) == nil)
        #expect(try Data(contentsOf: indexURL) == first)
    }

    @Test
    func publicationUsesHeldRootAfterPathReplacementAndFreshCursorEachTime() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = base.appendingPathComponent("cache"), moved = base.appendingPathComponent("moved")
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: base) }
        try Data("old".utf8).write(to: root.appendingPathComponent("artifact"))
        let fd = try #require(CacheSecurity.openSafeDirectory(at: root.path, allowCreate: false))
        defer { _ = close(fd) }
        try fm.moveItem(at: root, to: moved)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        try Data("new".utf8).write(to: root.appendingPathComponent("artifact"))
        let key = Data(repeating: 0x27, count: 32)
        let expected = ["artifact": FileFingerprint.sha256Hex(Data("old".utf8))]
        for _ in 0..<2 {
            #expect(IncrementalCacheTrust.writeIntegrityIndex(in: fd, key: key) == expected)
        }
        #expect(IncrementalCacheTrust.readIntegrityIndex(cachePath: moved.path, key: key) == expected)
        #expect(!fm.fileExists(atPath: root.appendingPathComponent(IncrementalCacheTrust.integrityIndexName).path))
    }
}
