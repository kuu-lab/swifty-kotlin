#if canImport(Testing)
@testable import CompilerCore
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
#endif
