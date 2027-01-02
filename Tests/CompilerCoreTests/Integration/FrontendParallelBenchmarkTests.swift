#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing
@testable import CompilerTestSupport

// MARK: - Multi-file compile benchmarks for frontend parallelization (P5-61)

// Serialize the suite so concurrent benchmark cases do not distort timing through CPU contention.
@Suite(.serialized)
struct FrontendParallelBenchmarkTests {
    // MARK: - Helpers

    /// Generate N Kotlin source files with varied declarations.
    private func generateSources(count: Int) -> [String] {
        (0 ..< count).map { i in
            """
            package bench\(i)

            import kotlin.collections.*

            class Widget\(i)(val id: Int, val label: String) {
                fun describe(): String = "Widget(\(i))"
                fun compute(x: Int): Int = x * \(i + 1)
            }

            interface Renderable\(i) {
                fun render(): String
            }

            object Registry\(i) {
                val items: Int = \(i)
            }

            fun helper\(i)(a: Int, b: Int): Int = a + b + \(i)
            fun transform\(i)(s: String): String = s
            """
        }
    }

    /// Run frontend with the given sources and jobs count, returning elapsed time.
    private func runFrontendTimed(
        sources: [String],
        jobs: Int,
        includeStdlib: Bool = false
    ) throws -> (ctx: CompilationContext, elapsed: Double) {
        var paths: [String] = []
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }

        for (index, source) in sources.enumerated() {
            let fileURL = tempDir.appendingPathComponent("input\(index).kt")
            try source.write(to: fileURL, atomically: true, encoding: .utf8)
            paths.append(fileURL.path)
        }

        let flags = ["jobs=\(jobs)"]
        let ctx = makeCompilationContext(inputs: paths, frontendFlags: flags, includeStdlib: includeStdlib)

        let start = Date()
        try LoadSourcesPhase().run(ctx)
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        let elapsed = Date().timeIntervalSince(start)
        if !includeStdlib {
            #expect(ctx.tokensByFile.count == paths.count)
            #expect(ctx.syntaxTrees.count == paths.count)
            #expect(ctx.ast?.sortedFiles.count == paths.count)
        }

