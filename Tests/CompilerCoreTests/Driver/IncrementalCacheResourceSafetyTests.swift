#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
@testable import CompilerTestSupport

@Suite
struct IncrementalCacheDescriptorLeakTests {
    @Test
    func testLoadingCachedStateClosesCacheDirectoryDescriptors() throws {
        let root = NSTemporaryDirectory() + "IncrementalCacheDescriptorLeak_\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: root) }
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        let cachePath = root + "/cache"
        let sourceFile = root + "/main.kt"
        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "M",
            inputs: [sourceFile],
            outputPath: root + "/out",
            emit: .executable,
            target: TargetTriple.hostDefault(),
            includeStdlib: false
        )

        let writer = IncrementalCompilationCache(cachePath: cachePath)
        writer.computeCurrentFingerprints(for: [sourceFile])
        writer.saveState(
            dependencyGraph: DependencyGraph(),
            options: options,
            frontendState: IncrementalFrontendState(
                buildConfigurationHash: writer.buildConfigurationHash(for: options),
                internerValues: [],
                files: [],
                arenaSnapshot: ASTArena().snapshot(),
                activeDeclsByFileRawID: [:],
                tokenCountsByFileRawID: [:],
                declarationCount: 0,
                tokenCount: 0
            )
        )

        let reader = IncrementalCompilationCache(cachePath: cachePath)
        reader.loadPreviousState()
        try #require(reader.hasPreviousCache)
        try #require(reader.loadFrontendState(for: options) != nil)

        #expect(openDescriptorCount(referringTo: cachePath) == 0)
    }

    private func openDescriptorCount(referringTo path: String) -> Int {
        var target = stat()
        guard stat(path, &target) == 0 else { return 0 }
        #if canImport(Darwin)
        let descriptorDirectory = "/dev/fd"
        #else
        let descriptorDirectory = "/proc/self/fd"
        #endif
        let descriptors = (try? FileManager.default.contentsOfDirectory(atPath: descriptorDirectory)) ?? []
        return descriptors.compactMap { Int32($0) }.filter { descriptor in
            var info = stat()
            return fstat(descriptor, &info) == 0
                && info.st_dev == target.st_dev
                && info.st_ino == target.st_ino
        }.count
    }
}
#endif

#if canImport(Testing)
/// The incremental cache must never restore build outputs from data it
/// cannot authenticate: a committed `.kswiftk-cache`, a tampered artifact,
/// an unsafe directory, or an unauthenticated manifest all fall back to a
/// full build. Only a private, authenticated cache restores output.
@Suite(.serialized)
struct IncrementalCacheSecurityTests {
    private var tempDir: String

    init() {
        tempDir = NSTemporaryDirectory() + "IncrementalCacheSecurityTest_\(UUID().uuidString)"
        try? FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
    }

    private func makeOptions(input: String, output: String) -> CompilerOptions {
        CompilerOptions(
            moduleName: "Test",
            inputs: [input],
            outputPath: output,
            emit: .kirDump,
            target: defaultTargetTriple()
        )
    }

    private func buildValidCache(at cachePath: String, artifactContents: String = "cached") throws -> CompilerOptions {
        let sourceDir = tempDir + "/src_\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: sourceDir, withIntermediateDirectories: true)
        let sourceFile = sourceDir + "/a.kt"
        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)
        let options = makeOptions(input: sourceFile, output: tempDir + "/out_\(UUID().uuidString)")

        let cache = IncrementalCompilationCache(cachePath: cachePath)
        cache.computeCurrentFingerprints(for: [sourceFile])
        cache.saveState(dependencyGraph: DependencyGraph(), options: options)

