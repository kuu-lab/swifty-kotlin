#if canImport(Testing)
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func systemOutPrintlnWritesToStandardOutput() throws {
        try compileAndRunKotlin(
            """
            fun main(){System.out.println("ok");System.err.println("error")}
            """,
            expectedOutput: "ok\n",
            expectedErrorOutput: "error\n"
        )
    }

    @Test
    func systemOutCloseDropsSubsequentWrites() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                val wrapped = java.io.ByteArrayOutputStream()
                val stream = java.io.PrintStream(wrapped)
                stream.print("a")
                stream.close()
                stream.print("dropped")
                System.out.println(wrapped.toString())
                System.out.close()
                System.out.println("dropped-too")
            }
            """,
            expectedOutput: "a\n"
        )
    }
}
#endif
