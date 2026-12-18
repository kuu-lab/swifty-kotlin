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
    @Test
    func testCreateFailureThrowableErasedAnyToStringLength() throws {
        try compileAndRunKotlin(
            """
            @file:Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
            fun main() {
                val marker: Any = kotlin.createFailure(RuntimeException("boom"))
                println(marker.toString().length > 0)
            }
            """,
            expectedOutput: "true\n",
            moduleName: "KUU4545CreateFailureThrowableAnyToString"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testRuntimeThrowableMessageAndCauseVirtualDispatch(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            private inline fun invokeThrowableCallback(callback: (String) -> Unit) {
                callback("value")
            }

            fun main() {
                try {
                    throw IllegalStateException("outer", IllegalStateException("inner"))
                } catch (error: IllegalStateException) {
                    println(error.message)
                    println(error.cause?.message)
                }

                try {
                    invokeThrowableCallback { throw IllegalStateException("from callback") }
                } catch (error: IllegalStateException) {
                    println(error.message)
                }
            }
            """,
            expectedOutput: "outer\ninner\nfrom callback\n",
            moduleName: "ThrowableMessageVirtualDispatch",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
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
