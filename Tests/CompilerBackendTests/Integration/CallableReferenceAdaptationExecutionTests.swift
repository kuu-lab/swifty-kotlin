import Testing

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

}
