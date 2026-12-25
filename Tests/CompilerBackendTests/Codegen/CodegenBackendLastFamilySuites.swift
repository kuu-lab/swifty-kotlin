#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendIterableLastFamilyTests {


    @Test
    func testCodegenIterableLastFamilyUsesBundledSourceCalls() throws {
        let source = """
        fun render(values: Iterable<Int>, element: Int): Int {
            values.last()
            values.last { it > 0 }
            values.lastIndexOf(element)
            values.lastOrNull()
            return values.lastOrNull { it > 0 } ?: -1
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "IterableLastFamilyKIR",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            #expect(containsKotlinCallee("last", in: callees))
            #expect(containsKotlinCallee("lastIndexOf", in: callees))
            #expect(containsKotlinCallee("lastOrNull", in: callees))
            #expect(!callees.contains(try runtimeABICallee("iterable_last")))
        }
    }
}

@Suite
struct CodegenBackendSequenceLastTests {

    @Test
    func testCodegenSequenceLastUsesRuntimeHelper() throws {
        let source = """
        fun render(): Int {
            return sequenceOf(1, 2, 3).last()
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "SequenceLastKIR",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            let legacyCallee = try runtimeABICallee("sequence_last")
            #expect(
                containsKotlinCallee("last", in: callees) && !callees.contains(legacyCallee),
                "Expected Sequence.last to resolve through the stdlib artifact, got callees: \(callees.sorted())"
            )
        }
    }
}
#endif
