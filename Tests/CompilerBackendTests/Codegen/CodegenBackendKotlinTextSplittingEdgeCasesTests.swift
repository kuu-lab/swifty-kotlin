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
            val string = "abcde"
            val chars: CharSequence = StringBuilder("abcde")

            println(string.chunked(2))
            println(chars.chunked(2))
            println(string.chunked(2) { it.toString().uppercase() })
            println(chars.chunked(2) { it.toString().uppercase() })

            println(string.windowed(3, 2, true))
            println(chars.windowed(3, 2, true))
            println(string.windowed(3, 2, true) { it.length })
            println(chars.windowed(3, 2, true) { it.length })

            println(string.chunkedSequence(2).toList())
            println(chars.chunkedSequence(2).toList())
            println(string.chunkedSequence(2) { it.toString().uppercase() }.toList())
            println(chars.chunkedSequence(2) { it.toString().uppercase() }.toList())
            println(string.windowedSequence(3, 2, false).toList())
            println(chars.windowedSequence(3, 2, false).toList())
            println(string.windowedSequence(3, 2, true) { it.length }.toList())
            println(chars.windowedSequence(3, 2, true) { it.length }.toList())

            println(string.zip("XYZ"))
            println(chars.zip("XYZ"))
            println(string.zip("XYZ") { left, right -> "$left$right" })
            println(chars.zip("XYZ") { left, right -> "$left$right" })
            println(string.zipWithNext())
            println(chars.zipWithNext())
            println(string.zipWithNext { left, right -> "$left$right" })
            println(chars.zipWithNext { left, right -> "$left$right" })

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
                [ab, cd, e]
                [ab, cd, e]
                [AB, CD, E]
                [AB, CD, E]
                [abc, cde, e]
                [abc, cde, e]
                [3, 3, 1]
                [3, 3, 1]
                [ab, cd, e]
                [ab, cd, e]
                [AB, CD, E]
                [AB, CD, E]
                [abc, cde]
                [abc, cde]
                [3, 3, 1]
                [3, 3, 1]
                [(a, X), (b, Y), (c, Z)]
                [(a, X), (b, Y), (c, Z)]
                [aX, bY, cZ]
                [aX, bY, cZ]
                [(a, b), (b, c), (c, d), (d, e)]
                [(a, b), (b, c), (c, d), (d, e)]
                [ab, bc, cd, de]
                [ab, bc, cd, de]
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

    @Test func testSourceIteratorCapturingStringPreservesIntElements() throws {
        let source = """
        class StringBackedIntSequence(private val source: String) : Sequence<Int> {
            override fun iterator(): Iterator<Int> {
                val capturedSource = source
                return object : Iterator<Int> {
                    private var index = 0

                    override fun hasNext(): Boolean = index < capturedSource.length

                    override fun next(): Int {
                        val value = index + 1
                        index++
                        return value
                    }
                }
            }
        }

        fun main() {
            println(StringBackedIntSequence("abc").toList())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "StringBackedIntSequence",
            expected: "[1, 2, 3]\n"
        )
    }
}
#endif
