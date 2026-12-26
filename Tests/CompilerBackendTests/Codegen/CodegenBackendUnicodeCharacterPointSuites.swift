#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendCharEdgeCasesTests {

    @Test
    func testCodegenCompilesCharEdgeCases() throws {
        let source = """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)

        fun main() {
            println('5'.digitToInt())
            println('9'.digitToInt())
            println('a'.digitToIntOrNull())
            println('a'.digitToIntOrNull(16))

            try {
                println('z'.digitToInt())
            } catch (e: Throwable) {
                println("invalid-char")
            }

            println(5.digitToChar())
            println(10.digitToChar(16))
            try {
                println(10.digitToChar())
            } catch (e: Throwable) {
                println("invalid-digit-to-char")
            }

            println('ß'.uppercase())
            println('ß'.uppercaseChar())
            println('İ'.lowercase())
            println('İ'.lowercaseChar())
            println('ǆ'.titlecaseChar())
            println('ß'.titlecaseChar())
            println('A'.isDefined())
            println(Char.isSupplementaryCodePoint(0x10000))
            println(Char.isSurrogatePair('\\uD800', '\\uDC00'))
            val bmp = Char.toChars(65)
            println(bmp.size)
            println(bmp[0])
            val pair = Char.toChars(0x10000)
            println(pair.size)
            println(Char.toCodePoint(pair[0], pair[1]))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharEdgeCases",
            expected:
                """
                5
                9
                null
                10
                invalid-char
                5
                A
                invalid-digit-to-char
                SS
                ß
                i\u{0307}
                i
                ǅ
                ß
                true
                true
                true
                1
                A
                2
                65536
                """
                + "\n"
        )
    }
}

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
