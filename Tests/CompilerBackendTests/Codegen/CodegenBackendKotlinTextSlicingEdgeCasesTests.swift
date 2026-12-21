#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendKotlinTextSlicingEdgeCasesTests {

    @Test func testKotlinTextSubSequenceEdgeCases() throws {
        let source = """
        @Suppress("KSWIFTK-SEMA-DEPRECATED")
        fun main() {
            // normal subSequence (delegates to substring)
            println("hello world".subSequence(6, 11))
            println("hello world".subSequence(0, 5))

            // empty result (start == end)
            println("hello".subSequence(2, 2))

            // single char
            println("hello".subSequence(1, 2))

            // whole string
            println("hi".subSequence(0, 2))

            // subSequence on empty string, start=0 end=0 OK
            println("".subSequence(0, 0))

            // out-of-range start: negative
            try {
                println("hello".subSequence(-1, 2))
            } catch (e: Throwable) {
                println("oob-subSequence-neg")
            }

            // out-of-range end beyond length
            try {
                println("hello".subSequence(0, 99))
            } catch (e: Throwable) {
                println("oob-subSequence-end")
            }

            // start > end
            try {
                println("hello".subSequence(3, 1))
            } catch (e: Throwable) {
                println("oob-subSequence-startgtend")
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextSubSequenceEdgeCases",
            expected:
                """
                world
                hello

                e
                hi

                oob-subSequence-neg
                oob-subSequence-end
                oob-subSequence-startgtend
                """
                + "\n"
        )
    }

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
