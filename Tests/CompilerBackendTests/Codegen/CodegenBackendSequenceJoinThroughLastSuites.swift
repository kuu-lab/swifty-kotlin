#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendSequenceJoinToStringTests {
    @Test func testCodegenSequenceJoinToStringDoesNotUseRuntimeHelper() throws {
        let source = """
        fun render(): String {
            return sequenceOf(1, 2, 3).joinToString(separator = ":", prefix = "[", postfix = "]")
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "SequenceJoinToStringKIR",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            try expectDeclaredRuntimeCalls(in: body, ctx: ctx)
            try expectSourceBackedCall("joinToString", in: ctx)
            #expect(containsKotlinCallee("joinToString", in: callees) || containsKotlinCallee("joinToString$default", in: callees))
        }
    }
}

@Suite
struct CodegenBackendSequenceLastIndexOfTests {

    @Test
    func testCodegenSequenceLastIndexOfReturnsFinalMatchingIndexOrMinusOne() throws {
        let source = """
        fun main() {
            val ints = sequenceOf(1, 2, 3, 2)
            println(ints.lastIndexOf(2))
            println(ints.lastIndexOf(4))

            val words = sequenceOf("alpha", "beta", "alpha")
            println(words.lastIndexOf("alpha"))
            println(words.lastIndexOf("gamma"))
        }
        """

        try assertKotlinOutput(source, moduleName: "SequenceLastIndexOfRuntime", expected: "3\n-1\n2\n-1\n")
    }

    @Test
    func testCodegenSequenceLastIndexOfUsesRuntimeHelper() throws {
        let source = """
        fun render(): Int {
            return sequenceOf(1, 2, 3, 2).lastIndexOf(2)
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "SequenceLastIndexOfKIR",
                emit: .kirDump
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            let legacyCallee = try runtimeABICallee("sequence_lastIndexOf")
            #expect(
                containsKotlinCallee("lastIndexOf", in: callees) && !callees.contains(legacyCallee),
                "Expected Sequence.lastIndexOf to resolve through the stdlib artifact, got callees: \(callees.sorted())"
            )
        }
    }

}
#endif
