import Testing

extension BundledStdlibExecutionTests {

    @Test
    func adaptedPrimitiveToStringReferenceIsNotKFunction() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                val boolean: (Boolean) -> Unit = Boolean::toString
                val char: (Char) -> Unit = Char::toString
                println(boolean is kotlin.reflect.KFunction<*>)
                println(char is kotlin.reflect.KFunction<*>)
                boolean(true)
                char('A')
                println("done")
            }
            """,
            expectedOutput: "false\nfalse\ndone\n",
            moduleName: "KUU3638AdaptedPrimitiveToStringReference"
        )
    }
}
