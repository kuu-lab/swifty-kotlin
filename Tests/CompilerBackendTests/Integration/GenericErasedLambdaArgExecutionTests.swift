import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct GenericErasedLambdaArgExecutionTests {
    @Test
    func nullableStringThroughImportedInlineBody() throws {
        TestStdlibCache.shared.prepare()
        let source = try diffCaseSource("kotlin_test_null.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "present\n7\nExpected value to be null, but was: <value>.\ncustom. Expected value to be not null.\n. Expected value to be null, but was: <1>.\n0\nlazy null message. Expected value to be null, but was: <value>.\n1\nblock\n1\ndeprecated failure. Expected value to be not null.\n1\n",
            moduleName: "NullableStringImportedInline",
            allowDefaultStdlibLibrary: true,
            optLevel: OptimizationLevel.O0
        )
    }

    @Test
    func inferredGenericUncheckedCastResultThroughNullAssertion() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            """
            @Suppress("UNCHECKED_CAST")
            fun <T> f() = 1L as T
            fun main() {
                val x: Int = f()!!
                println(x)
            }
            """,
            expectedOutput: "1\n",
            moduleName: "KUU3538GenericUncheckedCastNullAssertion"
        )
    }

    @Test
    func genericFoldLambdaPrimitiveCheckcastUnbox() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            """
            fun <A> fold(seed: A, step: (Int, A) -> A): A = step(1, seed)
            fun <A> foldLongFirst(seed: A, step: (Long, A) -> A): A = step(1L, seed)
            fun <A> foldMiddle(seed: A, step: (A, Int, A) -> A): A = step(seed, 2, seed)
            fun main() {
                println(fold(0) { element: Int, accumulator: Long -> accumulator + element })
                println(fold(0L) { element: Int, accumulator: Long -> accumulator + element })
                println(fold<Long>(0) { element: Int, accumulator: Long -> accumulator + element })
                println(fold(0) { element: Int, accumulator: Int -> accumulator + element })
                println(foldLongFirst(0L) { element: Long, accumulator: Long -> accumulator + element })
                println(foldMiddle(0L) { a: Long, e: Int, b: Long -> a + e + b })
            }
            """,
            expectedOutput: "1\n1\n1\n1\n1\n2\n",
            moduleName: "KUU3689GenericFoldLambdaPrimitiveCheckcastUnbox",
            allowDefaultStdlibLibrary: true
        )
    }
}