        return (ctx, elapsed)
    }

    // MARK: - Correctness: per-file frontend results

    private final class WorkerObservation: @unchecked Sendable {
        private let lock = NSLock()
        private var active = 0
        private var peak = 0
        private var started: [FileID] = []

        func enter(_ fileID: FileID) {
            lock.lock()
            active += 1
            peak = max(peak, active)
            started.append(fileID)
            lock.unlock()
        }

        func leave() {
            lock.lock()
            active -= 1
            lock.unlock()
        }

        func snapshot() -> (peak: Int, started: [FileID]) {
            lock.lock()
            defer { lock.unlock() }
            return (peak, started)
        }
    }

    @Test(arguments: [1, 2, 4])
    func perFileCollectorHonorsJobsAndPreservesResultOrder(jobs: Int) {
        let files = (0 ..< 16).reversed().map { FileID(rawValue: Int32($0)) }
        let observations = WorkerObservation()
        let caller = ObjectIdentifier(Thread.current)
        let results = collectPerFileResultsInParallel(fileIDs: files, jobs: jobs) { file in
            observations.enter(file)
            defer { observations.leave() }
            // Encourage overlapping work without relying on a minimum
            // concurrency level or wall-clock timing for correctness.
            Thread.sleep(forTimeInterval: 0.001)
            return (file.rawValue, ObjectIdentifier(Thread.current) == caller)
        }
        let snapshot = observations.snapshot()
        #expect(snapshot.peak <= jobs)
        #expect(snapshot.started.count == files.count)
        #expect(Set(snapshot.started) == Set(files))
        #expect(results.map { $0.0.rawValue } == Array(0 ..< 16).map(Int32.init))
        #expect(results.map { $0.1.0 } == Array(0 ..< 16).map(Int32.init))
        if jobs == 1 {
            #expect(snapshot.peak == 1)
            #expect(snapshot.started == files)
            #expect(results.allSatisfy { $0.1.1 })
        }
    }

    @Test func testPerFileFrontendResultsPopulatedForAllFiles() throws {
        let sources = generateSources(count: 5)
        let (ctx, _) = try runFrontendTimed(sources: sources, jobs: 1, includeStdlib: true)

        // 5 user files + auto-loaded .kt files + residual bundled stdlib files
        let totalFileCount = ctx.tokensByFile.count
        #expect(totalFileCount > 5, "Expected more than 5 files (user files + bundled stdlib)")
        #expect(ctx.syntaxTrees.count == totalFileCount, "Expected syntax trees for all files")
        let ast = try #require(ctx.ast)
        #expect(ast.sortedFiles.count == totalFileCount, "Expected AST files for all files")

        for (fileID, tokens) in ctx.tokensByFile {
            #expect(!tokens.isEmpty, "Tokens should be populated for file \(fileID.rawValue)")
        }
    }

    @Test func testPerFileFrontendResultsPopulatedInParallelMode() throws {
        let sources = generateSources(count: 5)
        let (ctx, _) = try runFrontendTimed(sources: sources, jobs: 4, includeStdlib: true)

        // 5 user files + auto-loaded .kt files + residual bundled stdlib files
        let totalFileCount = ctx.tokensByFile.count
        #expect(totalFileCount > 5, "Expected more than 5 files in parallel mode (user files + bundled stdlib)")
        #expect(ctx.syntaxTrees.count == totalFileCount, "Expected syntax trees for all files in parallel mode")
        let ast = try #require(ctx.ast)
        #expect(ast.sortedFiles.count == totalFileCount, "Expected AST files for all files in parallel mode")

        for (fileID, tokens) in ctx.tokensByFile {
            #expect(!tokens.isEmpty, "Tokens should be populated for file \(fileID.rawValue)")
        }
    }

    // MARK: - Deterministic output ordering

    @Test func testParallelOutputIsDeterministic() throws {
        let sources = generateSources(count: 20)

        // Run multiple times with jobs=4 and verify identical AST structure.
        var previousDeclNames: [String]?

        for iteration in 0 ..< 3 {
            let (ctx, _) = try runFrontendTimed(sources: sources, jobs: 4)
            let ast = try #require(ctx.ast, "AST should be non-nil (iteration \(iteration))")

            // Collect all declaration names in file order.
            let declNames: [String] = ast.sortedFiles.flatMap { file in
                file.topLevelDecls.compactMap { declID -> String? in
                    guard let decl = ast.arena.decl(declID) else { return nil }
                    return topLevelDeclName(decl, interner: ctx.interner)
                }
            }

            if let prev = previousDeclNames {
                #expect(
                    prev == declNames,
                    "Declaration order must be deterministic across parallel runs (iteration \(iteration))"
                )
            }
            previousDeclNames = declNames
        }
    }

    // MARK: - Diagnostic order stability

    @Test func testDiagnosticOrderIsStableAcrossParallelRuns() throws {
        // Intentionally include some files with parse warnings/issues.
        var sources = generateSources(count: 10)
        // Add a file with a trailing comma to trigger a diagnostic.
        sources.append("""
        package diag
        fun broken(a: Int,): Int = a
        """)

        var previousDiagCodes: [String]?

        for iteration in 0 ..< 3 {
            let (ctx, _) = try runFrontendTimed(sources: sources, jobs: 4)

            let diagCodes = ctx.diagnostics.diagnostics.map(\.code)

            if let prev = previousDiagCodes {
                #expect(
                    prev == diagCodes,
                    "Diagnostic order must be stable across parallel runs (iteration \(iteration))"
                )
            }
            previousDiagCodes = diagCodes
        }
    }

    @Test func testParallelBuildASTPreservesDiagnosticsAcrossFiles() throws {
        var sources = generateSources(count: 12)
        for index in 0 ..< 12 {
            sources.append("""
            package diag\(index)
            fun broken\(index)(a: Int,): Int = a
            """)
        }
        sources.append("""
        package spec
        fun speculate(): Int {
            val x = 1
            do x
            return x
        }
        """)

        let (sequential, _) = try runFrontendTimed(sources: sources, jobs: 1)
        for iteration in 0 ..< 5 {
            let (parallel, _) = try runFrontendTimed(sources: sources, jobs: 8)
            #expect(
                parallel.diagnostics.diagnostics == sequential.diagnostics.diagnostics,
                "parallel BuildAST changed diagnostics (iteration \(iteration))"
            )
        }
    }

    // MARK: - Benchmarks: 10 / 50 / 100 files

    @Test(arguments: [10, 50, 100])
    func testBenchmarkFrontendFiles(fileCount: Int) throws {
        let sources = generateSources(count: fileCount)
        let (seqCtx, seqTime) = try runFrontendTimed(sources: sources, jobs: 1)
        let (parCtx, parTime) = try runFrontendTimed(sources: sources, jobs: 4)

        let seqAST = try #require(seqCtx.ast)
        let parAST = try #require(parCtx.ast)
        #expect(seqAST.sortedFiles.count == parAST.sortedFiles.count, "File count must match")
        #expect(seqAST.declarationCount == parAST.declarationCount, "Declaration count must match")

        let speedup = seqTime / max(parTime, 0.000001)

        print("[Benchmark \(fileCount) files] sequential=\(String(format: "%.4f", seqTime))s parallel(4)=\(String(format: "%.4f", parTime))s speedup=\(String(format: "%.2f", speedup))x")
    }

    // MARK: - frontendJobs parsing

    @Test func testFrontendJobsParsing() {
        let cases: [(flags: [String], expected: Int, note: String)] = [
            (["jobs=4"], 4, "explicit jobs=4"),
            ([], CompilerOptions.defaultFrontendJobs, "Default should use defaultFrontendJobs"),
            (["jobs=0"], CompilerOptions.defaultFrontendJobs, "jobs=0 should fall back to defaultFrontendJobs"),
            (["jobs=1"], 1, "jobs=1 should be sequential"),
            (["other-flag", "jobs=8"], 8, "jobs= after an unrelated flag"),
        ]

        for (flags, expected, note) in cases {
            let options = CompilerOptions(
                moduleName: "M", inputs: [], outputPath: "/tmp/out", emit: .kirDump,
                target: defaultTargetTriple(), frontendFlags: flags, includeStdlib: false
            )
            #expect(options.frontendJobs == expected, "\(note): flags=\(flags)")
        }
    }

    @Test func codegenWorkerCapIsIndependentOfFrontendJobs() {
        let defaults = CompilerOptions.defaultFrontendJobs
        let cases: [(flags: [String], frontend: Int, codegen: Int, sema: Bool)] = [
            ([], defaults, 1, defaults > 1),
            (["jobs=8", "codegen-jobs=2"], 8, 1, true),
            (["jobs=8", "codegen-parallel"], 8, 8, true),
            (["jobs=8", "codegen-parallel", "codegen-jobs=2"], 8, 2, true),
            (["jobs=8", "codegen-parallel", "codegen-jobs=1"], 8, 1, true),
            (["jobs=8", "codegen-parallel", "codegen-jobs=999"], 8, 8, true),
            (["jobs=1", "codegen-parallel", "codegen-jobs=2"], 1, 1, false),
            (["jobs=8", "codegen-parallel", "codegen-jobs=0"], 8, 8, true),
            (["jobs=8", "codegen-parallel", "codegen-jobs=-2"], 8, 8, true),
            (["jobs=8", "codegen-parallel", "codegen-jobs=999999999999999999999"], 8, 8, true),
            (["jobs=8", "codegen-parallel", "codegen-jobs=invalid", "codegen-jobs=2"], 8, 2, true),
            (["jobs=8", "codegen-parallel", "codegen-jobs=2", "codegen-jobs=4"], 8, 2, true),
            (["jobs=8", "sema-serial", "codegen-parallel", "codegen-jobs=2"], 8, 2, false),
        ]
        for (flags, frontend, codegen, sema) in cases {
            let options = CompilerOptions(
                moduleName: "M", inputs: [], outputPath: "/tmp/out", emit: .kirDump,
                target: defaultTargetTriple(), frontendFlags: flags, includeStdlib: false
            )
            #expect(options.frontendJobs == frontend, "flags=\(flags)")
            #expect(options.codegenWorkers == codegen, "flags=\(flags)")
            #expect(options.semaParallelEnabled == sema, "flags=\(flags)")
        }
    }

    // MARK: - Sequential vs parallel AST equivalence

    @Test func testSequentialAndParallelProduceSameAST() throws {
        let sources = generateSources(count: 15)

        let (seqCtx, _) = try runFrontendTimed(sources: sources, jobs: 1)
        let (parCtx, _) = try runFrontendTimed(sources: sources, jobs: 4)

        let seqAST = try #require(seqCtx.ast)
        let parAST = try #require(parCtx.ast)

        #expect(seqAST.sortedFiles.count == parAST.sortedFiles.count)
        #expect(seqAST.declarationCount == parAST.declarationCount)

        // Verify file order matches.
        for (seqFile, parFile) in zip(seqAST.sortedFiles, parAST.sortedFiles) {
            #expect(seqFile.fileID == parFile.fileID, "File order must be deterministic")
            #expect(
                seqFile.topLevelDecls.count == parFile.topLevelDecls.count,
                "Declaration count must match for file \(seqFile.fileID.rawValue)"
            )

            // Verify declaration names match in order.
            let seqNames = seqFile.topLevelDecls.compactMap { declID -> String? in
                guard let decl = seqAST.arena.decl(declID) else { return nil }
                return topLevelDeclName(decl, interner: seqCtx.interner)
            }
            let parNames = parFile.topLevelDecls.compactMap { declID -> String? in
                guard let decl = parAST.arena.decl(declID) else { return nil }
                return topLevelDeclName(decl, interner: parCtx.interner)
            }
            #expect(
                seqNames == parNames,
                "Declaration names must match between sequential and parallel for file \(seqFile.fileID.rawValue)"
            )
        }
    }

    private func topLevelDeclName(_ decl: Decl, interner: StringInterner) -> String? {
        switch decl {
        case let .classDecl(c): interner.resolve(c.name)
        case let .interfaceDecl(i): interner.resolve(i.name)
        case let .objectDecl(o): interner.resolve(o.name)
        case let .funDecl(f): interner.resolve(f.name)
        default: nil
        }
    }
}
#endif

#if canImport(Testing)
@Suite
struct JVMFrontendFlagTests {
    private func runPreparation(frontendFlags: [String]) throws -> CompilationContext {
        let options = CompilerOptions(
            moduleName: "Flags",
            inputs: [],
            outputPath: "/private/tmp/flags.jar",
            emit: .jvmJar,
            target: .hostDefault(),
            frontendFlags: frontendFlags,
            stdlibOnly: true
        )
        let context = CompilationContext(
            options: options,
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        try JVMPreparationPhase().run(context)
        return context
    }

    @Test func semaParallelFlagsAreAllowed() throws {
        for flags in [["jobs=4"], ["jobs=4", "sema-parallel"], ["jobs=4", "sema-serial"], ["sema-serial"]] {
            let context = try runPreparation(frontendFlags: flags)
            #expect(!context.diagnostics.hasError, "flags \(flags): \(context.diagnostics.diagnostics)")
        }
    }

    @Test func unsupportedFrontendFlagIsStillRejected() throws {
        let context = try runPreparation(frontendFlags: ["sema-cache"])
        #expect(context.diagnostics.hasError)
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-JVM-0001" })
    }
}
#endif
