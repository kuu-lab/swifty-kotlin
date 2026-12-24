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
            println("a,b,c".split(",", limit = -1))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextSplitWithLimitEdgeCases",
            expected:
                """
                [a, b,c,d]
                [a, b, c]
                [a, b, c]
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
                size must be positive, but was 0
                step must be positive, but was 0
                size must be positive, but was 0
                step must be positive, but was 0
                """
                + "\n"
        )
    }

    @Test func testKotlinTextWindowedTransformDefaultArgsAndInvalidSize() throws {
        let source = """
        fun main() {
            println("hello".windowed(2) { it.length })
            println("hello".windowed(3, 2) { it.length })
            println("hello".windowed(3, 2, true) { it.length })

            val chars: CharSequence = "hello"
            println(chars.windowed(2) { it.length })
            println(chars.windowed(3, 2) { it.length })
            println("hello".windowedSequence(2) { it.length }.toList())
            println("hello".windowedSequence(3, 2) { it.length }.toList())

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
                [2, 2, 2, 2]
                [3, 3]
                [3, 3, 1]
                [2, 2, 2, 2]
                [3, 3]
                [2, 2, 2, 2]
                [3, 3]
                size 0 must be greater than zero.
                size must be positive, but was 0
                step must be positive, but was 0
                size must be positive, but was 0
                """
                + "\n"
        )
    }

}
#endif
