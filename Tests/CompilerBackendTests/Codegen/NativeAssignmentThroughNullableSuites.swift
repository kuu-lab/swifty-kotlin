#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct NativeNullableZeroTests {
    @Test
    func nativeElvisPreservesScalarZeroButFallsBackForNull() throws {
        try assertKotlinOutput(
            """
            enum class Choice { FIRST, SECOND }
            fun number(x: Int?): Int = x ?: 42
            fun ordinal(x: Choice?): Int = (x ?: Choice.SECOND).ordinal
            fun encoding(x: Charset?): String = (x ?: Charsets.UTF_16).name()
            fun text(x: String?): String = x ?: "fallback"
            fun main() {
                println(number(0))
                println(number(null))
                println(ordinal(Choice.FIRST))
                println(ordinal(null))
                println(encoding(Charsets.UTF_8))
                println(encoding(null))
                println(text(null))
            }
            """,
            moduleName: "NativeNullableZero",
            expected: "0\n42\n0\n1\nUTF-8\nUTF-16\nfallback\n"
        )
    }
}
#endif
