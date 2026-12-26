#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendSequenceForEachTests {

    @Test
    func testCodegenSequenceForFamilyUsesBundledSource() throws {
        let source = """
        fun process(seq: Sequence<Int>) {
            seq.forEach { value -> println(value) }
            seq.forEachIndexed { index, value -> println(index + value) }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: "SequenceForFamilyKIR",
                emit: .kirDump,
                outputPath: outputBase
            )

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "process", in: module, interner: ctx.interner)
            try expectDeclaredRuntimeCalls(in: body, ctx: ctx)
            try expectSourceBackedCall("forEach", in: ctx)
            try expectSourceBackedCall("forEachIndexed", in: ctx)
        }
    }
}

@Suite
struct CodegenBackendSequenceMapIndexedTests {

    @Test
    func testCodegenSequenceMapIndexedUsesBundledSourceImplementation() throws {
        let source = """
        fun render(): Sequence<Int> {
            return sequenceOf(10, 20, 30).mapIndexed { index, value -> index + value }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "SequenceMapIndexedKIR",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            // The artifact may inline this Kotlin source implementation, so a
            // direct mapIndexed callee is not stable in consumer KIR.  The
            // imported sequence factory and retired-bridge absence are stable.
            #expect(containsKotlinCallee("sequenceOf", in: callees))
            #expect(!callees.contains(try runtimeABICallee("sequence_mapIndexed")), "Sequence.mapIndexed should no longer route through the retired native bridge, got: \(callees)")
        }
    }
}

@Suite
struct CodegenBackendSequenceMapNotNullTests {

    @Test
    func testCodegenSequenceMapNotNullUsesBundledSourceImplementation() throws {
        let source = """
        fun render(): Sequence<Int> {
            return sequenceOf(1, 2, 3, 4).mapNotNull {
                if (it % 2 == 0) it * 10 else null
            }
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "SequenceMapNotNullKIR",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            // Artifact imports may inline the source-backed transform; the
            // imported sequence factory plus retired-bridge absence is the
            // stable consumer invariant.
            #expect(containsKotlinCallee("sequenceOf", in: callees))
            #expect(!callees.contains(try runtimeABICallee("sequence_mapNotNull")))
        }
    }
}
#endif
