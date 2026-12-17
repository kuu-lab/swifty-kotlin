#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendKotlinTextCaseAndComparisonEdgeCasesTests {

    @Test func testKotlinTextIfBlankEdgeCases() throws {
        let source = """
        fun choose(value: CharSequence): String {
            return value.ifBlank { "fallback" }
        }

        fun main() {
            println("[" + "abc".ifBlank { "fallback" } + "]")
            println("[" + "   ".ifBlank { "fallback" } + "]")
            println("[" + "".ifBlank { "empty" } + "]")

            val cs: CharSequence = "   "
            println("[" + choose(cs) + "]")
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextIfBlankEdgeCases",
            expected:
                """
                [abc]
                [fallback]
                [empty]
                [fallback]
                """
                + "\n"
        )
    }

    @Test func testKotlinTextIfEmptyEdgeCases() throws {
        let source = """
        fun choose(value: CharSequence): String {
            return value.ifEmpty { "fallback" }
        }

        fun main() {
            println("[" + "abc".ifEmpty { "fallback" } + "]")
            println("[" + "   ".ifEmpty { "fallback" } + "]")
            println("[" + "".ifEmpty { "empty" } + "]")

            val cs: CharSequence = ""
            println("[" + choose(cs) + "]")
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextIfEmptyEdgeCases",
            expected:
                """
                [abc]
                [   ]
                [empty]
                [fallback]
                """
                + "\n"
        )
    }

    @Test func testKotlinTextCharSequenceZipWithNextEdgeCases() throws {
        let source = """
        fun pairCount(value: CharSequence): Int {
            return value.zipWithNext().size
        }

        fun labels(value: CharSequence): List<String> {
            return value.zipWithNext { a, b -> "" + a + b }
        }

        fun main() {
            val cs: CharSequence = "abcd"
            val pairs = cs.zipWithNext()
            println(pairs.size)

            val transformed = cs.zipWithNext { a, b -> "" + a + b }
            println(transformed.size)
            println(transformed[0])
            println(transformed[2])

            println(pairCount("xy"))
            println(labels("xy")[0])
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextCharSequenceZipWithNextEdgeCases",
            expected:
                """
                3
                3
                ab
                cd
                1
                xy
                """
                + "\n"
        )
    }

    @Test func testKotlinTextCaseConversionEdgeCases() throws {
        let source = """
        fun main() {
            // lowercase
            println("Hello World".lowercase())
            println("".lowercase())
            println("123".lowercase())

            // uppercase
            println("Hello World".uppercase())
            println("".uppercase())

            // lowercase on already-lower
            println("hello".lowercase())

            // uppercase on already-upper
            println("HELLO".uppercase())

            // mixed with digits and symbols
            println("Abc123!".lowercase())
            println("Abc123!".uppercase())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextCaseConversionEdgeCases",
            expected:
                """
                hello world

                123
                HELLO WORLD

                hello
                HELLO
                abc123!
                ABC123!
                """
                + "\n"
        )
    }

    @Test func testKotlinTextUppercaseMapsSupplementaryScalarsAndPreservesUTF16Units() throws {
        let source = #"""
        fun main() {
            println("aZ|é|𐐨|𐓘|ß|ﬃ|ıi|İ|ςσ".uppercase())
            val text = "\uD800a𐐨\uDC00z\u0000\uE800\uE000ß".uppercase()
            var i = 0
            while (i < text.length) {
                if (i > 0) print(",")
                print(text[i].code)
                i++
            }
            println()
        }
        """#

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextUppercaseUnicodeScalars",
            expected:
                """
                AZ|É|𐐀|𐒰|SS|FFI|II|İ|ΣΣ
                55296,65,55297,56320,56320,90,0,59392,57344,83,83
                """
                + "\n"
        )
    }

    @Test func testKotlinTextCaseInsensitiveOrderEdgeCases() throws {
        let source = """
        fun main() {
            println(String.CASE_INSENSITIVE_ORDER.compare("alpha", "ALPHA"))
            println(String.CASE_INSENSITIVE_ORDER.compare("apple", "banana") < 0)
            println(String.CASE_INSENSITIVE_ORDER.compare("Zoo", "apple") > 0)
            println(listOf("b", "A", "c", "a").sortedWith(String.CASE_INSENSITIVE_ORDER))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextCaseInsensitiveOrderEdgeCases",
            expected:
                """
                0
                true
                true
                [A, a, b, c]
                """
                + "\n"
        )
    }

    @Test func testKotlinTextCaseInsensitiveOrderIsReferentiallyStable() throws {
        let source = """
        fun main() {
            val a = String.CASE_INSENSITIVE_ORDER
            val b = String.CASE_INSENSITIVE_ORDER
            println(a === b)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextCaseInsensitiveOrderIsReferentiallyStable",
            expected:
                """
                true
                """
                + "\n"
        )
    }

    @Test func testKotlinTextCharSequenceZipEdgeCases() throws {
        let source = """
        fun merge(a: String, b: CharSequence): List<String> {
            return a.zip(b) { x, y -> "" + x + y }
        }

        fun main() {
            // String.zip: basic count
            println("abc".zip("xyz").size)

            // Truncation at shorter string
            println("ab".zip("xyz").size)
            println("xyz".zip("ab").size)

            // Empty source returns empty list
            println("".zip("xyz").size)

            // Transform variant
            val joined = "abc".zip("XYZ") { a, b -> "" + a + b }
            println(joined.size)
            println(joined[0])
            println(joined[2])

            // CharSequence receiver
            val cs: CharSequence = "hello"
            println(cs.zip("hi").size)
            val csJoined = cs.zip("HI") { a, b -> "" + a + b }
            println(csJoined[0])
            println(csJoined[1])

            // Via helper function
            println(merge("abc", "123")[1])
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextCharSequenceZipEdgeCases",
            expected:
                """
                3
                2
                2
                0
                3
                aX
                cZ
                2
                hH
                eI
                b2
                """
                + "\n"
        )
    }
}
#endif
