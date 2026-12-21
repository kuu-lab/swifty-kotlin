#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendSequenceLazyEdgeCasesTests {

    @Test
    func testNullableGenerateSequenceLambdaInference() throws {
        let source = try diffCaseSource("generate_sequence_nullable_lambda.kt")
        try assertKotlinOutput(
            source,
            moduleName: "NullableGenerateSequenceLambdaInference",
            expected: "[1, 1, 1]\n[1, 2, 3]\n[1, 1]\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testSeededGenerateSequenceCallbackABI() throws {
        let source = try diffCaseSource("generate_sequence_seed_callback_abi.kt")

        try assertKotlinOutput(
            source,
            moduleName: "SeededGenerateSequenceCallbackABI",
            expected: "[0, 1, 2]\n1\n2\n5\n[5]\n[1, 2, 4, 8]\n[1, 2, 4, 8]\n[1, 3, 5, 7]\n[1, 3, 5, 7]\n[42, 42]\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testSequenceFilterTakeEvaluatesOnlyNeededElements() throws {
        let source = """
        var counter = 0

        fun main() {
            val result = sequenceOf(1, 2, 3, 4, 5, 6)
                .filter { counter++; it % 2 == 0 }
                .take(2)
                .toList()
            println(result)
            // filter checks 1,2,3,4 to find two even numbers; counter must be <= 4
            println(counter <= 4)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "SequenceFilterTakeLazy",
            expected:
                """
                [2, 4]
                true
                """ + "\n"
        )
    }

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
    func testSequenceBuilderRangeLoopYieldUsesCPSProducer() throws {
        let source = """
        fun main() {
            val seq = sequence {
                for (i in 1..5) {
                    yield(i * i)
                }
            }
            println(seq.toList())
            println(seq.take(3).toList())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "SequenceBuilderRangeLoopYieldCPS",
            expected:
                """
                [1, 4, 9, 16, 25]
                [1, 4, 9]
                """ + "\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testSequenceFilterIsInstanceKeepsMatchingTypes() throws {
        let source = """
        fun main() {
            val values: Sequence<Any> = sequenceOf(1, "two", 3)
            println(values.filterIsInstance<Int>().toList())
        }
        """

        try assertKotlinOutput(source, moduleName: "SequenceFilterIsInstance", expected: "[1, 3]\n")
    }

    @Test
    func testSequenceAsSequenceReturnsSameSequenceSurface() throws {
        let source = """
        fun main() {
            val seq = sequenceOf(1, 2, 3).asSequence()
            println(seq.map { it + 1 }.toList())
        }
        """

        try assertKotlinOutput(source, moduleName: "SequenceAsSequence", expected: "[2, 3, 4]\n")
    }

    @Test
    func testSequenceFilterNotNullDropsNullValues() throws {
        let source = """
        fun main() {
            val values = sequenceOf(1, null, 3)
            println(values.filterNotNull().toList())
        }
        """

        try assertKotlinOutput(source, moduleName: "SequenceFilterNotNullRuntime", expected: "[1, 3]\n")
    }

    @Test
    func testSequenceOfBoxesPrimitiveElementsForFilterIsInstance() throws {
        let source = """
        fun main() {
            val mixed: Sequence<Any> = sequenceOf(1.5, "x", 2.5, 7L, true)
            println(mixed.filterIsInstance<Double>().toList())
            println(mixed.filterIsInstance<Long>().toList())
            println(mixed.filterIsInstance<Boolean>().toList())
            println(mixed.filterIsInstance<String>().toList())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "SequenceOfBoxesPrimitives",
            expected:
                """
                [1.5, 2.5]
                [7]
                [true]
                [x]
                """ + "\n"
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
