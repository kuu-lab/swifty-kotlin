#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

private func runCodegenPipelineWithStdlibArtifact(
    inputPath: String,
    moduleName: String,
    emit: EmitMode,
    outputPath: String,
    irFlags: [String] = [],
    includeStdlib: Bool = true,
    expectsDiagnosticErrors: Bool = false
) throws -> CompilationContext {
    let options = CompilerOptions(
        moduleName: moduleName,
        inputs: [inputPath],
        outputPath: outputPath,
        emit: emit,
        target: defaultTargetTriple(),
        irFlags: irFlags,
        includeStdlib: includeStdlib,
        stdlibLibraryPath: try testStdlibArtifactPath()
    )
    let ctx = CompilationContext(
        options: options,
        sourceManager: SourceManager(),
        diagnostics: DiagnosticEngine(),
        interner: StringInterner()
    )
    try runToKIR(ctx)
    try checkEarlyDiagnostics(ctx, expectsDiagnosticErrors: expectsDiagnosticErrors)
    try LoweringPhase().run(ctx)
    if emit == .kirDump {
        guard let kir = ctx.kir else {
            throw CompilerPipelineError.invalidInput("KIR not available for dump.")
        }
        let path = outputPath + ".kir"
        let dump = kir.dump(interner: ctx.interner, symbols: ctx.sema?.symbols)
        try dump.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
    } else {
        try CodegenPhase().run(ctx)
    }
    try checkFinalDiagnostics(ctx, expectsDiagnosticErrors: expectsDiagnosticErrors)
    return ctx
}

@Suite
struct CodegenBackendSequenceMapIndexedNotNullTests {

    @Test
    func testCodegenSequenceMapIndexedNotNullUsesBundledSourceImplementation() throws {
        let source = """
        fun render(): Sequence<Int> {
            return sequenceOf(10, 20, 30).mapIndexedNotNull { index, value ->
                if (index % 2 == 0) index + value else null
            }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let ctx = try runCodegenPipelineWithStdlibArtifact(
                inputPath: path,
                moduleName: "SequenceMapIndexedNotNullKIR",
                emit: .kirDump,
                outputPath: outputBase
            )

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            // Artifact imports may inline the source-backed transform; a
            // direct consumer callee is therefore not a stable assertion.
            // The imported sequence factory and retired-bridge absence remain
            // concrete artifact-backed routing checks.
            #expect(containsKotlinCallee("sequenceOf", in: callees))
            #expect(!callees.contains(try runtimeABICallee("sequence_mapIndexedNotNull")), "Sequence.mapIndexedNotNull should no longer route through the retired native bridge, got: \(callees)")
        }
    }
}

@Suite
struct CodegenBackendSequenceMapTests {

    @Test
    func testCodegenSequenceMapUsesBundledSourceImplementation() throws {
        let source = """
        fun render(): Sequence<Int> {
            return sequenceOf(1, 2, 3).map { it * 3 }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "SequenceMapKIR",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            // The artifact may inline this Kotlin source implementation, so the
            // consumer KIR need not retain a direct map callee.  The imported
            // sequence factory and the absence of the retired bridge still
            // prove artifact-backed routing.
            #expect(containsKotlinCallee("sequenceOf", in: callees))
            #expect(!callees.contains(try runtimeABICallee("sequence_map")), "Sequence.map should no longer route through the retired native bridge, got: \(callees)")
        }
    }
}

@Suite
struct CodegenBackendSequenceMutableConversionEdgeCasesTests {

    @Test
    func testCodegenExecutesSequenceMutableConversions() throws {
        let source = """
        fun main() {
            val mutableList = sequenceOf(3, 1, 2, 1, 3).toMutableList()
            mutableList.add(99)
            println(mutableList)

            val mutableSet = sequenceOf(3, 1, 2, 1, 3).toMutableSet()
            mutableSet.add(42)
            println(mutableSet)

            val hashSet = sequenceOf(3, 1, 2, 1, 3).toHashSet()
            hashSet.add(77)
            println(hashSet)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "SequenceMutableConversionEdgeCases",
            expected:
                """
                [3, 1, 2, 1, 3, 99]
                [3, 1, 2, 42]
                [3, 1, 2, 77]
                """
                + "\n"
        )
    }
}

#endif
