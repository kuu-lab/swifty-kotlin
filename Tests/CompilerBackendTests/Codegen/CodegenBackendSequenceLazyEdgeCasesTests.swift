#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendSequenceLazyEdgeCasesTests {

    // KSP-500: generateSequence's seed and every element produced by nextFunction
    // must be boxed when the sequence is used as Sequence<Any>, matching how
    // sequenceOf(...)/listOf(...) already box their elements. A plain
    // filterIsInstance<Int>() check does NOT catch a boxing regression here:
    // kk_op_is has an "unboxed numeric value matches any numeric type" fallback,
    // so an unboxed Int element coincidentally still passes `is Int`. Checking
    // `is Long`/`is Char` alongside `is Int` is what actually discriminates a
    // boxed element (only `is Int` true) from an unboxed one (all three true).
    @Test
    func testGenerateSequenceElementsAreBoxedNotJustNumericFallback() throws {
        let source = """
        fun main() {
            val values: Sequence<Any> = generateSequence(1) { if (it < 3) it + 1 else null }
            for (v in values.toList()) {
                println("" + (v is Int) + " " + (v is Long) + " " + (v is Char))
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "GenerateSequenceElementsBoxedIfElse",
            expected:
                """
                true false false
                true false false
                true false false
                """ + "\n"
        )
    }

    @Test
    func testGenerateSequenceElementsAreBoxedWithoutIfElseBranch() throws {
        let source = """
        fun main() {
            val naturals: Sequence<Any> = generateSequence(1) { it + 1 }
            for (v in naturals.take(3).toList()) {
                println("" + (v is Int) + " " + (v is Long) + " " + (v is Char))
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "GenerateSequenceElementsBoxedNoIfElse",
            expected:
                """
                true false false
                true false false
                true false false
                """ + "\n"
        )
    }

    @Test
    func testSequenceBuilderYieldAndYieldAll() throws {
        let source = """
        fun main() {
            val seq = sequence {
                yield(1)
                yieldAll(listOf(2, 3, 4))
                yield(5)
            }
            println(seq.toList())
            val chars = sequence {
                yield('a')
                this.yield('b')
            }
            println(chars.toList())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "SequenceBuilderYieldAll",
            expected: "[1, 2, 3, 4, 5]\n[a, b]\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testSequenceOrEmptyUsesBundledSourceCall() throws {
        let source = """
        fun normalize(input: Sequence<Int>?): Sequence<Int> = input.orEmpty()
        """

        let ctx = try loweringContext(from: source, moduleName: "SequenceRegistrationKIR", emit: .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: false)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "normalize", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        try expectDeclaredRuntimeCalls(in: body, ctx: ctx)
        try expectSourceBackedCall("orEmpty", in: ctx)
        #expect(callees.contains("orEmpty"), "Expected the bundled orEmpty call, got: \(callees)")
    }
}
#endif
