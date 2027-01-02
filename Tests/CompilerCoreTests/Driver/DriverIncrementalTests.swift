#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct DriverIncrementalTests {
    private var tempDir: String
    private var outputPath: String

    init() {
        tempDir = NSTemporaryDirectory() + "DriverIncrementalTest_\(UUID().uuidString)"
        try? FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
        outputPath = tempDir + "/output"
    }

    private func makeDriver() -> CompilerDriver {
        CompilerDriver()
    }

    private func kirOutputPath() -> String {
        outputPath + ".kir"
    }

    private func cachedOutputArtifactPath(in cachePath: String) throws -> String {
        let artifactsPath = cachePath + "/artifacts"
        let enumerator = try #require(FileManager.default.enumerator(atPath: artifactsPath))
        for case let path as String in enumerator where URL(fileURLWithPath: path).lastPathComponent == "output" {
            let output = artifactsPath + "/" + path
            var isDirectory = ObjCBool(false)
            if FileManager.default.fileExists(atPath: output, isDirectory: &isDirectory), !isDirectory.boolValue {
                return output
            }
        }
        Issue.record("Expected cached output artifact under \(artifactsPath)"); return artifactsPath + "/missing"
    }

    // MARK: - time-phases flag

    @Test
    func testTimePhasesFlagEnablesPhaseTimer() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let driver = makeDriver()
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: [path],
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: ["time-phases"],
                includeStdlib: false
            )
            let result = driver.runForTesting(options: options)
            #expect(result.exitCode == 0,
                           "KIR dump with time-phases should succeed. Diagnostics: \(result.diagnostics.map(\.message))")
        }
    }

    // MARK: - incremental flag

    @Test
    func testLombokSnapshotFingerprintTracksOrderAndIgnoredInputs() throws {
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        let fm = FileManager.default
        let first = tempDir + "/first.config"
        let second = tempDir + "/second.config"
        let missing = tempDir + "/missing.config"
        let link = tempDir + "/link.config"
        let oversized = tempDir + "/oversized.config"
        let invalid = tempDir + "/invalid.config"
        try "lombok.getter.noIsPrefix = true \n".write(toFile: first, atomically: true, encoding: .utf8)
        try "lombok.getter.noIsPrefix = false\n".write(toFile: second, atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(atPath: link, withDestinationPath: first)
        try Data(repeating: 0x61, count: 1024 * 1024 + 1).write(to: URL(fileURLWithPath: oversized))
        try Data([0xff]).write(to: URL(fileURLWithPath: invalid))

        let paths = [first, second, missing, link, oversized, invalid, first + "\0suffix"]
        let before = try #require(LombokConfigSnapshot.capture(paths: paths))
        #expect(before.contents == [
            "lombok.getter.noIsPrefix = true \n", "lombok.getter.noIsPrefix = false\n",
            nil, nil, nil, nil, nil,
        ])
        #expect(LombokConfigSnapshot.capture(paths: paths) == before)
        let reverse = try #require(LombokConfigSnapshot.capture(paths: Array(paths.reversed())))
        #expect(reverse.fingerprintParts != before.fingerprintParts)
        #expect(LombokConfigSnapshot.capture(paths: [first], maximumBytes: 1) == nil)
        try Data().write(to: URL(fileURLWithPath: missing))
        let becameValid = try #require(LombokConfigSnapshot.capture(paths: paths))
        #expect(becameValid.contents[2] == "")
        #expect(becameValid.fingerprintParts != before.fingerprintParts)

        // Memoized build keys must change for same-path content replacement.
        var options = CompilerOptions(
            moduleName: "LombokSnapshot", inputs: [], outputPath: outputPath,
            emit: .kirDump, target: defaultTargetTriple(), includeStdlib: false
        )
        options.lombokConfigSnapshot = before
        let cache = IncrementalCompilationCache(cachePath: tempDir + "/cache")
        let hashBefore = cache.buildConfigurationHash(for: options)
        options.lombokConfigSnapshot = becameValid
        let hashValid = cache.buildConfigurationHash(for: options)
        #expect(hashValid != hashBefore)

        let old = try #require(before.contents[0])
        try "lombok.getter.noIsPrefix = false\n".write(toFile: first, atomically: true, encoding: .utf8)
        #expect(before.contents[0] == old) // Immutable captured text.
        let after = try #require(LombokConfigSnapshot.capture(paths: paths))
        options.lombokConfigSnapshot = after
        let hashAfter = cache.buildConfigurationHash(for: options)
        #expect(hashAfter != hashValid)

        try fm.removeItem(atPath: link)
        try old.write(toFile: link, atomically: true, encoding: .utf8)
        let formerlyRejected = try #require(LombokConfigSnapshot.capture(paths: paths))
        #expect(formerlyRejected.contents[3] == old)
        options.lombokConfigSnapshot = formerlyRejected
        #expect(cache.buildConfigurationHash(for: options) != hashAfter)
    }

    @Test
    func testLombokConfigChangeInvalidatesIncrementalOutputAtSamePathAndMTime() throws {
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        let fm = FileManager.default
        let source = tempDir + "/probe.kt"
        let stubs = tempDir + "/stubs.kt"
        let config = tempDir + "/lombok.config"
        let cachePath = tempDir + "/cache"
        try """
        package lombok
        enum class AccessLevel { PUBLIC, PROTECTED, PACKAGE, PRIVATE, NONE }
        annotation class Getter(val value: AccessLevel = AccessLevel.PUBLIC)
        """.write(toFile: stubs, atomically: true, encoding: .utf8)
        try """
        package example
        import lombok.Getter
        @Getter class Flags { var enabled: Boolean = false }
        fun probe(flags: Flags): Boolean = flags.getEnabled()
        """.write(toFile: source, atomically: true, encoding: .utf8)
        let accepted = "lombok.getter.noIsPrefix = true \n"
        let changed = "lombok.getter.noIsPrefix = false\n"
        #expect(accepted.utf8.count == changed.utf8.count)
        try accepted.write(toFile: config, atomically: true, encoding: .utf8)
        let mtime = try #require((try fm.attributesOfItem(atPath: config))[.modificationDate] as? Date)
        let capturedBefore = try #require(LombokConfigSnapshot.capture(paths: [config]))
        let options = CompilerOptions(
            moduleName: "LombokIncremental", inputs: [stubs, source], outputPath: outputPath,
            emit: .kirDump, target: defaultTargetTriple(),
            frontendFlags: ["incremental", "plugin:org.jetbrains.kotlin.lombok:config=\(config)"],
            includeStdlib: false, incrementalCachePath: cachePath, allowDefaultStdlibLibrary: false
        )
        let first = makeDriver().runForTesting(options: options)
        try #require(first.exitCode == 0, "\(first.diagnostics.map(\.message))")
        let original = try Data(contentsOf: URL(fileURLWithPath: kirOutputPath()))
        try fm.removeItem(atPath: kirOutputPath())
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        #expect(try Data(contentsOf: URL(fileURLWithPath: kirOutputPath())) == original)
        let stats = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: URL(fileURLWithPath: cachePath + "/stats.json"))
        ) as? [String: Any])
        #expect(stats["restoredOutputs"] as? Int == 1)

        // Changing only same-size config bytes, then restoring mtime, removes
        // getEnabled in Sema. A stale cache would incorrectly report success.
        try changed.write(toFile: config, atomically: false, encoding: .utf8)
        try fm.setAttributes([.modificationDate: mtime], ofItemAtPath: config)

        // Force the same pre-change snapshot through actual Sema after changing
        // the backing file. The plugin must use the captured value, not reopen it.
        var capturedOptions = options
        capturedOptions.lombokConfigSnapshot = capturedBefore
        let capturedContext = CompilationContext(
            options: capturedOptions, sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runSema(capturedContext)
        #expect(!capturedContext.diagnostics.hasError)

        let second = makeDriver().runForTesting(options: options)
        #expect(second.exitCode != 0)
        #expect(second.diagnostics.contains { $0.severity == .error && $0.message.contains("getEnabled") })

        try fm.removeItem(atPath: config)
        #expect(makeDriver().runForTesting(options: options).exitCode != 0)
        try accepted.write(toFile: config, atomically: true, encoding: .utf8)
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        #expect(try Data(contentsOf: URL(fileURLWithPath: kirOutputPath())) == original)

        let other = tempDir + "/other.config"
        try changed.write(toFile: other, atomically: true, encoding: .utf8)
        var ordered = options
        ordered.frontendFlags = ["incremental",
            "plugin:org.jetbrains.kotlin.lombok:config=\(other)",
            "plugin:org.jetbrains.kotlin.lombok:config=\(config)",
        ]
        #expect(makeDriver().runForTesting(options: ordered).exitCode == 0)
        ordered.frontendFlags.swapAt(1, 2)
        #expect(makeDriver().runForTesting(options: ordered).exitCode != 0)
    }

    @Test
    func testExplicitDisableBypassesExistingCache() throws {
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        let path = tempDir + "/main.kt"
        try "fun main() {}".write(toFile: path, atomically: true, encoding: .utf8)
        let cachePath = tempDir + "/cache"
        var options = CompilerOptions(
            moduleName: "Test", inputs: [path], outputPath: outputPath, emit: .kirDump,
            target: defaultTargetTriple(),
            frontendFlags: ["incremental"], includeStdlib: false,
            incrementalCachePath: cachePath
        )
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        let original = try String(contentsOfFile: kirOutputPath(), encoding: .utf8)
        let manifest = try Data(contentsOf: URL(fileURLWithPath: cachePath + "/manifest.json"))

        try "fun main() { val changed = 42 }".write(toFile: path, atomically: true, encoding: .utf8)
        options.frontendFlags = ["no-incremental", "incremental"]
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        #expect(try String(contentsOfFile: kirOutputPath(), encoding: .utf8) != original)
        #expect(try Data(contentsOf: URL(fileURLWithPath: cachePath + "/manifest.json")) == manifest)

        // Disabling must also avoid creating a new explicit cache directory.
        options.incrementalCachePath = tempDir + "/unused-cache"
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        #expect(!FileManager.default.fileExists(atPath: options.incrementalCachePath!))
    }

    @Test
    func testExplicitCachePathEnablesWithoutFrontendFlag() throws {
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        let path = tempDir + "/main.kt"
        try "fun main() {}".write(toFile: path, atomically: true, encoding: .utf8)
        let cachePath = tempDir + "/cache"
        let options = CompilerOptions(
            moduleName: "Test", inputs: [path], outputPath: outputPath, emit: .kirDump,
            target: defaultTargetTriple(),
            includeStdlib: false, incrementalCachePath: cachePath
        )
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        let original = try Data(contentsOf: URL(fileURLWithPath: kirOutputPath()))
        try FileManager.default.removeItem(atPath: kirOutputPath())
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        #expect(try Data(contentsOf: URL(fileURLWithPath: kirOutputPath())) == original)
        #expect(FileManager.default.fileExists(atPath: cachePath + "/frontend.json"))
    }

    @Test
    func testIncrementalFlagEnablesIncrementalCompilation() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let driver = makeDriver()
            let cachePath = tempDir + "/cache"
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: [path],
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: ["incremental"],
                includeStdlib: false,
                incrementalCachePath: cachePath
            )
            let result = driver.runForTesting(options: options)
            #expect(result.exitCode == 0,
                           "KIR dump with incremental should succeed. Diagnostics: \(result.diagnostics.map(\.message))")
            // Cache files should have been written
            #expect(FileManager.default.fileExists(atPath: cachePath + "/manifest.json"))
            #expect(FileManager.default.fileExists(atPath: cachePath + "/deps.json"))
            #expect(FileManager.default.fileExists(atPath: cachePath + "/frontend.json"))
        }
    }

    @Test
    func testIncrementalSecondBuildUsesCache() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let driver = makeDriver()
            let cachePath = tempDir + "/cache"
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: [path],
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: ["incremental"],
                includeStdlib: false,
                incrementalCachePath: cachePath
            )
            // First build
            let result1 = driver.runForTesting(options: options)
            #expect(result1.exitCode == 0)

            // Second build (no changes)
            let result2 = driver.runForTesting(options: options)
            #expect(result2.exitCode == 0)
        }
    }

    @Test
    func testIncrementalNoOpBuildRejectsTamperedCachedOutputArtifact() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let driver = makeDriver()
            let cachePath = tempDir + "/cache"
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: [path],
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: ["incremental"],
                includeStdlib: false,
                incrementalCachePath: cachePath
            )

            let first = driver.runForTesting(options: options)
            #expect(first.exitCode == 0,
                           "Initial incremental build should succeed. Diagnostics: \(first.diagnostics.map(\.message))")

            let sentinel = "// tampered cached artifact\n"
            try sentinel.write(toFile: cachedOutputArtifactPath(in: cachePath), atomically: true, encoding: .utf8)
            try FileManager.default.removeItem(atPath: kirOutputPath())

            let second = driver.runForTesting(options: options)
            #expect(second.exitCode == 0,
                           "No-op incremental build should fall back to a full build. Diagnostics: \(second.diagnostics.map(\.message))")
            let produced = try String(contentsOfFile: kirOutputPath(), encoding: .utf8)
            #expect(produced != sentinel,
                    "A tampered cached artifact must never be restored")
            #expect(!produced.isEmpty)
        }
    }

    @Test
    func testIncrementalNoOpBuildRestoresOutputWhenOutputMissing() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let driver = makeDriver()
            let cachePath = tempDir + "/cache"
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: [path],
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: ["incremental"],
                includeStdlib: false,
                incrementalCachePath: cachePath
            )

            let first = driver.runForTesting(options: options)
            #expect(first.exitCode == 0,
                           "Initial incremental build should succeed. Diagnostics: \(first.diagnostics.map(\.message))")
            let original = try String(contentsOfFile: kirOutputPath(), encoding: .utf8)

            try FileManager.default.removeItem(atPath: kirOutputPath())

            let second = driver.runForTesting(options: options)
            #expect(second.exitCode == 0,
                           "No-op incremental build should succeed. Diagnostics: \(second.diagnostics.map(\.message))")
            #expect(try String(contentsOfFile: kirOutputPath(), encoding: .utf8) == original)
        }
    }

    @Test
    func testIncrementalChangedInputDoesNotRestoreStaleOutputArtifact() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let driver = makeDriver()
            let cachePath = tempDir + "/cache"
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: [path],
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: ["incremental"],
                incrementalCachePath: cachePath
            )

            let first = driver.runForTesting(options: options)
            #expect(first.exitCode == 0,
                           "Initial incremental build should succeed. Diagnostics: \(first.diagnostics.map(\.message))")

            let sentinel = "// stale cached artifact\n"
            try sentinel.write(toFile: cachedOutputArtifactPath(in: cachePath), atomically: true, encoding: .utf8)
            try "fun main() { println(\"changed\") }".write(toFile: path, atomically: true, encoding: .utf8)
            try? FileManager.default.removeItem(atPath: kirOutputPath())

            let second = driver.runForTesting(options: options)
            #expect(second.exitCode == 0,
                           "Changed input should fall back to a full build. Diagnostics: \(second.diagnostics.map(\.message))")
            #expect(try String(contentsOfFile: kirOutputPath(), encoding: .utf8) != sentinel)
        }
    }

    @Test
    func testIncrementalChangedInputReusesUnchangedFrontendStateForFullOutput() throws {
        try withTemporaryFiles(contents: [
            "fun kept(): String = \"kept\"",
            "fun changed(): String = kept()",
        ]) { paths in
            let driver = makeDriver()
            let cachePath = tempDir + "/cache"
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: paths,
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: ["incremental"],
                includeStdlib: false,
                incrementalCachePath: cachePath
            )

            let first = driver.runForTesting(options: options)
            #expect(first.exitCode == 0,
                           "Initial incremental build should succeed. Diagnostics: \(first.diagnostics.map(\.message))")

            try "fun changedAgain(): String = kept()".write(toFile: paths[1], atomically: true, encoding: .utf8)

            let second = driver.runForTesting(options: options)
            #expect(second.exitCode == 0,
                           "Changed input should compile using cached unchanged frontend state. Diagnostics: \(second.diagnostics.map(\.message))")

            let kir = try String(contentsOfFile: kirOutputPath(), encoding: .utf8)
            #expect(kir.contains(" kept params="), "Output should retain declarations from the unchanged file")
            #expect(kir.contains(" changedAgain params="), "Output should include declarations rebuilt from the changed file")
            #expect(!(kir.contains(" changed params=")), "Output should not retain stale declarations from the old changed file")
        }
    }

    @Test
    func testIncrementalChangedConfigurationDoesNotRestoreStaleOutputArtifact() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let driver = makeDriver()
            let cachePath = tempDir + "/cache"
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: [path],
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: ["incremental"],
                includeStdlib: false,
                incrementalCachePath: cachePath
            )

            let first = driver.runForTesting(options: options)
            #expect(first.exitCode == 0,
                           "Initial incremental build should succeed. Diagnostics: \(first.diagnostics.map(\.message))")

            let sentinel = "// stale cached artifact\n"
            try sentinel.write(toFile: cachedOutputArtifactPath(in: cachePath), atomically: true, encoding: .utf8)
            try? FileManager.default.removeItem(atPath: kirOutputPath())

            let changedOptions = CompilerOptions(
                moduleName: "ChangedTest",
                inputs: [path],
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: ["incremental"],
                includeStdlib: false,
                incrementalCachePath: cachePath
            )
            let second = driver.runForTesting(options: changedOptions)
            #expect(second.exitCode == 0,
                           "Changed build configuration should fall back to a full build. Diagnostics: \(second.diagnostics.map(\.message))")
            #expect(try String(contentsOfFile: kirOutputPath(), encoding: .utf8) != sentinel)
        }
    }

    // MARK: - default-on behavior

    @Test
    func testIncrementalEnabledByDefaultViaManagedCache() throws {
        let override = tempDir + "/user-cache"
        IncrementalCompilationCache.userCacheRootOverride = override
        defer {
            IncrementalCompilationCache.userCacheRootOverride = nil
            try? FileManager.default.removeItem(atPath: tempDir)
        }
        let path = tempDir + "/main.kt"
        try "fun main() {}".write(toFile: path, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "Test", inputs: [path], outputPath: outputPath, emit: .kirDump,
            target: defaultTargetTriple(), includeStdlib: false
        )
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        let namespacePath = try #require(IncrementalCompilationCache.defaultCachePath(for: options))
        #expect(namespacePath.hasPrefix(override))
        #expect(FileManager.default.fileExists(atPath: namespacePath + "/manifest.json"))

        let original = try Data(contentsOf: URL(fileURLWithPath: kirOutputPath()))
        try FileManager.default.removeItem(atPath: kirOutputPath())
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        #expect(try Data(contentsOf: URL(fileURLWithPath: kirOutputPath())) == original)
    }

    @Test
    func testNoIncrementalDisablesDefaultCacheUse() throws {
        let override = tempDir + "/user-cache"
        IncrementalCompilationCache.userCacheRootOverride = override
        defer {
            IncrementalCompilationCache.userCacheRootOverride = nil
            try? FileManager.default.removeItem(atPath: tempDir)
        }
        let path = tempDir + "/main.kt"
        try "fun main() {}".write(toFile: path, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "Test", inputs: [path], outputPath: outputPath, emit: .kirDump,
            target: defaultTargetTriple(), frontendFlags: ["no-incremental"],
            includeStdlib: false
        )
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        #expect(!FileManager.default.fileExists(atPath: override + "/incremental-v2"))
    }

    @Test
    func testBundledStdlibSourceInjectionStaysOptIn() throws {
        let override = tempDir + "/user-cache"
        IncrementalCompilationCache.userCacheRootOverride = override
        defer {
            IncrementalCompilationCache.userCacheRootOverride = nil
            try? FileManager.default.removeItem(atPath: tempDir)
        }
        let path = tempDir + "/main.kt"
        try "fun main() {}".write(toFile: path, atomically: true, encoding: .utf8)
        // includeStdlib: true with no resolved artifact means bundled sources
        // are injected — too much frontend state to cache by default.
        let options = CompilerOptions(
            moduleName: "Test", inputs: [path], outputPath: outputPath, emit: .kirDump,
            target: defaultTargetTriple(), includeStdlib: true,
            allowDefaultStdlibLibrary: false
        )
        #expect(options.includeStdlib)
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        #expect(!FileManager.default.fileExists(atPath: override + "/incremental-v2"))
    }

    @Test
    func testJVMEmitKeepsIncrementalDisabled() throws {
        let path = tempDir + "/main.kt"
        try "fun main() {}".write(toFile: path, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        let options = CompilerOptions(
            moduleName: "Test", inputs: [path], outputPath: tempDir + "/out.jar",
            emit: .jvmJar, target: defaultTargetTriple(), includeStdlib: false,
            incrementalCachePath: tempDir + "/cache"
        )
        // JVM output is always non-incremental, even with an explicit cache.
        #expect(options.emit.isJVM)
        _ = makeDriver().runForTesting(options: options)
        #expect(!FileManager.default.fileExists(atPath: tempDir + "/cache"))
    }

    @Test
    func testNoOpRestoreReplaysCachedWarnings() throws {
        let cachePath = tempDir + "/cache"
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        // Deprecated-declaration use produces a warning diagnostic.
        let path = tempDir + "/main.kt"
        try """
        @Deprecated("use newer")
        fun old() {}
        fun main() { old() }
        """.write(toFile: path, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "Test", inputs: [path], outputPath: outputPath, emit: .kirDump,
            target: defaultTargetTriple(), includeStdlib: false,
            incrementalCachePath: cachePath
        )
        let first = makeDriver().runForTesting(options: options)
        #expect(first.exitCode == 0)
        #expect(first.diagnostics.contains { $0.severity == .warning },
                "Expected at least one warning on the first build, got \(first.diagnostics)")

        try FileManager.default.removeItem(atPath: kirOutputPath())
        let second = makeDriver().runForTesting(options: options)
        #expect(second.exitCode == 0)
        #expect(second.diagnostics.count == first.diagnostics.count,
                "Restored build should replay the cached build's diagnostics")
        #expect(second.diagnostics.contains { $0.severity == .warning })
    }

    @Test
    func testIncrementalStatsRecorded() throws {
        let cachePath = tempDir + "/cache"
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        let path = tempDir + "/main.kt"
        try "fun main() {}".write(toFile: path, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "Test", inputs: [path], outputPath: outputPath, emit: .kirDump,
            target: defaultTargetTriple(), includeStdlib: false,
            incrementalCachePath: cachePath
        )
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        let statsPath = cachePath + "/stats.json"
        #expect(FileManager.default.fileExists(atPath: statsPath))
        let data = try Data(contentsOf: URL(fileURLWithPath: statsPath))
        let stats = try #require(try? JSONDecoder().decode(IncrementalStats.self, from: data))
        #expect(stats.runs >= 2)
        #expect(stats.restoredOutputs >= 1)
    }

    /// `-o` with an explicit `.kir` extension used to write `out.kir.kir`
    /// while the cache stored and restored `out.kir`, so no-op rebuilds never
    /// restored the dump.
    @Test
    func testExplicitKIRExtensionIsWrittenAndRestoredFromCache() throws {
        let cachePath = tempDir + "/cache"
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        let path = tempDir + "/main.kt"
        try "fun main() {}".write(toFile: path, atomically: true, encoding: .utf8)
        let kirPath = tempDir + "/out.kir"
        let options = CompilerOptions(
            moduleName: "Test", inputs: [path], outputPath: kirPath, emit: .kirDump,
            target: defaultTargetTriple(), includeStdlib: false,
            incrementalCachePath: cachePath
        )
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        let original = try String(contentsOfFile: kirPath, encoding: .utf8)
        #expect(!FileManager.default.fileExists(atPath: kirPath + ".kir"))
        try FileManager.default.removeItem(atPath: kirPath)
        #expect(makeDriver().runForTesting(options: options).exitCode == 0)
        #expect(try String(contentsOfFile: kirPath, encoding: .utf8) == original)
        let data = try Data(contentsOf: URL(fileURLWithPath: cachePath + "/stats.json"))
        let stats = try JSONDecoder().decode(IncrementalStats.self, from: data)
        #expect(stats.restoredOutputs >= 1)
    }

    @Test
    func testArtifactGenerationsAreCapped() throws {
        let cachePath = tempDir + "/cache"
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        let path = tempDir + "/main.kt"
        try "fun main() {}".write(toFile: path, atomically: true, encoding: .utf8)
        var options = CompilerOptions(
            moduleName: "Test", inputs: [path], outputPath: outputPath, emit: .kirDump,
            target: defaultTargetTriple(), includeStdlib: false,
            incrementalCachePath: cachePath
        )
        // Each run with a distinct module name writes a distinct artifact
        // generation; the cache must cap them.
        for index in 0 ..< 10 {
            options.moduleName = "Test\(index)"
            #expect(makeDriver().runForTesting(options: options).exitCode == 0)
            // Age the just-written generation so pruning may collect it.
            for entry in (try? FileManager.default.contentsOfDirectory(
                atPath: cachePath + "/artifacts")) ?? [] {
                let dir = cachePath + "/artifacts/" + entry
                try? FileManager.default.setAttributes(
                    [.modificationDate: Date().addingTimeInterval(-120)],
                    ofItemAtPath: dir
                )
            }
        }
        let generations = try FileManager.default.contentsOfDirectory(atPath: cachePath + "/artifacts")
        #expect(generations.count <= 8)
    }

    // MARK: - ICE fallback

    @Test
    func testICEFallbackDiagnosticForUnknownError() {
        struct CustomError: Error {}
        let result = CompilerDriver.fallbackDiagnostic(for: CustomError())
        #expect(result == nil)
    }

    // MARK: - Multiple files with dependencies

    @Test
    func testIncrementalWithMultipleFiles() throws {
        try withTemporaryFiles(contents: [
            "fun greet(): String = \"Hello\"",
            "fun main() { println(greet()) }",
        ]) { paths in
            let driver = makeDriver()
            let cachePath = tempDir + "/cache"
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: paths,
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: ["incremental"],
                incrementalCachePath: cachePath
            )
            let result = driver.runForTesting(options: options)
            #expect(result.exitCode == 0,
                           "Multi-file incremental should succeed. Diagnostics: \(result.diagnostics.map(\.message))")
        }
    }

    @Test
    func testIncrementalDependencyGraphIncludesFunctionBodiesAndPropertyInitializers() throws {
        try withTemporaryFiles(contents: [
            "fun helper(): Int = 1",
            "val cached = helper()\nfun useIt() = helper()",
        ]) { paths in
            let driver = makeDriver()
            let cachePath = tempDir + "/cache"
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: paths,
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: ["incremental"],
                includeStdlib: false,
                incrementalCachePath: cachePath
            )

            let result = driver.runForTesting(options: options)
            #expect(result.exitCode == 0,
                           "Initial incremental build should succeed. Diagnostics: \(result.diagnostics.map(\.message))")

            let cache = IncrementalCompilationCache(cachePath: cachePath)
            cache.loadPreviousState()
            let graph = try #require(cache.dependencyGraph)
            #expect(graph.depended(by: paths[1]).contains("helper"))

            try "fun helper(): Int = 2".write(toFile: paths[0], atomically: true, encoding: .utf8)
            cache.computeCurrentFingerprints(for: paths)
            let recompilationSet = try #require(cache.recompilationSet(allPaths: paths, options: options))
            #expect(recompilationSet == Set(paths))
        }
    }

    @Test
    func testIncrementalDependencyGraphRecompilesWildcardImportDependents() throws {
        try withTemporaryFiles(contents: [
            "package provider\nfun helper(): Int = 1",
            "package consumer\nimport provider.*\nfun useIt() = helper()",
        ]) { paths in
            let driver = makeDriver()
            let cachePath = tempDir + "/cache"
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: paths,
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: ["incremental"],
                includeStdlib: false,
                incrementalCachePath: cachePath
            )

            let first = driver.runForTesting(options: options)
            #expect(first.exitCode == 0,
                           "Initial wildcard-import build should succeed. Diagnostics: \(first.diagnostics.map(\.message))")

            let cache = IncrementalCompilationCache(cachePath: cachePath)
            cache.loadPreviousState()
            #expect(cache.dependencyGraph?.wildcardImportedPackages(by: paths[1]) == ["provider"])

            try "package provider\nfun helper(): Long = 1".write(toFile: paths[0], atomically: true, encoding: .utf8)
            cache.computeCurrentFingerprints(for: paths)
            let recompilationSet = try #require(cache.recompilationSet(allPaths: paths, options: options))
            #expect(recompilationSet == Set(paths))
        }
    }

    // MARK: - run method

    @Test
    func testRunMethodReturnsExitCode() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let driver = makeDriver()
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: [path],
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                includeStdlib: false
            )
            let exitCode = driver.run(options: options)
            #expect(exitCode == 0)
        }
    }

    @Test
    func testRunMethodWithErrorReturns1() {
        let driver = makeDriver()
        let options = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: outputPath,
            emit: .kirDump,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        let exitCode = driver.run(options: options)
        #expect(exitCode == 1)
    }
}
#endif
