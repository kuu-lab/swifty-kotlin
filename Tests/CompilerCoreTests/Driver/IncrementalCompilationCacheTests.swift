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
struct IncrementalCompilationCacheTests {
    private var tempDir: String

    init() {
        tempDir = NSTemporaryDirectory() + "IncrementalCacheTest_\(UUID().uuidString)"
    }

    // MARK: - Init

    @Test
    func testInitSetsPath() {
        let cache = IncrementalCompilationCache(cachePath: "/some/path")
        #expect(cache.cachePath == "/some/path")
    }

    // MARK: - hasPreviousCache

    @Test
    func testHasPreviousCacheReturnsFalseInitially() {
        let cache = IncrementalCompilationCache(cachePath: tempDir)
        #expect(!(cache.hasPreviousCache))
    }

    // MARK: - dependencyGraph

    @Test
    func testDependencyGraphIsNilInitially() {
        let cache = IncrementalCompilationCache(cachePath: tempDir)
        #expect(cache.dependencyGraph == nil)
    }

    // MARK: - loadPreviousState with no files

    @Test
    func testLoadPreviousStateWithNoCacheDir() {
        let cache = IncrementalCompilationCache(cachePath: tempDir)
        cache.loadPreviousState()
        #expect(!(cache.hasPreviousCache))
        #expect(cache.dependencyGraph == nil)
    }

    // MARK: - Save and load round-trip

    @Test
    func testSaveAndLoadRoundTrip() throws {
        let cache = IncrementalCompilationCache(cachePath: tempDir)

        let sourceDir = tempDir + "/src"
        try FileManager.default.createDirectory(atPath: sourceDir, withIntermediateDirectories: true)
        let sourceFile = sourceDir + "/a.kt"
        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)

        cache.computeCurrentFingerprints(for: [sourceFile])

        let graph = DependencyGraph()
        graph.recordProvided(filePath: sourceFile, symbols: ["main"])
        cache.saveState(dependencyGraph: graph)

