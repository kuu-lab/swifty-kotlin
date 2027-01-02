#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct CompilationContextTests {

    @Test
    func testCompilationContextInitStoresProperties() {
        let options = CompilerOptions(
            moduleName: "TestMod",
            inputs: ["/a.kt"],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        let sm = SourceManager()
        let diag = DiagnosticEngine()
        let interner = StringInterner()
        let ctx = CompilationContext(
            options: options,
            sourceManager: sm,
            diagnostics: diag,
            interner: interner
        )
        #expect(ctx.options.moduleName == "TestMod")
        #expect(ctx.tokens.isEmpty)
        #expect(ctx.syntaxTree == nil)
        #expect(ctx.ast == nil)
        #expect(ctx.sema == nil)
        #expect(ctx.kir == nil)
        #expect(ctx.generatedObjectPath == nil)
        #expect(ctx.generatedLLVMIRPath == nil)
        #expect(ctx.incrementalCache == nil)
        #expect(ctx.incrementalRecompileSet == nil)
        #expect(!(ctx.incrementalOutputRestored))
        #expect(ctx.phaseTimer == nil)
    }

    @Test
    func jvmProgramAttachmentIsIsolatedByKeyAndCompilation() {
        enum OtherProgram: CompilationAttachmentKey {
            typealias Value = JVMProgram
        }
        let first = makeCompilationContext(inputs: ["/a.kt"], includeStdlib: false)
        let second = makeCompilationContext(inputs: ["/b.kt"], includeStdlib: false)
        let program = JVMProgram(
            internalClassName: "AKt", sourceFileName: "a.kt",
            functions: [], hasMain: false, moduleName: "A"
        )
        #expect(first.jvmProgram == nil)
        first.jvmProgram = program
        #expect(second.jvmProgram == nil)
        #expect(first[attachment: OtherProgram.self] == nil)

        first[attachment: OtherProgram.self] = program
        second.jvmProgram = program
        first.jvmProgram?.stdlibRequirements.append(.init(
            owner: "AKt", name: "call", descriptor: "()V", source: "a.kt"
        ))
        #expect(first.jvmProgram?.stdlibRequirements.count == 1)
        #expect(first[attachment: OtherProgram.self]?.stdlibRequirements.isEmpty == true)
        #expect(second.jvmProgram?.stdlibRequirements.isEmpty == true)

        first.jvmProgram = nil
        #expect(first.jvmProgram == nil)
        #expect(first[attachment: OtherProgram.self]?.moduleName == "A")
        #expect(second.jvmProgram?.moduleName == "A")
    }

    @Test
    func firstOutputsFollowReplacementAndClearing() {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: false)
        let first = SyntaxArena()
        let second = SyntaxArena()
        let a = (FileID(rawValue: 0), first, NodeID(rawValue: 1))
        let b = (FileID(rawValue: 1), second, NodeID(rawValue: 2))
        ctx.storeSyntaxTrees([b, a])
        #expect(ctx.syntaxTree === second)
        #expect(ctx.syntaxTreeRoot == b.2)
        ctx.storeFallbackSyntaxTree(fileID: a.0, arena: first, root: a.2)
        #expect(ctx.syntaxTrees.count == 1)
        #expect(ctx.syntaxTree === first)
        ctx.storeSyntaxTrees([])
        #expect(ctx.syntaxTree == nil)
        #expect(ctx.syntaxTreeRoot == NodeID())

        ctx.storeGeneratedObjectPaths(["a.o", "b.o"])
        #expect(ctx.generatedObjectPath == "a.o")
        ctx.storeGeneratedObjectPath("c.o")
        #expect(ctx.generatedObjectPaths == ["c.o"])
        ctx.storeGeneratedObjectPaths([])
        #expect(ctx.generatedObjectPath == nil)
    }

    @Test
    func testIsIncrementalReturnsFalseByDefault() {
        let ctx = makeCompilationContext(inputs: ["/a.kt"], includeStdlib: false)
        #expect(!(ctx.isIncremental))
    }

    @Test
    func testIsIncrementalReturnsTrueWhenCacheSet() {
        let ctx = makeCompilationContext(inputs: ["/a.kt"], includeStdlib: false)
        ctx.incrementalCache = IncrementalCompilationCache(
            cachePath: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        )
        #expect(ctx.isIncremental)
    }

    @Test
    func testNeedsRecompilationReturnsTrueWhenNoRecompileSet() {
        let ctx = makeCompilationContext(inputs: ["/a.kt"], includeStdlib: false)
        #expect(ctx.needsRecompilation(path: "/a.kt"))
        #expect(ctx.needsRecompilation(path: "/anything.kt"))
    }

    @Test
    func testNeedsRecompilationReturnsTrueForFileInRecompileSet() {
        let ctx = makeCompilationContext(inputs: ["/a.kt", "/b.kt"], includeStdlib: false)
        ctx.incrementalRecompileSet = Set(["/a.kt"])
        #expect(ctx.needsRecompilation(path: "/a.kt"))
    }

    @Test
    func testNeedsRecompilationReturnsFalseForFileNotInRecompileSet() {
        let ctx = makeCompilationContext(inputs: ["/a.kt", "/b.kt"], includeStdlib: false)
        ctx.incrementalRecompileSet = Set(["/a.kt"])
        #expect(!(ctx.needsRecompilation(path: "/b.kt")))
    }

    @Test
    func testNeedsRecompilationEmptyRecompileSet() {
        let ctx = makeCompilationContext(inputs: ["/a.kt"], includeStdlib: false)
        ctx.incrementalRecompileSet = Set()
        #expect(!(ctx.needsRecompilation(path: "/a.kt")))
    }

    @Test
    func testMarkIncrementalOutputRestored() {
        let ctx = makeCompilationContext(inputs: ["/a.kt"], includeStdlib: false)
        #expect(!(ctx.incrementalOutputRestored))
        ctx.markIncrementalOutputRestored()
        #expect(ctx.incrementalOutputRestored)
    }

    @Test
    func testFrontendJobsDefaultIsHostBounded() {
        let ctx = makeCompilationContext(inputs: ["/a.kt"], includeStdlib: false)
        #expect(ctx.frontendJobs == CompilerOptions.defaultFrontendJobs)
    }

    @Test
    func testFrontendJobsReadsFromOptions() {
        let ctx = makeCompilationContext(
            inputs: ["/a.kt"],
            frontendFlags: ["jobs=4"],
            includeStdlib: false
        )
        #expect(ctx.frontendJobs == 4)
    }

}

