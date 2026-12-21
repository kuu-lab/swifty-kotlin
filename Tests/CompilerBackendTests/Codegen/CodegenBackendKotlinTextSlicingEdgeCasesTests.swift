#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendKotlinTextSlicingEdgeCasesTests {

    @Test func testKotlinTextCodePointCountEdgeCases() throws {
        let source = """
        fun main() {
            val text = "a😀b"

            println("abc".codePointCount())
            println("😀".codePointCount())
            println(text.codePointCount())
            println(text.codePointCount(1))
            println(text.codePointCount(1, 3))
            println(text.codePointCount(0, 2))
            println(text.codePointCount(endIndex = 3))

            val asSequence: CharSequence = text
            println(asSequence.codePointCount(1, 3))

            try {
                println(text.codePointCount(-1, 1))
            } catch (e: Throwable) {
                println("oob-codepoint-start")
            }

            try {
                println(text.codePointCount(0, 99))
            } catch (e: Throwable) {
                println("oob-codepoint-end")
            }

            try {
                println(text.codePointCount(3, 1))
            } catch (e: Throwable) {
                println("oob-codepoint-order")
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextCodePointCountEdgeCases",
            expected:
                """
                3
                1
                3
                2
                1
                2
                2
                1
                oob-codepoint-start
                oob-codepoint-end
                oob-codepoint-order
                """
                + "\n"
        )
    }
}
#endif
