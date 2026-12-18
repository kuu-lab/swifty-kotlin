@testable import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct KUU3419SuspendDefaultArgumentTests {
    @Test
    func suspendLambdaCallsDefaultedSuspendFunctions() throws {
        try compileAndRunKotlin(
            """
            import kotlin.coroutines.*

            private class Success : Throwable()
            private var counter = 0

            private suspend fun suspendThenThrow(): Nothing = throw Success()
            private suspend fun foo(x: Int = 1): Nothing = suspendThenThrow()

            fun main() {
                val continuation = object : Continuation<Unit> {
                    override val context: CoroutineContext = EmptyCoroutineContext
                    override fun resumeWith(result: Result<Unit>) {
                        result.getOrThrow()
                        println(counter)
                    }
                }

                suspend {
                    try { foo() } catch (e: Success) { counter++ }
                    try {
                        object {
                            suspend fun foo(x: Int = 1): Nothing = suspendThenThrow()
                        }.foo()
                    } catch (e: Success) { counter++ }
                    Unit
                }.startCoroutine(continuation)
            }
            """,
            expectedOutput: "2\n",
            moduleName: "KUU3419SuspendDefaultArgument"
        )
    }
}

@Suite
struct KUU3429IndexedPostfixTailPositionTests {
    @Test
    func indexedPostfixMutationAtLambdaTailReturnsOldValue() throws {
        try compileAndRunKotlin(
            """
            operator fun String.inc() = this + "i"
            operator fun String.dec() = this + "d"

            object A {
                var x = "s"
                operator fun get(vararg a: String): String { return x }
                operator fun set(vararg a: String, value: String) { x = value }
            }

            fun main() {
                val increment = { A["m"]++ }
                println(increment())
                println(A.x)

                val decrement = { A["n"]-- }
                println(decrement())
                println(A.x)
            }
            """,
            expectedOutput: "s\nsi\nsi\nsid\n",
            moduleName: "KUU3429IndexedPostfixTail"
        )
    }
}

@Suite(.serialized)
struct KUU3458CrossTypeEqualsTests {
    @Test
    func primitiveEqualsRequiresMatchingRuntimeTypes() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        TestStdlibCache.shared.prepare()

        try compileAndRunKotlin(
            """
            fun main() {
                println(1.equals(1L))
                println(1L.equals(1))
                println(1.equals('1'))
                println('1'.equals(49))
                println(1.0.equals(1L))
                println(1.toByte().equals(1))
                println(1.toShort().equals(1))
                println(1u.equals(1))
                println(1.equals(1))
                println(1L.equals(1L))
                println('1'.equals('1'))
                println(1.0.equals(1.0))
            }
            """,
            expectedOutput: "false\nfalse\nfalse\nfalse\nfalse\nfalse\nfalse\nfalse\ntrue\ntrue\ntrue\ntrue\n",
            moduleName: "KUU3458CrossTypeEquals",
            optLevel: try #require(OptimizationLevel(rawValue: optimization))
        )
    }
}
