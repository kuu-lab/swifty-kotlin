#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendKotlinTextSplittingEdgeCasesTests {

    @Test func testKotlinTextSplitWithLimitEdgeCases() throws {
        let source = """
        fun main() {
            println("a,b,c,d".split(",", limit = 2))
            println("a,b,c".split(",", limit = 0))
            try {
                println("a,b,c".split(",", limit = -1))
            } catch (failure: IllegalArgumentException) {
                println(failure.message)
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextSplitWithLimitEdgeCases",
            expected:
                """
                [a, b,c,d]
                [a, b, c]
                Limit must be non-negative, but was -1
                """
                + "\n"
        )
    }

    @Test func testKotlinTextChunkWindowZipAcrossCharSequences() throws {
        let source = """
        fun main() {
            val chars: CharSequence = StringBuilder("abcde")

            var transformCalls = 0
            val lazy: Sequence<String> = chars.windowedSequence(2) { window: CharSequence ->
                transformCalls++
                window.toString()
            }
            println(transformCalls)
            println(lazy.iterator().next())
            println(transformCalls)

            try {
                chars.chunked(0)
            } catch (e: IllegalArgumentException) {
                println(e.message)
            }
            try {
                chars.windowed(2, 0)
            } catch (e: IllegalArgumentException) {
                println(e.message)
            }
            try {
                chars.windowedSequence(0).toList()
            } catch (e: IllegalArgumentException) {
                println(e.message)
            }
            try {
                chars.windowedSequence(2, 0).toList()
            } catch (e: IllegalArgumentException) {
                println(e.message)
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextChunkWindowZipAcrossCharSequences",
            expected:
                """
                0
                ab
                1
                size 0 must be greater than zero.
                Both size 2 and step 0 must be greater than zero.
                Both size 0 and step 1 must be greater than zero.
                Both size 2 and step 0 must be greater than zero.
                """
                + "\n"
        )
    }

    @Test func testKotlinTextWindowedTransformDefaultArgsAndInvalidSize() throws {
        let source = """
        fun main() {
            val chars: CharSequence = "hello"

            try {
                "abc".chunked(0) { it.length }
            } catch (e: IllegalArgumentException) {
                println(e.message)
            }
            try {
                "abc".windowed(0) { it.length }
            } catch (e: IllegalArgumentException) {
                println(e.message)
            }
            try {
                "abc".windowed(2, 0) { it.length }
            } catch (e: IllegalArgumentException) {
                println(e.message)
            }
            try {
                chars.windowed(0, 1, false) { it.length }
            } catch (e: IllegalArgumentException) {
                println(e.message)
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextWindowedTransformDefaultArgsAndInvalidSize",
            expected:
                """
                size 0 must be greater than zero.
                Both size 0 and step 1 must be greater than zero.
                Both size 2 and step 0 must be greater than zero.
                Both size 0 and step 1 must be greater than zero.
                """
                + "\n"
        )
    }

}
#endif
