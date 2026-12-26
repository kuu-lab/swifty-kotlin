#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

@Suite
struct WhenSubjectDeclarationCodegenTests {
    @Test func valueClassSubjectMatchesExtensionPropertyValue() throws {
        try assertKotlinOutput(
            """
            value class IL(val value: Long)
            val Number.toIL get() = IL(this.toLong())

            fun main() {
                val value = 0
                val result = when (val subject = value.toIL) {
                    0.toIL -> "OK"
                    else -> "bad"
                }
                println(result)
            }
            """,
            moduleName: "WhenValueClassExtensionProperty",
            expected: "OK\n"
        )
    }
}
#endif
