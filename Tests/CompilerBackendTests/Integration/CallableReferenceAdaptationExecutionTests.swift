import Testing
import TestStdlibCache

@Suite(.serialized)
struct CallableReferenceAdaptationExecutionTests {
    @Test func contextCallableReferenceRunsThroughGenericWrapper() throws {
        try compileAndRunKotlin(
            """
            context(c: String) fun ctxLen(): Int = c.length
            fun <T> withCtx(v: String, f: context(String) () -> T): T = with(v) { f() }
            fun main() { println(withCtx("hi", ::ctxLen)) }
            """,
            expectedOutput: "2\n",
            moduleName: "KUU3355ContextCallableReference"
        )
    }

    @Test func stringPlusCallableReferenceConcatenatesCharArrayFoldElements() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            """
            fun box() = charArrayOf('O', 'K').fold("", String::plus)
            fun main() { println(box()) }
            """,
            expectedOutput: "OK\n",
            moduleName: "KUU2936StringPlusCallableReferenceFold"
        )
    }

    @Test func innerConstructorReferencePassedToInlineExtensionRetainsOuterCapture() throws {
        try compileAndRunKotlin(
            """
            class A {
                inner class C(val m: String) {
                    fun test(): String {
                        m.f(::C)
                        return m
                    }
                }
            }

            inline fun String.f(g: (String) -> A.C): A.C = g(this)

            fun main() { println(A().C("OK").test()) }
            """,
            expectedOutput: "OK\n",
            moduleName: "KUU3378InnerConstructorReferenceInlineExtension"
        )
    }

    @Test func defaultArgumentCallableReferenceRunsThroughGenericFunction() throws {
        try compileAndRunKotlin(
            """
            fun foo(x: String, y: Char = 'K'): String = x + y
            fun <T, U> call(f: (T) -> U, x: T): U = f(x)
            fun main() { println(call(::foo, "O")) }
            """,
            expectedOutput: "OK\n",
            moduleName: "KUU3350DefaultArgumentCallableReferenceThroughGenericFunction"
        )
    }

    @Test func virtualStringVarargCallableReferenceUsesPackedArrayABI() throws {
        try compileAndRunKotlin(
            """
            open class VirtualWords { open fun take(vararg values: String): String = "base:" + values.size }
            class DerivedWords : VirtualWords() { override fun take(vararg values: String): String = "derived:" + values.size }

            fun main() {
                val receiver: VirtualWords = DerivedWords()
                val scalar: (String) -> String = receiver::take
                println(scalar("x"))
            }
            """,
            expectedOutput: "derived:1\n",
            moduleName: "KUUVirtualStringVarargABI",
            optLevel: .O2
        )
    }

    @Test func importedObjectVarargCallableReferenceAdaptsToSingleArgument() throws {
        try compileAndRunKotlin(
            """
            import Host.foo

            fun withO(fn: (String) -> String): String = fn("O")
            object Host { fun foo(vararg x: String): String = x[0] + "K" }
            fun main() { println(withO(::foo)) }
            """,
            expectedOutput: "OK\n",
            moduleName: "KUU3351ImportedObjectVarargCallableReference"
        )
    }
}
