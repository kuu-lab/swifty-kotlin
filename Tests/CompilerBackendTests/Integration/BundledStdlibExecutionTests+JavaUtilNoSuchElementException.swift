@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testJavaUtilNoSuchElementExceptionImportConstructsAndCatches() throws {
        try compileAndRunKotlin(
            """
            import java.util.NoSuchElementException
            import java.util.NoSuchElementException as JavaNoSuchElementException

            fun main() {
                val noArgument = NoSuchElementException()
                check(noArgument.message == null)

                val created = JavaNoSuchElementException("empty")
                val kotlinType: kotlin.NoSuchElementException = created
                check(kotlinType === created)
                check(kotlinType.message == "empty")
                check(kotlinType.toString() == "java.util.NoSuchElementException: empty")

                try {
                    throw created
                } catch (caught: NoSuchElementException) {
                    check(caught === created)
                    println(caught.message)
                }
            }
            """,
            expectedOutput: "empty\n",
            moduleName: "KUU2296JavaUtilNoSuchElementException",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0
        )
    }
}
