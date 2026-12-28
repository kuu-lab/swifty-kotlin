import Testing

@Suite(.serialized)
struct CallableReferenceAdaptationExecutionTests {
    @Test func contextCallableReferenceRunsThroughGenericWrapper() throws {
        try compileAndRunKotlin(
            """
            context(c: String) fun ctxLen(): Int = c.length
            fun <T> withCtx(v: String, f: context(String) () -> T): T = with(v) { f() }
            fun <T> adapterIdentity(value: T): T = value
            fun interface TextAction { fun run(value: String): String }
            fun useText(action: TextAction): String = action.run("sam")
            fun main() {
                println(withCtx("hi", ::ctxLen))
                val adapted: (Int) -> Int = ::adapterIdentity
                println(adapted(3))
                println(useText(::adapterIdentity))
            }
            """,
            expectedOutput: "2\n3\nsam\n",
            moduleName: "KUU3355ContextCallableReference"
        )
    }

}
