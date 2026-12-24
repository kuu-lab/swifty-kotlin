@testable import CompilerCore
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct StdlibSemaSnapshotTests {
    @Test
    func timingEligibilityExplainsRejectionsWithoutBuildingSnapshot() {
        let base = CompilerOptions(
            moduleName: "SnapshotEligibility", inputs: ["Input.kt"], outputPath: "",
            emit: .kirDump, target: .hostDefault(), includeStdlib: true,
            allowDefaultStdlibLibrary: false
        )
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: base) == nil)
        var options = base
        options.frontendFlags = ["time-phases"]
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "frontend-flags")
        options = base
        options.includeStdlib = false
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "stdlib-disabled")
        options = base
        options.stdlibOnly = true
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "stdlib-producer")
        options = base
        options.stdlibProfile = .minimal
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "profile")
        options = base
        options.emit = .executable
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "emit")
        options = base
        options.target = TargetTriple(arch: "wasm32", vendor: "unknown", os: "wasi", osVersion: nil)
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "target")
        options = base
        options.searchPaths = ["/virtual/library"]
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "library-search-paths")
        options = base
        options.incrementalCachePath = "/virtual/cache"
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "incremental-cache")
        options = base
        options.inputs = []
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "no-inputs")
        options.inputs = ["__bundled_example.kt"]
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "bundled-inputs")
    }

    @Test
    func timingDoesNotChangeOptionsOrInjectStdlibForBareContext() throws {
        let timer = PhaseTimer()
        timer.beginPhase("TestSema.context")
        let input = "/virtual/Input.kt"
        let context = makeCompilationContext(
            inputs: [input], includeStdlib: false, reuseBundledStdlib: true, timing: timer
        )
        _ = context.sourceManager.addFile(path: input, contents: Data("fun value(): Int = 1".utf8))
        timer.endPhase()
        #expect(context.phaseTimer === timer)
        #expect(context.options.frontendFlags.isEmpty)
        #expect(context.stdlibSemaSnapshot == nil)
        try runSema(context, timing: timer)
        #expect(context.errorDiagnostics.isEmpty)
        let records = timer.phaseRecords
        #expect(records.map(\.name) == ["TestSema.context", "TestSema.frontend", "TestSema.sema"])
        #expect(records[0].subRecords.contains { $0.name == "snapshot.ineligible.stdlib-disabled" })
        #expect(records[1].subRecords.contains { $0.name == "BuildAST" })
        #expect(records[2].subRecords.contains { $0.name == "TypeCheckSema" })
    }

    @Test
    func sourceCompilationsReuseSnapshotWithIndependentSemaState() throws {
        let first = try compileHeaders(["""
        package first
        fun snapshotOnlyInFirst(): List<Int> = listOf(1)
        """])
        let second = try compileHeaders([
            "package second\nfun producer(): List<String> = listOf(\"two\")",
            "package second\nfun snapshotOnlyInSecond(): String = producer()[0]",
        ])

        let snapshot = try #require(first.stdlibSemaSnapshot)
        #expect(second.stdlibSemaSnapshot === snapshot)
        let firstAST = try #require(first.ast)
        let secondAST = try #require(second.ast)
        #expect(snapshot.canRestoreSema(in: firstAST))
        #expect(snapshot.canRestoreSema(in: secondAST))
        #expect(snapshot.canRestoreHeaders(in: firstAST))
        #expect(snapshot.canRestoreHeaders(in: secondAST))
        let firstSema = try #require(first.sema)
        let secondSema = try #require(second.sema)
        #expect(firstSema.symbols !== secondSema.symbols)
        #expect(firstSema.types !== secondSema.types)
        #expect(firstSema.bindings !== secondSema.bindings)
        #expect(firstAST.arena !== secondAST.arena)

        let list = ["kotlin", "collections", "List"].map(second.interner.intern)
        let stdlibSymbol = try #require(secondSema.symbols.lookupNominal(fqName: list))
        let fileID = try #require(secondSema.symbols.sourceFileID(for: stdlibSymbol))
        #expect(second.sourceManager.origin(of: fileID) == .bundledStdlib)
        let stdlibFile = try #require(secondAST.file(for: fileID))
        #expect(stdlibFile.topLevelDecls.contains { secondSema.bindings.declSymbols[$0] == stdlibSymbol })
        #expect(secondSema.symbols.lookup(fqName: ["second", "snapshotOnlyInSecond"].map(second.interner.intern)) != nil)
        #expect(secondSema.symbols.lookup(fqName: ["first", "snapshotOnlyInFirst"].map(second.interner.intern)) == nil)
        #expect(firstAST.files.filter { first.sourceManager.origin(of: $0.fileID) == .user }.count == 1)
        #expect(secondAST.files.filter { second.sourceManager.origin(of: $0.fileID) == .user }.count == 2)
    }

    @Test
    func bundledNamespaceRunsSharedHeaderSetupAndNoStdlibSkipsSnapshot() throws {
        let inKotlin = try compileHeaders(["""
        package kotlin.snapshottest
        fun values(): List<Int> = listOf(1)
        """])
        let snapshot = try #require(inKotlin.stdlibSemaSnapshot)
        let ast = try #require(inKotlin.ast)
        #expect(!snapshot.canRestoreSema(in: ast))

        let withNominal = try compileHeaders(["class Holder(val values: List<Int>)"])
        let nominalAST = try #require(withNominal.ast)
        #expect(withNominal.stdlibSemaSnapshot === snapshot)
        #expect(snapshot.canRestoreSema(in: nominalAST))
        #expect(!snapshot.canRestoreHeaders(in: nominalAST))

        let withoutStdlib = try compileHeaders(["fun value(): Int = 1"], includeStdlib: false)
        #expect(withoutStdlib.stdlibSemaSnapshot == nil)
    }

    private func compileHeaders(_ sources: [String], includeStdlib: Bool = true) throws -> CompilationContext {
        var result: CompilationContext?
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(
                inputs: paths, includeStdlib: includeStdlib, reuseBundledStdlib: true
            )
            try runFrontend(ctx)
            try LargeStackExecutor.run { try DataFlowSemaPhase().run(ctx) }
            #expect(ctx.errorDiagnostics.isEmpty)
            result = ctx
        }
        return try #require(result)
    }
}