        let cache2 = IncrementalCompilationCache(cachePath: tempDir)
        cache2.loadPreviousState()
        #expect(cache2.hasPreviousCache)
        #expect(cache2.dependencyGraph != nil)
    }

    // MARK: - changedFiles

    @Test
    func testChangedFilesDetectsNewFile() throws {
        let sourceDir = tempDir + "/src"
        try FileManager.default.createDirectory(atPath: sourceDir, withIntermediateDirectories: true)
        let sourceFile = sourceDir + "/a.kt"
        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)

        let cache = IncrementalCompilationCache(cachePath: tempDir)
        // No previous state loaded — all files are new
        cache.computeCurrentFingerprints(for: [sourceFile])
        let changed = cache.changedFiles(allPaths: [sourceFile])
        #expect(changed.contains(sourceFile))
    }

    @Test
    func testChangedFilesDetectsContentChange() throws {
        let sourceDir = tempDir + "/src"
        try FileManager.default.createDirectory(atPath: sourceDir, withIntermediateDirectories: true)
        let sourceFile = sourceDir + "/a.kt"

        // First build — compute fingerprints from known contents directly
        let contents1 = Data("fun main() {}".utf8)
        let cache1 = IncrementalCompilationCache(cachePath: tempDir)
        // Write file so compute works
        try contents1.write(to: URL(fileURLWithPath: sourceFile))
        cache1.computeCurrentFingerprints(for: [sourceFile])
        let graph = DependencyGraph()
        cache1.saveState(dependencyGraph: graph)

        // Modify the file with different content and ensure mtime changes
        Thread.sleep(forTimeInterval: 0.05)
        let contents2 = Data("fun main() { println(\"changed\") }".utf8)
        try contents2.write(to: URL(fileURLWithPath: sourceFile))

        // Second build
        let cache2 = IncrementalCompilationCache(cachePath: tempDir)
        cache2.loadPreviousState()
        cache2.computeCurrentFingerprints(for: [sourceFile])
        let changed = cache2.changedFiles(allPaths: [sourceFile])
        #expect(changed.contains(sourceFile))
    }

    @Test
    func testChangedFilesDetectsContentChangeWhenMTimeIsUnchanged() throws {
        let sourceDir = tempDir + "/src"
        try FileManager.default.createDirectory(atPath: sourceDir, withIntermediateDirectories: true)
        let sourceFile = sourceDir + "/a.kt"

        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)
        let cache1 = IncrementalCompilationCache(cachePath: tempDir)
        cache1.computeCurrentFingerprints(for: [sourceFile])
        cache1.saveState(dependencyGraph: DependencyGraph())
        let originalMTime = try #require(
            FileManager.default.attributesOfItem(atPath: sourceFile)[.modificationDate] as? Date
        )

        try "fun main() { println(\"changed\") }".write(toFile: sourceFile, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: originalMTime], ofItemAtPath: sourceFile)

        let cache2 = IncrementalCompilationCache(cachePath: tempDir)
        cache2.loadPreviousState()
        cache2.computeCurrentFingerprints(for: [sourceFile])
        let changed = cache2.changedFiles(allPaths: [sourceFile])
        #expect(changed.contains(sourceFile))
    }

    @Test
    func testChangedFilesDetectsRemovedFile() throws {
        let sourceDir = tempDir + "/src"
        try FileManager.default.createDirectory(atPath: sourceDir, withIntermediateDirectories: true)
        let fileA = sourceDir + "/a.kt"
        let fileB = sourceDir + "/b.kt"

        // First build with two files
        try "fun a() {}".write(toFile: fileA, atomically: true, encoding: .utf8)
        try "fun b() {}".write(toFile: fileB, atomically: true, encoding: .utf8)
        let cache1 = IncrementalCompilationCache(cachePath: tempDir)
        cache1.computeCurrentFingerprints(for: [fileA, fileB])
        cache1.saveState(dependencyGraph: DependencyGraph())

        // Second build with only one file
        let cache2 = IncrementalCompilationCache(cachePath: tempDir)
        cache2.loadPreviousState()
        cache2.computeCurrentFingerprints(for: [fileA])
        let changed = cache2.changedFiles(allPaths: [fileA])
        // fileB was in previous build but not in current — should be in changed
        #expect(changed.contains(fileB))
    }

    // MARK: - recompilationSet

    @Test
    func testRecompilationSetReturnsNilWithoutPreviousCache() {
        let cache = IncrementalCompilationCache(cachePath: tempDir)
        let result = cache.recompilationSet(allPaths: ["/a.kt"])
        #expect(result == nil)
    }

    @Test
    func testRecompilationSetReturnsNilWithoutDependencyGraph() throws {
        // Save state with fingerprints but corrupt the deps.json
        let sourceDir = tempDir + "/src"
        try FileManager.default.createDirectory(atPath: sourceDir, withIntermediateDirectories: true)
        let sourceFile = sourceDir + "/a.kt"
        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)

        let cache1 = IncrementalCompilationCache(cachePath: tempDir)
        cache1.computeCurrentFingerprints(for: [sourceFile])
        cache1.saveState(dependencyGraph: DependencyGraph())

        // Corrupt deps.json
        try "invalid".write(toFile: tempDir + "/deps.json", atomically: true, encoding: .utf8)

        let cache2 = IncrementalCompilationCache(cachePath: tempDir)
        cache2.loadPreviousState()
        cache2.computeCurrentFingerprints(for: [sourceFile])
        let result = cache2.recompilationSet(allPaths: [sourceFile])
        #expect(result == nil)
    }

    @Test
    func testRecompilationSetReturnsEmptyWhenNothingChanged() throws {
        let sourceDir = tempDir + "/src"
        try FileManager.default.createDirectory(atPath: sourceDir, withIntermediateDirectories: true)
        let sourceFile = sourceDir + "/a.kt"
        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)

        // First build
        let cache1 = IncrementalCompilationCache(cachePath: tempDir)
        cache1.computeCurrentFingerprints(for: [sourceFile])
        let graph = DependencyGraph()
        graph.recordProvided(filePath: sourceFile, symbols: ["main"])
        cache1.saveState(dependencyGraph: graph)

        // Second build — no changes
        let cache2 = IncrementalCompilationCache(cachePath: tempDir)
        cache2.loadPreviousState()
        cache2.computeCurrentFingerprints(for: [sourceFile])
        let result = cache2.recompilationSet(allPaths: [sourceFile])
        #expect(result != nil)
        #expect(result?.isEmpty == true)
    }

    // MARK: - loadPreviousState with unsupported manifest version

    @Test
    func testLoadPreviousStateIgnoresUnsupportedManifestVersion() throws {
        try FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
        let manifest = "{\"version\": 999, \"fingerprints\": []}"
        try manifest.write(toFile: tempDir + "/manifest.json", atomically: true, encoding: .utf8)
        try secureAndIndex(tempDir)

        let cache = IncrementalCompilationCache(cachePath: tempDir)
        cache.loadPreviousState()
        #expect(!(cache.hasPreviousCache))
    }

    // MARK: - computeCurrentFingerprints with SourceManager

    @Test
    func testComputeCurrentFingerprintsWithSourceManager() throws {
        let sourceDir = tempDir + "/src"
        try FileManager.default.createDirectory(atPath: sourceDir, withIntermediateDirectories: true)
        let sourceFile = sourceDir + "/a.kt"
        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)

        let sm = SourceManager()
        _ = sm.addFile(path: sourceFile, contents: Data("fun main() {}".utf8))

        let cache = IncrementalCompilationCache(cachePath: tempDir)
        cache.computeCurrentFingerprints(for: [sourceFile], sourceManager: sm)
        // File should be considered new (no previous cache)
        let changed = cache.changedFiles(allPaths: [sourceFile])
        #expect(changed.contains(sourceFile))
    }

    @Test
    func testComputeCurrentFingerprintsFallsBackToFileSystemWhenNotInSourceManager() throws {
        let sourceDir = tempDir + "/src"
        try FileManager.default.createDirectory(atPath: sourceDir, withIntermediateDirectories: true)
        let sourceFile = sourceDir + "/a.kt"
        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)

        let sm = SourceManager()
        // Do NOT add the file to SourceManager — force fallback

        let cache = IncrementalCompilationCache(cachePath: tempDir)
        cache.computeCurrentFingerprints(for: [sourceFile], sourceManager: sm)
        let changed = cache.changedFiles(allPaths: [sourceFile])
        #expect(changed.contains(sourceFile))
    }

    // MARK: - restoreCachedOutput

    private func makeRestoreOptions(outputPath: String) -> CompilerOptions {
        CompilerOptions(
            moduleName: "M",
            inputs: [],
            outputPath: outputPath,
            emit: .executable,
            target: TargetTriple.hostDefault()
        )
    }

    private func writeManifest(
        cacheRoot: String,
        buildConfigurationHash: String,
        relativePath: String,
        kind: String = "file"
    ) throws {
        let manifest = """
        {
          "version": 1,
          "fingerprints": [],
          "buildConfigurationHash": "\(buildConfigurationHash)",
          "outputArtifact": {
            "kind": "\(kind)",
            "relativePath": "\(relativePath)"
          }
        }
        """
        try manifest.write(toFile: cacheRoot + "/manifest.json", atomically: true, encoding: .utf8)
    }

    /// Mirrors what `saveState` guarantees before a cache is readable: the
    /// directory is private and every file on disk is covered by the
    /// authenticated integrity index.
    private func secureAndIndex(_ cacheRoot: String) throws {
        #expect(chmod(cacheRoot, 0o700) == 0)
        try #require(IncrementalCacheTrust.writeIntegrityIndex(cachePath: cacheRoot) != nil)
    }

    @Test
    func testRestoreCachedOutputCopiesValidArtifact() throws {
        let cacheRoot = tempDir + "/cache"
        try FileManager.default.createDirectory(atPath: cacheRoot, withIntermediateDirectories: true)

        let options = makeRestoreOptions(outputPath: tempDir + "/out")
        let cache = IncrementalCompilationCache(cachePath: cacheRoot)
        let buildHash = cache.buildConfigurationHash(for: options)

        let relativePath = "artifacts/\(buildHash)/output"
        let artifactDir = cacheRoot + "/artifacts/\(buildHash)"
        try FileManager.default.createDirectory(atPath: artifactDir, withIntermediateDirectories: true)
        let artifactFile = artifactDir + "/output"
        try "cached".write(toFile: artifactFile, atomically: true, encoding: .utf8)

        try writeManifest(cacheRoot: cacheRoot, buildConfigurationHash: buildHash, relativePath: relativePath)
        try secureAndIndex(cacheRoot)

        let cache2 = IncrementalCompilationCache(cachePath: cacheRoot)
        cache2.loadPreviousState()
        let result = cache2.restoreCachedOutput(for: options)
        #expect(result == true)
        #expect(FileManager.default.fileExists(atPath: options.outputPath))
        let content = try String(contentsOfFile: options.outputPath, encoding: .utf8)
        #expect(content == "cached")
    }

    @Test
    func testRestoreCachedWasmExecutableRestoresTheModuleNotAStaleFileAtTheOutputName() throws {
        try FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
        let output = tempDir + "/out"
        let module = output + ".wasm"
        try "stale".write(toFile: output, atomically: true, encoding: .utf8)
        try "module".write(toFile: module, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "M",
            inputs: [],
            outputPath: output,
            emit: .executable,
            target: TargetTriple(arch: "wasm32", vendor: "unknown", os: "wasi", osVersion: nil)
        )
        IncrementalCompilationCache(cachePath: tempDir + "/cache")
            .saveState(dependencyGraph: DependencyGraph(), options: options)
        try FileManager.default.removeItem(atPath: module)

        let cache = IncrementalCompilationCache(cachePath: tempDir + "/cache")
        cache.loadPreviousState()

        #expect(cache.restoreCachedOutput(for: options))
        #expect(try String(contentsOfFile: module, encoding: .utf8) == "module")
        #expect(try String(contentsOfFile: output, encoding: .utf8) == "stale")
    }

    @Test
    func testRestoreCachedOutputRejectsPathTraversal() throws {
        let cacheRoot = tempDir + "/cache"
        let outsideFile = tempDir + "/secret.txt"
        try FileManager.default.createDirectory(atPath: cacheRoot, withIntermediateDirectories: true)
        try "outside".write(toFile: outsideFile, atomically: true, encoding: .utf8)

        let options = makeRestoreOptions(outputPath: tempDir + "/out")
        let cache = IncrementalCompilationCache(cachePath: cacheRoot)
        let buildHash = cache.buildConfigurationHash(for: options)

        try writeManifest(cacheRoot: cacheRoot, buildConfigurationHash: buildHash, relativePath: "../secret.txt")
        try secureAndIndex(cacheRoot)

        let cache2 = IncrementalCompilationCache(cachePath: cacheRoot)
        cache2.loadPreviousState()
        let result = cache2.restoreCachedOutput(for: options)
        #expect(result == false)
        #expect(!FileManager.default.fileExists(atPath: options.outputPath))
    }

    @Test
    func testRestoreCachedOutputRejectsAbsolutePath() throws {
        let cacheRoot = tempDir + "/cache"
        try FileManager.default.createDirectory(atPath: cacheRoot, withIntermediateDirectories: true)

        let options = makeRestoreOptions(outputPath: tempDir + "/out")
        let cache = IncrementalCompilationCache(cachePath: cacheRoot)
        let buildHash = cache.buildConfigurationHash(for: options)

        let secretFile = tempDir + "/absolute_secret.txt"
        try "secret".write(toFile: secretFile, atomically: true, encoding: .utf8)

        try writeManifest(cacheRoot: cacheRoot, buildConfigurationHash: buildHash, relativePath: secretFile)
        try secureAndIndex(cacheRoot)

        let cache2 = IncrementalCompilationCache(cachePath: cacheRoot)
        cache2.loadPreviousState()
        let result = cache2.restoreCachedOutput(for: options)
        #expect(result == false)
        #expect(!FileManager.default.fileExists(atPath: options.outputPath))
    }

    // MARK: - KUU-806 Regression Tests

    @Test
    func testRestoreCachedOutputRejectsIntermediateDirectorySymlink() throws {
        let cacheRoot = tempDir + "/cache"
        let outsideDir = tempDir + "/outside_artifacts"
        try FileManager.default.createDirectory(atPath: outsideDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: cacheRoot, withIntermediateDirectories: true)

        let options = makeRestoreOptions(outputPath: tempDir + "/out")
        let cache = IncrementalCompilationCache(cachePath: cacheRoot)
        let buildHash = cache.buildConfigurationHash(for: options)

        let outsideHashDir = outsideDir + "/\(buildHash)"
        try FileManager.default.createDirectory(atPath: outsideHashDir, withIntermediateDirectories: true)
        let outsideOutput = outsideHashDir + "/output"
        try "outside_secret".write(toFile: outsideOutput, atomically: true, encoding: .utf8)

        let artifactsLink = cacheRoot + "/artifacts"
        try FileManager.default.createSymbolicLink(atPath: artifactsLink, withDestinationPath: outsideDir)

        let relativePath = "artifacts/\(buildHash)/output"
        try writeManifest(cacheRoot: cacheRoot, buildConfigurationHash: buildHash, relativePath: relativePath)

        let cache2 = IncrementalCompilationCache(cachePath: cacheRoot)
        cache2.loadPreviousState()
        let result = cache2.restoreCachedOutput(for: options)
        #expect(result == false)
        #expect(!FileManager.default.fileExists(atPath: options.outputPath))
    }

    @Test
    func testRestoreCachedOutputRejectsBuildHashDirectorySymlink() throws {
        let cacheRoot = tempDir + "/cache"
        let outsideHashDir = tempDir + "/outside_hash_dir"
        try FileManager.default.createDirectory(atPath: outsideHashDir, withIntermediateDirectories: true)

        let options = makeRestoreOptions(outputPath: tempDir + "/out")
        let cache = IncrementalCompilationCache(cachePath: cacheRoot)
        let buildHash = cache.buildConfigurationHash(for: options)

        let outsideOutput = outsideHashDir + "/output"
        try "outside_secret".write(toFile: outsideOutput, atomically: true, encoding: .utf8)

        let artifactsDir = cacheRoot + "/artifacts"
        try FileManager.default.createDirectory(atPath: artifactsDir, withIntermediateDirectories: true)
        let hashLink = artifactsDir + "/\(buildHash)"
        try FileManager.default.createSymbolicLink(atPath: hashLink, withDestinationPath: outsideHashDir)

        let relativePath = "artifacts/\(buildHash)/output"
        try writeManifest(cacheRoot: cacheRoot, buildConfigurationHash: buildHash, relativePath: relativePath)

        let cache2 = IncrementalCompilationCache(cachePath: cacheRoot)
        cache2.loadPreviousState()
        let result = cache2.restoreCachedOutput(for: options)
        #expect(result == false)
        #expect(!FileManager.default.fileExists(atPath: options.outputPath))
    }

    @Test
    func testRestoreCachedOutputRejectsArtifactFileSymlink() throws {
        let cacheRoot = tempDir + "/cache"
        try FileManager.default.createDirectory(atPath: cacheRoot, withIntermediateDirectories: true)
        let outsideSecret = tempDir + "/secret.txt"
        try "outside_secret".write(toFile: outsideSecret, atomically: true, encoding: .utf8)

        let options = makeRestoreOptions(outputPath: tempDir + "/out")
        let cache = IncrementalCompilationCache(cachePath: cacheRoot)
        let buildHash = cache.buildConfigurationHash(for: options)

        let artifactDir = cacheRoot + "/artifacts/\(buildHash)"
        try FileManager.default.createDirectory(atPath: artifactDir, withIntermediateDirectories: true)
        let outputLink = artifactDir + "/output"
        try FileManager.default.createSymbolicLink(atPath: outputLink, withDestinationPath: outsideSecret)

        let relativePath = "artifacts/\(buildHash)/output"
        try writeManifest(cacheRoot: cacheRoot, buildConfigurationHash: buildHash, relativePath: relativePath)

        let cache2 = IncrementalCompilationCache(cachePath: cacheRoot)
        cache2.loadPreviousState()
        let result = cache2.restoreCachedOutput(for: options)
        #expect(result == false)
        #expect(!FileManager.default.fileExists(atPath: options.outputPath))
    }

    @Test
    func testRestoreCachedOutputPreservesDestinationOnRejection() throws {
        let cacheRoot = tempDir + "/cache"
        try FileManager.default.createDirectory(atPath: cacheRoot, withIntermediateDirectories: true)
        let outsideSecret = tempDir + "/secret.txt"
        try "outside_secret".write(toFile: outsideSecret, atomically: true, encoding: .utf8)

        let options = makeRestoreOptions(outputPath: tempDir + "/out")
        try "valid_previous_output".write(toFile: options.outputPath, atomically: true, encoding: .utf8)

        let cache = IncrementalCompilationCache(cachePath: cacheRoot)
        let buildHash = cache.buildConfigurationHash(for: options)

        let artifactDir = cacheRoot + "/artifacts/\(buildHash)"
        try FileManager.default.createDirectory(atPath: artifactDir, withIntermediateDirectories: true)
        let outputLink = artifactDir + "/output"
        try FileManager.default.createSymbolicLink(atPath: outputLink, withDestinationPath: outsideSecret)

        let relativePath = "artifacts/\(buildHash)/output"
        try writeManifest(cacheRoot: cacheRoot, buildConfigurationHash: buildHash, relativePath: relativePath)

        let cache2 = IncrementalCompilationCache(cachePath: cacheRoot)
        cache2.loadPreviousState()
        let result = cache2.restoreCachedOutput(for: options)
        #expect(result == false)
        // Ensure destination was NOT removed or overwritten
        #expect(FileManager.default.fileExists(atPath: options.outputPath))
        let content = try String(contentsOfFile: options.outputPath, encoding: .utf8)
        #expect(content == "valid_previous_output")
    }

    @Test
    func testRestoreCachedOutputRejectsKindMismatchFileExpected() throws {
        let cacheRoot = tempDir + "/cache"
        let options = makeRestoreOptions(outputPath: tempDir + "/out")
        let cache = IncrementalCompilationCache(cachePath: cacheRoot)
        let buildHash = cache.buildConfigurationHash(for: options)

        // Manifest specifies kind: file, but actual filesystem artifact is a directory
        let artifactDir = cacheRoot + "/artifacts/\(buildHash)/output"
        try FileManager.default.createDirectory(atPath: artifactDir, withIntermediateDirectories: true)

        let relativePath = "artifacts/\(buildHash)/output"
        try writeManifest(
            cacheRoot: cacheRoot,
            buildConfigurationHash: buildHash,
            relativePath: relativePath,
            kind: "file"
        )

        let cache2 = IncrementalCompilationCache(cachePath: cacheRoot)
        cache2.loadPreviousState()
        let result = cache2.restoreCachedOutput(for: options)
        #expect(result == false)
        #expect(!FileManager.default.fileExists(atPath: options.outputPath))
    }

    @Test
    func testRestoreCachedOutputRejectsKindMismatchDirectoryExpected() throws {
        let cacheRoot = tempDir + "/cache"
        let options = makeRestoreOptions(outputPath: tempDir + "/out")
        let cache = IncrementalCompilationCache(cachePath: cacheRoot)
        let buildHash = cache.buildConfigurationHash(for: options)

        // Manifest specifies kind: directory, but actual filesystem artifact is a regular file
        let parentDir = cacheRoot + "/artifacts/\(buildHash)"
        try FileManager.default.createDirectory(atPath: parentDir, withIntermediateDirectories: true)
        let artifactFile = parentDir + "/output"
        try "not_a_directory".write(toFile: artifactFile, atomically: true, encoding: .utf8)

        let relativePath = "artifacts/\(buildHash)/output"
        try writeManifest(
            cacheRoot: cacheRoot,
            buildConfigurationHash: buildHash,
            relativePath: relativePath,
            kind: "directory"
        )

        let cache2 = IncrementalCompilationCache(cachePath: cacheRoot)
        cache2.loadPreviousState()
        let result = cache2.restoreCachedOutput(for: options)
        #expect(result == false)
        #expect(!FileManager.default.fileExists(atPath: options.outputPath))
    }

    @Test
    func testRestoreCachedOutputRejectsDirectoryContainingSymlink() throws {
        let cacheRoot = tempDir + "/cache"
        try FileManager.default.createDirectory(atPath: cacheRoot, withIntermediateDirectories: true)
        let outsideSecret = tempDir + "/outside_secret.txt"
        try "outside".write(toFile: outsideSecret, atomically: true, encoding: .utf8)

        let options = makeRestoreOptions(outputPath: tempDir + "/out")
        let cache = IncrementalCompilationCache(cachePath: cacheRoot)
        let buildHash = cache.buildConfigurationHash(for: options)

        // Directory artifact containing an internal symlink
        let artifactDir = cacheRoot + "/artifacts/\(buildHash)/output"
        try FileManager.default.createDirectory(atPath: artifactDir, withIntermediateDirectories: true)
        let linkPath = artifactDir + "/symlink_file"
        try FileManager.default.createSymbolicLink(atPath: linkPath, withDestinationPath: outsideSecret)

        let relativePath = "artifacts/\(buildHash)/output"
        try writeManifest(
            cacheRoot: cacheRoot,
            buildConfigurationHash: buildHash,
            relativePath: relativePath,
            kind: "directory"
        )

        let cache2 = IncrementalCompilationCache(cachePath: cacheRoot)
        cache2.loadPreviousState()
        let result = cache2.restoreCachedOutput(for: options)
        #expect(result == false)
        #expect(!FileManager.default.fileExists(atPath: options.outputPath))
    }

    @Test
    func testRejectsGroupOrOtherWritableCache() throws {
        let cacheRoot = tempDir + "/insecure_cache"
        try FileManager.default.createDirectory(atPath: cacheRoot, withIntermediateDirectories: true)
        chmod(cacheRoot, 0o777)

        let options = makeRestoreOptions(outputPath: tempDir + "/out")
        let cache = IncrementalCompilationCache(cachePath: cacheRoot)
        let buildHash = cache.buildConfigurationHash(for: options)
        try writeManifest(cacheRoot: cacheRoot, buildConfigurationHash: buildHash, relativePath: "artifacts/\(buildHash)/output")

        let cache2 = IncrementalCompilationCache(cachePath: cacheRoot)
        cache2.loadPreviousState()
        #expect(!cache2.hasPreviousCache)
        #expect(cache2.restoreCachedOutput(for: options) == false)
    }

    @Test
    func testRejectsSymlinkedCacheRoot() throws {
        let realCache = tempDir + "/real_cache"
        let symlinkCache = tempDir + "/symlink_cache"
        try FileManager.default.createDirectory(atPath: realCache, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: symlinkCache, withDestinationPath: realCache)

        let options = makeRestoreOptions(outputPath: tempDir + "/out")
        let cache = IncrementalCompilationCache(cachePath: realCache)
        let buildHash = cache.buildConfigurationHash(for: options)
        try writeManifest(cacheRoot: realCache, buildConfigurationHash: buildHash, relativePath: "artifacts/\(buildHash)/output")

        let cache2 = IncrementalCompilationCache(cachePath: symlinkCache)
        cache2.loadPreviousState()
        #expect(!cache2.hasPreviousCache)
        #expect(cache2.restoreCachedOutput(for: options) == false)
    }

    @Test
    func testSaveStateDoesNotFollowSymlinks() throws {
        let cacheRoot = tempDir + "/cache"
        let outsideDir = tempDir + "/outside_dir"
        try FileManager.default.createDirectory(atPath: outsideDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: cacheRoot, withIntermediateDirectories: true)

        let canaryFile = outsideDir + "/important.txt"
        try "canary".write(toFile: canaryFile, atomically: true, encoding: .utf8)

        let artifactsLink = cacheRoot + "/artifacts"
        try FileManager.default.createSymbolicLink(atPath: artifactsLink, withDestinationPath: outsideDir)

        let sourceFile = tempDir + "/main.kt"
        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)

        let options = CompilerOptions(
            moduleName: "M",
            inputs: [sourceFile],
            outputPath: tempDir + "/out",
            emit: .executable,
            target: TargetTriple.hostDefault()
        )
        try "compiled_binary".write(toFile: options.outputPath, atomically: true, encoding: .utf8)

        let cache = IncrementalCompilationCache(cachePath: cacheRoot)
        cache.computeCurrentFingerprints(for: [sourceFile])
        cache.saveState(dependencyGraph: DependencyGraph(), options: options)

        // Ensure outsideDir canary was untouched
        #expect(FileManager.default.fileExists(atPath: canaryFile))
        let canaryContent = try String(contentsOfFile: canaryFile, encoding: .utf8)
        #expect(canaryContent == "canary")
    }

    // MARK: - stdlib manifest hash

    @Test
    func testComputeCurrentFingerprintsIncludesBundledStdlibSources() {
        let sourceManager = SourceManager()
        let userPath = "user.kt"
        let bundledPath = "__bundled_stdlib.kt"
        _ = sourceManager.addFile(path: userPath, contents: Data("fun main() {}".utf8))
        _ = sourceManager.addFile(
            path: bundledPath,
            contents: Data("package kotlin".utf8),
            origin: .bundledStdlib
        )

        let allPaths = sourceManager.fileIDs().map { sourceManager.path(of: $0) }
        let cache = IncrementalCompilationCache(cachePath: tempDir)
        cache.computeCurrentFingerprints(for: allPaths, sourceManager: sourceManager)

        let changed = cache.changedFiles(allPaths: allPaths)
        #expect(changed.contains(userPath))
        #expect(changed.contains(bundledPath))
    }

    @Test
    func testChangedFilesDetectsBundledStdlibContentChange() throws {
        let sourceManager = SourceManager()
        let bundledPath = "__bundled_stdlib.kt"
        _ = sourceManager.addFile(
            path: bundledPath,
            contents: Data("package kotlin".utf8),
            origin: .bundledStdlib
        )

        let allPaths = [bundledPath]
        let cache1 = IncrementalCompilationCache(cachePath: tempDir)
        cache1.computeCurrentFingerprints(for: allPaths, sourceManager: sourceManager)
        cache1.saveState(dependencyGraph: DependencyGraph())

        _ = sourceManager.addFile(
            path: bundledPath,
            contents: Data("package kotlin\nfun foo() {}".utf8),
            origin: .bundledStdlib
        )

        let cache2 = IncrementalCompilationCache(cachePath: tempDir)
        cache2.loadPreviousState()
        cache2.computeCurrentFingerprints(for: allPaths, sourceManager: sourceManager)
        let changed = cache2.changedFiles(allPaths: allPaths)
        #expect(changed.contains(bundledPath))
    }

    @Test
    func testStdlibManifestHashIsStable() {
        let hash1 = BundledStdlib.manifestHash()
        let hash2 = BundledStdlib.manifestHash()
        var expectedHasher = StableFNV1a64.Hasher()
        for (path, contents) in BundledStdlib.bundledStdlibSources() {
            expectedHasher.update(bytes: path.utf8)
            expectedHasher.update(bytes: contents)
        }
        expectedHasher.update(bytes: "__metadata_visibility_v2".utf8)
        expectedHasher.update(bytes: Data())
        expectedHasher.update(bytes: "__metadata_callback_abi_v1".utf8)
        expectedHasher.update(bytes: Data())

        #expect(hash1 == hash2)
        #expect(!hash1.isEmpty)
        #expect(hash1.count == 16)
        #expect(hash1 == expectedHasher.hexString())
    }

    @Test
    func testBuildConfigurationHashIncludesStdlibManifest() {
        let optionsWithStdlib = CompilerOptions(
            moduleName: "M",
            inputs: [],
            outputPath: tempDir + "/out",
            emit: .executable,
            target: TargetTriple.hostDefault(),
            includeStdlib: true
        )
        let optionsWithoutStdlib = CompilerOptions(
            moduleName: "M",
            inputs: [],
            outputPath: tempDir + "/out",
            emit: .executable,
            target: TargetTriple.hostDefault(),
            includeStdlib: false
        )

        let cache = IncrementalCompilationCache(cachePath: tempDir)
        let withStdlibHash = cache.buildConfigurationHash(for: optionsWithStdlib)
        let withoutStdlibHash = cache.buildConfigurationHash(for: optionsWithoutStdlib)
        #expect(withStdlibHash.count == 16)
        #expect(withStdlibHash != withoutStdlibHash)
    }

    @Test
    func testRecompilationSetReturnsNilWhenStdlibManifestChanges() throws {
        let sourceDir = tempDir + "/src"
        try FileManager.default.createDirectory(atPath: sourceDir, withIntermediateDirectories: true)
        let sourceFile = sourceDir + "/a.kt"
        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)

        let optionsWithStdlib = CompilerOptions(
            moduleName: "M",
            inputs: [sourceFile],
            outputPath: tempDir + "/out",
            emit: .executable,
            target: TargetTriple.hostDefault(),
            includeStdlib: true
        )
        let optionsWithoutStdlib = CompilerOptions(
            moduleName: "M",
            inputs: [sourceFile],
            outputPath: tempDir + "/out",
            emit: .executable,
            target: TargetTriple.hostDefault(),
            includeStdlib: false
        )

        let cache1 = IncrementalCompilationCache(cachePath: tempDir)
        cache1.computeCurrentFingerprints(for: [sourceFile])
        let graph = DependencyGraph()
        graph.recordProvided(filePath: sourceFile, symbols: ["main"])
        cache1.saveState(dependencyGraph: graph, options: optionsWithStdlib)

        let cache2 = IncrementalCompilationCache(cachePath: tempDir)
        cache2.loadPreviousState()
        cache2.computeCurrentFingerprints(for: [sourceFile])
        let result = cache2.recompilationSet(allPaths: [sourceFile], options: optionsWithoutStdlib)
        #expect(result == nil)
    }
}
#endif