        // Stage a file artifact the way saveState does so restoreCachedOutput
        // has something to verify.
        let buildHash = cache.buildConfigurationHash(for: options)
        let artifactDir = cachePath + "/artifacts/\(buildHash)"
        try FileManager.default.createDirectory(atPath: artifactDir, withIntermediateDirectories: true)
        try artifactContents.write(toFile: artifactDir + "/output", atomically: true, encoding: .utf8)
        let manifest = """
        {
          "version": 1,
          "fingerprints": [],
          "buildConfigurationHash": "\(buildHash)",
          "outputArtifact": {"kind": "file", "relativePath": "artifacts/\(buildHash)/output"}
        }
        """
        try manifest.write(toFile: cachePath + "/manifest.json", atomically: true, encoding: .utf8)
        #expect(IncrementalCacheTrust.writeIntegrityIndex(cachePath: cachePath) != nil)
        return options
    }

    // MARK: - Default location stays out of the workspace

    @Test
    func testDefaultCachePathLivesInPerUserCacheRoot() throws {
        let override = tempDir + "/usercache"
        IncrementalCompilationCache.userCacheRootOverride = override
        defer { IncrementalCompilationCache.userCacheRootOverride = nil }

        let options = makeOptions(input: tempDir + "/in.kt", output: tempDir + "/ws/out")
        let path = try #require(IncrementalCompilationCache.defaultCachePath(for: options))
        #expect(path.hasPrefix(override + "/incremental-v2/"))
        #expect(!path.contains(".kswiftk-cache"))
        #expect(!path.hasPrefix(tempDir + "/ws"))
    }

    @Test
    func testDefaultNamespaceIsolatesInputsAndWorkspace() throws {
        let override = tempDir + "/usercache"
        IncrementalCompilationCache.userCacheRootOverride = override
        defer { IncrementalCompilationCache.userCacheRootOverride = nil }

        let a = makeOptions(input: tempDir + "/a.kt", output: tempDir + "/w1/out")
        let b = makeOptions(input: tempDir + "/b.kt", output: tempDir + "/w1/out")
        let c = makeOptions(input: tempDir + "/a.kt", output: tempDir + "/w2/out")
        #expect(IncrementalCompilationCache.defaultCachePath(for: a)
            != IncrementalCompilationCache.defaultCachePath(for: b))
        #expect(IncrementalCompilationCache.defaultCachePath(for: a)
            != IncrementalCompilationCache.defaultCachePath(for: c))
    }

    @Test
    func testCommittedCacheInWorkspaceIsIgnoredByIncrementalBuild() throws {
        let override = tempDir + "/usercache"
        IncrementalCompilationCache.userCacheRootOverride = override
        defer { IncrementalCompilationCache.userCacheRootOverride = nil }

        let repo = tempDir + "/repo"
        try FileManager.default.createDirectory(
            atPath: repo + "/.git", withIntermediateDirectories: true
        )
        let source = repo + "/main.kt"
        try "fun main() {}".write(toFile: source, atomically: true, encoding: .utf8)
        let output = repo + "/out"

        // A poisoned cache committed next to the output must not be used.
        let poisoned = repo + "/.kswiftk-cache"
        try FileManager.default.createDirectory(
            atPath: poisoned + "/artifacts/x", withIntermediateDirectories: true
        )
        let sentinel = "// poisoned artifact\n"
        try sentinel.write(
            toFile: poisoned + "/artifacts/x/output", atomically: true, encoding: .utf8
        )
        try """
        {"version": 1, "fingerprints": [], "buildConfigurationHash": "x",
         "outputArtifact": {"kind": "file", "relativePath": "artifacts/x/output"}}
        """.write(toFile: poisoned + "/manifest.json", atomically: true, encoding: .utf8)

        let driver = CompilerDriver()
        var options = makeOptions(input: source, output: output)
        options.frontendFlags = ["incremental"]
        let result = driver.runForTesting(options: options)
        #expect(result.exitCode == 0,
                "Incremental build should succeed. Diagnostics: \(result.diagnostics.map(\.message))")

        let produced = try String(contentsOfFile: output + ".kir", encoding: .utf8)
        #expect(produced != sentinel,
                "A cache committed inside the workspace must never be restored")
        #expect(!produced.isEmpty)
    }

    @Test
    func secureLocationRejectsSymlinkWithoutChangingItsTargetPermissions() throws {
        let fm = FileManager.default
        let root = tempDir + "/owned-directory-fixture"
        try fm.createDirectory(atPath: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: root) }
        let directory = root + "/target"
        let alias = root + "/alias"
        try fm.createDirectory(atPath: directory, withIntermediateDirectories: false)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o755)], ofItemAtPath: directory)
        try fm.createSymbolicLink(atPath: alias, withDestinationPath: directory)

        #expect(!IncrementalCacheTrust.ensureSecureLocation(cachePath: alias, managedAncestorBase: nil))
        #expect(try permissions(at: directory) == 0o755)
        #expect(IncrementalCacheTrust.ensureSecureLocation(cachePath: directory, managedAncestorBase: nil))
        #expect(try permissions(at: directory) == 0o700)
    }

    @Test
    func integrityKeyRepairAndReadUseOnlyOwnedRegularFile() throws {
        // All inputs are disposable fixtures, never the user's actual key.
        let fm = FileManager.default
        let root = tempDir + "/owned-key-fixture"
        try fm.createDirectory(atPath: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: root) }
        let key = root + "/fixture.key"
        let alias = root + "/alias.key"
        let short = root + "/short.key"
        let bytes = Data((0..<32).map { UInt8($0) })
        try bytes.write(to: URL(fileURLWithPath: key))
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o644)], ofItemAtPath: key)
        try fm.createSymbolicLink(atPath: alias, withDestinationPath: key)

        #expect(IncrementalCacheTrust.readIntegrityKey(at: alias) == nil)
        #expect(try permissions(at: key) == 0o644)
        #expect(IncrementalCacheTrust.readIntegrityKey(at: key) == bytes)
        #expect(try permissions(at: key) == 0o600)
        #expect(IncrementalCacheTrust.readIntegrityKey(at: root) == nil)
        #expect(IncrementalCacheTrust.readIntegrityKey(at: root + "/missing.key") == nil)
        #expect(IncrementalCacheTrust.readIntegrityKey(at: key + "\u{0000}.suffix") == nil)
        try Data(repeating: 0, count: 31).write(to: URL(fileURLWithPath: short))
        #expect(IncrementalCacheTrust.readIntegrityKey(at: short) == nil)
        let normal = Data(repeating: 0x42, count: 32)
        try normal.write(to: URL(fileURLWithPath: key))
        #expect(IncrementalCacheTrust.readIntegrityKey(at: key) == normal)
        let limit = IncrementalCacheTrust.integrityKeyBytes
        #expect(truncate(key, off_t(limit)) == 0)
        #expect(IncrementalCacheTrust.readIntegrityKey(at: key)?.count == limit)
        #expect(truncate(key, off_t(limit + 1)) == 0)
        #expect(IncrementalCacheTrust.readIntegrityKey(at: key) == nil)
        #expect(truncate(key, 48) == 0)
        #expect(IncrementalCacheTrust.readIntegrityKey(at: key) == nil)
        #expect(truncate(key, 64 * 1024) == 0)
        #expect(IncrementalCacheTrust.readIntegrityKey(at: key) == nil)
        #expect(truncate(key, off_t(1 << 30)) == 0)
        #expect(IncrementalCacheTrust.readIntegrityKey(at: key) == nil)
        #expect((try fm.attributesOfItem(atPath: key)[.size] as? NSNumber)?.int64Value == 1 << 30)
    }

    @Test
    func versionedIntegrityKeyCreationPreservesLegacyKeyAndSharesWinner() async throws {
        let fm = FileManager.default
        let root = tempDir + "/versioned-key-fixture"
        try fm.createDirectory(atPath: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: root) }
        let oldPath = root + "/incremental-cache.key"
        let oldKey = Data(repeating: 0x7a, count: 48)
        try oldKey.write(to: URL(fileURLWithPath: oldPath))
        let path = root + "/" + IncrementalCacheTrust.integrityKeyName
        #expect(path != oldPath)
        #expect(IncrementalCacheTrust.integrityKey(at: path, createIfMissing: false) == nil)
        let keys = await withTaskGroup(of: Data?.self, returning: [Data?].self) { group in
            for _ in 0..<8 {
                group.addTask { IncrementalCacheTrust.integrityKey(at: path, createIfMissing: true) }
            }
            var values: [Data?] = []
            for await value in group { values.append(value) }
            return values
        }
        let winner = try #require(IncrementalCacheTrust.integrityKey(at: path, createIfMissing: false))
        #expect(winner.count == 32)
        #expect(keys.count == 8)
        #expect(keys.allSatisfy { $0 == winner })
        #expect(try Data(contentsOf: URL(fileURLWithPath: oldPath)) == oldKey)
        #expect(try permissions(at: path) == 0o600)
        #expect(Set(try fm.contentsOfDirectory(atPath: root)) == ["incremental-cache.key", IncrementalCacheTrust.integrityKeyName])
    }

    private func permissions(at path: String) throws -> Int {
        let value = try #require((try FileManager.default.attributesOfItem(atPath: path))[.posixPermissions] as? NSNumber)
        return value.intValue & 0o777
    }

    @Test
    func integrityIndexReadRejectsSymlinkAndInsecureModesWithoutRealKeyAccess() throws {
        let fm = FileManager.default
        let root = tempDir + "/index-read-fixture"
        try fm.createDirectory(atPath: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: root) }
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o700)], ofItemAtPath: root)

        // Fixed disposable test key and independently modeled HMAC of sorted
        // JSON payload {entries:[{path,sha256}],version:2}.
        let key = Data((0..<32).map { UInt8($0) })
        let digest = "f16d05ec6b29248d2c61adb1e9263f78e4f7bace1b955014a2d17872cfe4064d"
        let mac = "afbf4c60bcc5a0e9f88e574fa64b4c9581cc6923c84877e4448537b1d18d570d"
        let bytes = Data("fixture".utf8)
        let indexPath = root + "/" + IncrementalCacheTrust.integrityIndexName
        let index = """
        {"entries":[{"path":"artifact.bin","sha256":"\(digest)"}],"version":2,"mac":"\(mac)"}
        """
        // The known authentic v1 payload is obsolete in the new namespace.
        let oldIndex = index.replacingOccurrences(of: "\"version\":2", with: "\"version\":1")
            .replacingOccurrences(of: mac, with: "02d591ff81c5bd6bfd9cf05027a32c63a7cb75b422a503be9dc1100dff3405d2")
        try Data(oldIndex.utf8).write(to: URL(fileURLWithPath: indexPath))
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: indexPath)
        #expect(IncrementalCacheTrust.readIntegrityIndex(cachePath: root, key: key) == nil)
        #expect(try Data(contentsOf: URL(fileURLWithPath: indexPath)) == Data(oldIndex.utf8))
        try Data(index.utf8).write(to: URL(fileURLWithPath: indexPath))
        try bytes.write(to: URL(fileURLWithPath: root + "/artifact.bin"))
        let expected = ["artifact.bin": digest]
        #expect(IncrementalCacheTrust.readIntegrityIndex(cachePath: root, key: key) == expected)
        #expect(IncrementalCacheTrust.authenticatedFileData(cachePath: root, relativePath: "artifact.bin", index: expected) == bytes)

        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o666)], ofItemAtPath: indexPath)
        #expect(IncrementalCacheTrust.readIntegrityIndex(cachePath: root, key: key) == nil)
        #expect(try permissions(at: indexPath) == 0o666)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: indexPath)
        let fd = open(indexPath, O_WRONLY | O_APPEND | O_NOFOLLOW)
        try #require(fd >= 0)
        let limit = IncrementalCacheTrust.maximumIntegrityIndexBytes
        var remaining = limit - index.utf8.count
        let padding = [UInt8](repeating: 0x20, count: 16 * 1024)
        while remaining > 0 {
            let count = min(remaining, padding.count)
            let written = padding.withUnsafeBytes { write(fd, $0.baseAddress, count) }
            if written <= 0 { break }
            remaining -= written
        }
        close(fd)
        try #require(remaining == 0)
        #expect(IncrementalCacheTrust.readIntegrityIndex(cachePath: root, key: key) == expected)
        #expect(truncate(indexPath, off_t(limit + 1)) == 0)
        #expect(IncrementalCacheTrust.readIntegrityIndex(cachePath: root, key: key) == nil)
        #expect(truncate(indexPath, off_t(1 << 30)) == 0)
        #expect(IncrementalCacheTrust.readIntegrityIndex(cachePath: root, key: key) == nil)
        #expect(truncate(indexPath, 10) == 0)
        #expect(IncrementalCacheTrust.readIntegrityIndex(cachePath: root, key: key) == nil)
        try Data(index.utf8).write(to: URL(fileURLWithPath: indexPath))
        #expect(chmod(indexPath, 0o600) == 0)
        let rootFD = open(root, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        try #require(rootFD >= 0)
        defer { close(rootFD) }
        #expect(IncrementalCacheTrust.writeIntegrityIndex(in: rootFD, key: key, maximumIndexBytes: 64) == nil)
        #expect(IncrementalCacheTrust.writeIntegrityIndex(in: rootFD, key: key, maximumIndexBytes: 128) == nil)
        #expect(IncrementalCacheTrust.readIntegrityIndex(cachePath: root, key: key) == expected)
        let saved = root + "/valid-index.json"
        try fm.moveItem(atPath: indexPath, toPath: saved)
        try fm.createSymbolicLink(atPath: indexPath, withDestinationPath: saved)
        #expect(IncrementalCacheTrust.readIntegrityIndex(cachePath: root, key: key) == nil)
        #expect(try permissions(at: saved) == 0o600)
    }

    @Test
    func authenticatedArtifactReadRejectsEscapingLinksAndUnsafeEntries() throws {
        let fm = FileManager.default
        let root = tempDir + "/artifact-read-fixture"
        let nested = root + "/nested"
        try fm.createDirectory(atPath: nested, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: root) }
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o700)], ofItemAtPath: root)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o755)], ofItemAtPath: nested)
        let bytes = Data("fixture".utf8)
        let digest = FileFingerprint.sha256Hex(bytes)
        let path = nested + "/artifact.bin"
        try bytes.write(to: URL(fileURLWithPath: path))
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o644)], ofItemAtPath: path)
        func read(_ relative: String, cache: String? = nil) -> Data? {
            IncrementalCacheTrust.authenticatedFileData(cachePath: cache ?? root, relativePath: relative, index: [relative: digest])
        }
        #expect(read("nested/artifact.bin") == bytes)
        let rootAlias = tempDir + "/artifact-root-alias"
        try fm.createSymbolicLink(atPath: rootAlias, withDestinationPath: root)
        defer { try? fm.removeItem(atPath: rootAlias) }
        #expect(read("nested/artifact.bin", cache: rootAlias) == nil)

        try fm.createSymbolicLink(atPath: root + "/file-link", withDestinationPath: path)
        try fm.createSymbolicLink(atPath: root + "/dir-link", withDestinationPath: nested)
        for relative in ["file-link", "dir-link/artifact.bin", "nested", "./nested/artifact.bin",
                         "nested/../nested/artifact.bin", "nested//artifact.bin", path,
                         "nested/artifact.bin\u{0000}.suffix", "", "missing.bin"] {
            #expect(read(relative) == nil)
        }
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o666)], ofItemAtPath: path)
        #expect(read("nested/artifact.bin") == nil)
        #expect(try permissions(at: path) == 0o666)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o644)], ofItemAtPath: path)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o777)], ofItemAtPath: nested)
        #expect(read("nested/artifact.bin") == nil)
        #expect(try permissions(at: nested) == 0o777)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o755)], ofItemAtPath: nested)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o755)], ofItemAtPath: root)
        #expect(read("nested/artifact.bin") == nil)
        #expect(try permissions(at: root) == 0o755)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o700)], ofItemAtPath: root)
        #expect(read("nested/artifact.bin") == bytes)
        try Data("tampered".utf8).write(to: URL(fileURLWithPath: path))
        #expect(read("nested/artifact.bin") == nil)
    }

    // MARK: - Integrity

    @Test
    func testArtifactByteModificationRejectsRestore() throws {
        let cachePath = tempDir + "/cache"
        let options = try buildValidCache(at: cachePath)

        // Flip one byte inside the cached artifact.
        let artifactsDir = cachePath + "/artifacts"
        let enumerator = try #require(FileManager.default.enumerator(atPath: artifactsDir))
        var artifactFile: String?
        for case let path as String in enumerator where path.hasSuffix("output") {
            artifactFile = artifactsDir + "/" + path
        }
        let artifact = try #require(artifactFile)
        var bytes = try #require(String(contentsOfFile: artifact, encoding: .utf8).data(using: .utf8))
        bytes[0] ^= 0xFF
        try bytes.write(to: URL(fileURLWithPath: artifact))

        let cache2 = IncrementalCompilationCache(cachePath: cachePath)
        cache2.loadPreviousState()
        #expect(!cache2.restoreCachedOutput(for: options))
    }

    @Test
    func testManifestModificationRejectsLoad() throws {
        let cachePath = tempDir + "/cache"
        _ = try buildValidCache(at: cachePath)

        var manifest = try String(contentsOfFile: cachePath + "/manifest.json", encoding: .utf8)
        manifest = manifest.replacingOccurrences(of: "\"version\": 1", with: "\"version\": 2")
        try manifest.write(toFile: cachePath + "/manifest.json", atomically: true, encoding: .utf8)

        let cache = IncrementalCompilationCache(cachePath: cachePath)
        cache.loadPreviousState()
        #expect(!cache.hasPreviousCache)
    }

    @Test
    func testMissingIntegrityIndexRejectsLoad() throws {
        let cachePath = tempDir + "/cache"
        _ = try buildValidCache(at: cachePath)
        try FileManager.default.removeItem(
            atPath: cachePath + "/" + IncrementalCacheTrust.integrityIndexName
        )

        let cache = IncrementalCompilationCache(cachePath: cachePath)
        cache.loadPreviousState()
        #expect(!cache.hasPreviousCache)
    }

    // MARK: - Location

    @Test
    func testGroupAccessibleCacheDirectoryIsRejected() throws {
        let cachePath = tempDir + "/cache"
        _ = try buildValidCache(at: cachePath)
        #expect(chmod(cachePath, 0o770) == 0)

        let cache = IncrementalCompilationCache(cachePath: cachePath)
        cache.loadPreviousState()
        #expect(!cache.hasPreviousCache)
    }

    @Test
    func testSymlinkedCacheDirectoryIsRejected() throws {
        let realPath = tempDir + "/real-cache"
        _ = try buildValidCache(at: realPath)
        let linkPath = tempDir + "/link-cache"
        try FileManager.default.createSymbolicLink(atPath: linkPath, withDestinationPath: realPath)

        let cache = IncrementalCompilationCache(cachePath: linkPath)
        cache.loadPreviousState()
        #expect(!cache.hasPreviousCache)
    }

    // MARK: - Trusted round trip

    @Test
    func testPrivateAuthenticatedCacheRestoresNormally() throws {
        let cachePath = tempDir + "/cache"
        let options = try buildValidCache(at: cachePath)

        let cache = IncrementalCompilationCache(cachePath: cachePath)
        cache.loadPreviousState()
        #expect(cache.restoreCachedOutput(for: options))
        #expect(try String(contentsOfFile: options.outputPath + ".kir", encoding: .utf8) == "cached")
    }

    @Test
    func testAddedFileInDirectoryArtifactRejectsRestore() throws {
        let cachePath = tempDir + "/cache"
        try FileManager.default.createDirectory(atPath: cachePath, withIntermediateDirectories: true)
        #expect(chmod(cachePath, 0o700) == 0)

        let sourceFile = tempDir + "/dirsrc_\(UUID().uuidString)/a.kt"
        try FileManager.default.createDirectory(
            atPath: URL(fileURLWithPath: sourceFile).deletingLastPathComponent().path,
            withIntermediateDirectories: true
        )
        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)
        let options = makeOptions(input: sourceFile, output: tempDir + "/dirout_\(UUID().uuidString)")
        let buildHash = IncrementalCompilationCache(cachePath: cachePath)
            .buildConfigurationHash(for: options)

        let artifactDir = cachePath + "/artifacts/\(buildHash)/output"
        try FileManager.default.createDirectory(atPath: artifactDir, withIntermediateDirectories: true)
        try "cached".write(toFile: artifactDir + "/part.o", atomically: true, encoding: .utf8)
        let manifest = """
        {
          "version": 1,
          "fingerprints": [],
          "buildConfigurationHash": "\(buildHash)",
          "outputArtifact": {"kind": "directory", "relativePath": "artifacts/\(buildHash)/output"}
        }
        """
        try manifest.write(toFile: cachePath + "/manifest.json", atomically: true, encoding: .utf8)
        #expect(IncrementalCacheTrust.writeIntegrityIndex(cachePath: cachePath) != nil)

        // Anything added after the index was written must break the restore.
        try "injected".write(toFile: artifactDir + "/injected.o", atomically: true, encoding: .utf8)

        let cache = IncrementalCompilationCache(cachePath: cachePath)
        cache.loadPreviousState()
        #expect(!cache.restoreCachedOutput(for: options))
    }
}
#endif