@Suite
struct DriverTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar, .dex, .apk], [false, true])
    func bundledJVMProviderPreservesFrontendPhaseOrder(emit: EmitMode, includeNativeLowering: Bool) {
        let driver = CompilerDriver()
        let frontendDriver = JVMFrontendDriver.makeDriver()
        let jvm = driver.makeFrontendPhases(emit: emit, includeNativeLowering: includeNativeLowering)
        #expect(jvm.map { type(of: $0).name } == [
            LoadSourcesPhase.name, JVMPreparationPhase.name, LexPhase.name, ParsePhase.name,
            BuildASTPhase.name, JVMSourceValidationPhase.name, SemaPhase.name, JVMFrontendPhase.name,
        ])
        let native = driver.makeFrontendPhases(emit: .kirDump, includeNativeLowering: includeNativeLowering)
        let common = [LoadSourcesPhase.name, LexPhase.name, ParsePhase.name, BuildASTPhase.name, SemaPhase.name]
        let expected = common + (includeNativeLowering ? [BuildKIRPhase.name, LoweringPhase.name] : [])
        #expect(native.map { type(of: $0).name } == expected)
        #expect(frontendDriver.makeFrontendPhases(emit: emit, includeNativeLowering: includeNativeLowering)
            .map { type(of: $0).name } == jvm.map { type(of: $0).name })
        #expect(frontendDriver.makeFrontendPhases(emit: .kirDump, includeNativeLowering: includeNativeLowering)
            .map { type(of: $0).name } == expected)
    }

    @Test(arguments: [JVMTarget.java8, .java21], ["KSwiftKStdlib", "KSwiftKStdlibRuntime"])
    func runtimeFrontendRequestPreservesSourceCompilationOptions(target: JVMTarget, moduleName: String) {
        let application = CompilerOptions(
            moduleName: "application", inputs: ["/app.kt"], outputPath: "/output",
            emit: .jvmClass, target: .hostDefault(), jvmTarget: target
        )
        let expected = CompilerOptions(
            moduleName: moduleName, inputs: [], outputPath: application.outputPath,
            emit: .jvmJar, target: application.target, stdlibOnly: true, jvmTarget: target
        )
        #expect(JVMFrontendDriver.runtimeOptions(for: application, moduleName: moduleName) == expected)
    }

    @Test
    func bundledProviderOwnsCacheLifecycleWithoutChangingFrontendOnlyRuns() throws {
        func preparation(_ driver: CompilerDriver, allowsCache: Bool) throws -> JVMPreparationPhase {
            let phases = driver.makeFrontendPhases(
                emit: .jvmJar, includeNativeLowering: false, allowsJVMClasspathCache: allowsCache
            )
            return try #require(phases[1] as? JVMPreparationPhase)
        }

        let first = CompilerDriver()
        let second = JVMFrontendDriver.makeDriver()
        #expect(try preparation(first, allowsCache: true).archiveCache == nil)
        first.enableJVMClasspathCache()
        second.enableJVMClasspathCache()
        let privateCache = try #require(preparation(first, allowsCache: true).archiveCache)
        #expect(try preparation(first, allowsCache: true).archiveCache === privateCache)
        let otherCache = try #require(preparation(second, allowsCache: true).archiveCache)
        #expect(otherCache !== privateCache)
        #expect(try preparation(first, allowsCache: false).archiveCache == nil)

        // Invalid options terminate before any product phase runs, while
        // runForTesting still enables the original shared cache lifecycle.
        let invalid = CompilerOptions(
            moduleName: "", inputs: [], outputPath: "/virtual/unused",
            emit: .jvmJar, target: .hostDefault(), includeStdlib: false
        )
        #expect(first.runForTesting(options: invalid).exitCode != 0)
        #expect(try preparation(first, allowsCache: true).archiveCache === privateCache)

        let testing = CompilerDriver()
        #expect(testing.runForTesting(options: invalid).exitCode != 0)
        #expect(try preparation(testing, allowsCache: true).archiveCache === JVMClasspathArchiveCache.shared)
        testing.enableJVMClasspathCache()
        #expect(try preparation(testing, allowsCache: true).archiveCache === JVMClasspathArchiveCache.shared)
        #expect(try preparation(testing, allowsCache: false).archiveCache == nil)
        for emit: EmitMode in [.kirDump, .object, .executable] {
            let phases = testing.makeFrontendPhases(
                emit: emit, includeNativeLowering: true, allowsJVMClasspathCache: true
            )
            #expect(!phases.contains { $0 is JVMPreparationPhase })
        }
    }

    @Test(arguments: [false, true])
    func injectedJVMProviderControlsOnlyJVMPhaseSlots(includeNativeLowering: Bool) {
        // Use distinct existing phase types as inert markers. No phase runs.
        let provider = JVMPhaseProvider(
            preparation: { BuildKIRPhase() },
            validation: { LoweringPhase() },
            frontend: { LoadSourcesPhase() }
        )
        let driver = CompilerDriver(jvmPhaseProvider: provider)
        let jvm = driver.makeFrontendPhases(emit: .jvmJar, includeNativeLowering: includeNativeLowering)
        #expect(jvm.map { type(of: $0).name } == [
            LoadSourcesPhase.name, BuildKIRPhase.name, LexPhase.name, ParsePhase.name,
            BuildASTPhase.name, LoweringPhase.name, SemaPhase.name, LoadSourcesPhase.name,
        ])
        let native = driver.makeFrontendPhases(emit: .kirDump, includeNativeLowering: includeNativeLowering)
        let common = [LoadSourcesPhase.name, LexPhase.name, ParsePhase.name, BuildASTPhase.name, SemaPhase.name]
        let expected = common + (includeNativeLowering ? [BuildKIRPhase.name, LoweringPhase.name] : [])
        #expect(native.map { type(of: $0).name } == expected)
    }

    // MARK: - fallbackDiagnostic

    @Test
    func testFallbackDiagnosticForLoadError() throws {
        let error = CompilerPipelineError.loadError
        let result = CompilerDriver.fallbackDiagnostic(for: error)
        #expect(result != nil)
        #expect(result?.code == "KSWIFTK-PIPELINE-0001")
        #expect(result?.message.contains("loading input sources") == true)
    }

    @Test
    func testFallbackDiagnosticForInvalidInput() throws {
        let error = CompilerPipelineError.invalidInput("bad IR")
        let result = CompilerDriver.fallbackDiagnostic(for: error)
        #expect(result != nil)
        #expect(result?.code == "KSWIFTK-PIPELINE-0002")
        #expect(result?.message.contains("bad IR") == true)
    }

    @Test
    func testFallbackDiagnosticForOutputUnavailable() throws {
        let error = CompilerPipelineError.outputUnavailable
        let result = CompilerDriver.fallbackDiagnostic(for: error)
        #expect(result != nil)
        #expect(result?.code == "KSWIFTK-PIPELINE-0003")
        #expect(result?.message.contains("could not produce") == true)
    }

    @Test
    func testFallbackDiagnosticReturnsNilForNonPipelineError() {
        struct OtherError: Error {}
        let result = CompilerDriver.fallbackDiagnostic(for: OtherError())
        #expect(result == nil)
    }

    // MARK: - runForTesting

    @Test
    func testRunForTestingWithNoInputsEmitsError() {
        let driver = CompilerDriver()
        let options = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: NSTemporaryDirectory() + "test_out_\(UUID().uuidString)",
            emit: .kirDump,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        let result = driver.runForTesting(options: options)
        #expect(result.exitCode == 1)
        #expect(result.diagnostics.contains(where: { $0.severity == .error }))
    }

    @Test
    func testTimedIncrementalRestoreStillStopsOnMissingSource() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("driver-timed-cache-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("main.kt")
        let output = directory.appendingPathComponent("output")
        let artifact = directory.appendingPathComponent("output.kir")
        let cache = directory.appendingPathComponent("cache")
        try Data("fun main() {}".utf8).write(to: source)
        let options = CompilerOptions(
            moduleName: "Test", inputs: [source.path], outputPath: output.path,
            emit: .kirDump, target: defaultTargetTriple(),
            frontendFlags: ["time-phases", "incremental"], includeStdlib: false,
            incrementalCachePath: cache.path
        )

        let driver = CompilerDriver()
        #expect(driver.runForTesting(options: options).exitCode == 0)
        let expected = try Data(contentsOf: artifact)
        try FileManager.default.removeItem(at: artifact)
        #expect(driver.runForTesting(options: options).exitCode == 0)
        #expect(try Data(contentsOf: artifact) == expected)

        // LoadSources failure must win over cache restoration, even when a
        // compatible artifact was saved on the preceding invocation.
        try FileManager.default.removeItem(at: source)
        try FileManager.default.removeItem(at: artifact)
        let failed = driver.runForTesting(options: options)
        #expect(failed.exitCode == 1)
        #expect(failed.diagnostics.contains { $0.code == "KSWIFTK-SOURCE-0002" && $0.severity == .error })
        #expect(!FileManager.default.fileExists(atPath: artifact.path))
    }

    @Test
    func testRunForTestingWithNonExistentInputEmitsError() {
        let driver = CompilerDriver()
        let options = CompilerOptions(
            moduleName: "Test",
            inputs: ["/nonexistent/path.kt"],
            outputPath: NSTemporaryDirectory() + "test_out_\(UUID().uuidString)",
            emit: .kirDump,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        let result = driver.runForTesting(options: options)
        #expect(result.exitCode == 1)
    }

    @Test
    func testRunForTestingWithValidKirDump() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let driver = CompilerDriver()
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: [path],
                outputPath: NSTemporaryDirectory() + "test_out_\(UUID().uuidString)",
                emit: .kirDump,
                target: defaultTargetTriple(),
                includeStdlib: false
            )
            let result = driver.runForTesting(options: options)
            // KIR dump should succeed without LLVM
            #expect(result.exitCode == 0, "KIR dump should succeed. Diagnostics: \(result.diagnostics.map(\.message))")
        }
    }

    @Test
    func testRunForTestingReturnsDiagnosticsForInvalidProgram() throws {
        try withTemporaryFile(contents: "fun main() { val x: Int = \"wrong\" }") { path in
            let driver = CompilerDriver()
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: [path],
                outputPath: NSTemporaryDirectory() + "test_out_\(UUID().uuidString)",
                emit: .kirDump,
                target: defaultTargetTriple(),
                includeStdlib: false
            )
            let result = driver.runForTesting(options: options)
            // Should have diagnostics for the type mismatch
            #expect(!(result.diagnostics.isEmpty), "Expected diagnostics for invalid program, but got none")
        }
    }

    @Test(arguments: ["\n", "\r", "\r\n"], ["", "$$"])
    func testRunForTestingRejectsUnescapedStringLineBreaks(lineBreak: String, prefix: String) throws {
        let source = "fun main() { println(\(prefix)\"  indented" + lineBreak + "  text\") }"
        try withTemporaryFile(contents: source) { path in
            let outputPath = NSTemporaryDirectory() + "invalid_string_\(UUID().uuidString).kir"
            let options = CompilerOptions(
                moduleName: "Test",
                inputs: [path],
                outputPath: outputPath,
                emit: .kirDump,
                target: defaultTargetTriple(),
                includeStdlib: false
            )
            let result = CompilerDriver().runForTesting(options: options)

            #expect(result.exitCode == 1)
            #expect(result.diagnostics.contains { $0.code == "KSWIFTK-LEX-0004" && $0.severity == .error })
            #expect(!FileManager.default.fileExists(atPath: outputPath))
        }
    }

    @Test
    func testRunFrontendDefaultStopsAfterParseError() {
        let path = NSTemporaryDirectory() + "frontend_parse_error_\(UUID().uuidString).kt"
        let source = """
        package demo

        }
        fun recovered(): Int = 42
        """
        let options = CompilerOptions(
            moduleName: "Test",
            inputs: [path],
            outputPath: "/dev/null",
            emit: .object,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        let result = CompilerDriver().runFrontend(
            options: options,
            inMemorySources: [path: Data(source.utf8)]
        )

        #expect(result.context.ast == nil, "Default frontend policy should remain fail-fast")
        #expect(result.context.sema == nil, "Default frontend policy should not run Sema")
        #expect(
            result.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0006" },
            "Expected parse recovery diagnostic: \(result.diagnostics.map(\.code))"
        )
    }

    // MARK: - BuildAST error continuation

    private func duplicateCompanionWithSemaErrorOptions(path: String) -> CompilerOptions {
        CompilerOptions(
            moduleName: "Test",
            inputs: [path],
            outputPath: "/dev/null",
            emit: .kirDump,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
    }

    private let duplicateCompanionWithSemaErrorSource = """
        class C { companion object A; companion object B }
        fun bad() = unresolvedFunc()
        """

    @Test
    func testRunFrontendStillRunsSemaAfterBuildASTDiagnostic() {
        let path = NSTemporaryDirectory() + "frontend_buildast_error_\(UUID().uuidString).kt"
        let result = CompilerDriver().runFrontend(
            options: duplicateCompanionWithSemaErrorOptions(path: path),
            inMemorySources: [path: Data(duplicateCompanionWithSemaErrorSource.utf8)]
        )

        // A BuildAST-phase diagnostic (duplicate companion object) must not
        // suppress semantic diagnostics — kotlinc reports both together.
        #expect(
            result.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0435" },
            "Expected duplicate companion diagnostic: \(result.diagnostics.map(\.code))"
        )
        #expect(
            result.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0023" },
            "Expected unresolved function diagnostic: \(result.diagnostics.map(\.code))"
        )
        #expect(result.context.sema != nil, "Sema should run after BuildAST diagnostics")
    }

    @Test
    func testDriverRunStillRunsSemaAfterBuildASTDiagnostic() throws {
        let path = NSTemporaryDirectory() + "driver_buildast_error_\(UUID().uuidString).kt"
        try Data(duplicateCompanionWithSemaErrorSource.utf8).write(to: URL(fileURLWithPath: path))
        defer { try? FileManager.default.removeItem(atPath: path) }

        let result = CompilerDriver().runForTesting(
            options: duplicateCompanionWithSemaErrorOptions(path: path)
        )

        #expect(result.exitCode == 1)
        #expect(
            result.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0435" },
            "Expected duplicate companion diagnostic: \(result.diagnostics.map(\.code))"
        )
        #expect(
            result.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0023" },
            "Expected unresolved function diagnostic: \(result.diagnostics.map(\.code))"
        )
    }
}
#endif
