#if canImport(Testing)
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func systemErrPrintlnSeparatesStandardErrorFromStandardOutput() throws {
        try compileAndRunKotlin(
            """
            fun main(){System.err.println("error");println("ok")}
            """,
            expectedOutput: "ok\n",
            expectedErrorOutput: "error\n"
        )
    }

    @Test
    func systemErrPrintsStringsNumbersAndNullWithNewlineOverloads() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                System.err.print("prefix=")
                System.err.println(42)
                System.err.println(null)
                System.err.println()
                println("stdout")
            }
            """,
            expectedOutput: "stdout\n",
            expectedErrorOutput: "prefix=42\nnull\n\n"
        )
    }
}

extension BundledStdlibExecutionTests {
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testThrowableSubclassToStringAcrossPartitionedStdlibABI(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            class NamedThrowable(message: String?) : Throwable(message)

            class CodedException(val code: Int) : Exception() {
                override val message: String get() = "code=$code"
            }

            fun main() {
                val direct = NamedThrowable("subclass")
                println(direct.toString())
                val asAny: Any = CodedException(4)
                println(asAny.toString())
                val asThrowable: Throwable = CodedException(5)
                println(asThrowable.toString())
            }
            """,
            expectedOutput: """
            NamedThrowable: subclass
            CodedException: code=4
            CodedException: code=5
            """ + "\n",
            moduleName: "ThrowableToStringABI",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
#endif
