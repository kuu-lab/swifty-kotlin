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

}
#endif
