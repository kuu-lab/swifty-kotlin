#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendStringHOFEdgeCasesTests {

    @Test
    func testCodegenStringFilterVariants() throws {
        let source = """
        fun main() {
            println("hello".filter { it == 'l' })
            println("hello".filter { it == 'z' })
            println("aaa".filter { it == 'a' })
            println("".filter { it == 'a' })
            println("hello".filterNot { it == 'l' })
            println("".filterNot { it == 'a' })
            println("abcde".filterIndexed { i, c -> i % 2 == 0 })
            println("".filterIndexed { i, c -> true })
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StringHOFFilter",
            expected:
                """
                ll

                aaa

                heo

                ace

                """
                + "\n"
        )
    }

    @Test
    func testCodegenStringMapVariants() throws {
        let source = """
        fun main() {
            println("abc".map { it })
            println("".map { it })
            println("abc".mapIndexed { i, c -> i })
            println("abc".mapNotNull { if (it != 'b') it else null })
            println("xyz".mapNotNull { if (it == 'a') it else null })
            println("".mapNotNull { it })
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StringHOFMap",
            expected:
                """
                [a, b, c]
                []
                [0, 1, 2]
                [a, c]
                []
                []
                """
                + "\n"
        )
    }

    @Test
    func testCodegenStringPredicateAggregates() throws {
        let source = """
        fun main() {
            println("abc".all { it != 'z' })
            println("abc".all { it == 'a' })
            println("".all { it == 'a' })
            println("abc".any { it == 'b' })
            println("abc".any { it == 'z' })
            println("".any { it == 'a' })
            println("abc".none { it == '0' })
            println("abc".none { it == 'b' })
            println("".none { it == 'a' })
            println("hello".count { it == 'l' })
            println("hello".count { it == 'z' })
            println("".count { it == 'a' })
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StringHOFAggregates",
            expected:
                """
                true
                false
                true
                true
                false
                false
                true
                false
                true
                2
                0
                0
                """
                + "\n"
        )
    }

    @Test
    func testCodegenStringFindFindLast() throws {
        let source = """
        fun main() {
            println("hello".find { it == 'l' })
            println("hello".find { it == 'z' })
            println("".find { it == 'a' })
            println("hello".findLast { it == 'l' })
            println("hello".findLast { it == 'z' })
            println("".findLast { it == 'a' })
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StringHOFFindFindLast",
            expected:
                """
                l
                null
                null
                l
                null
                null
                """
                + "\n"
        )
    }

    @Test
    func testCodegenStringFirstLastSingle() throws {
        let source = """
        fun main() {
            println("abc".first())
            println("abc".last())
            println("a".single())
            println("abc".first { it > 'a' })
            println("abc".last { it < 'c' })
            println("abc".single { it == 'b' })
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StringHOFFirstLastSingle",
            expected:
                """
                a
                c
                a
                b
                b
                b
                """
                + "\n"
        )
    }

    @Test
    func testCodegenStringFirstLastPredicatesInTemplate() throws {
        let source = """
        class Solver {
            private fun calibrationValue(row: String): Int = "${row.first { it.isDigit() }}${row.last { it.isDigit() }}".toInt()

            private fun calibrationWithLocals(row: String): Int {
                val first = row.first { it.isDigit() }
                val last = row.last { it.isDigit() }
                return "$first$last".toInt()
            }

            fun run(): Int = calibrationValue("a1b2")
            fun runWithLocals(): Int = calibrationWithLocals("a1b2")
            fun solvePart1(): Int = listOf("1abc2", "pqr3stu8vwx", "a1b2c3d4e5f", "treb7uchet").sumOf { calibrationValue(it) }
            fun solvePart2(): Int = listOf("219", "823", "123", "214", "49872", "18234", "76").sumOf { calibrationValue(it) }
        }

        fun main() {
            println(Solver().run())
            println(Solver().runWithLocals())
            println(Solver().solvePart1())
            println(Solver().solvePart2())
        }
        """
        let expected = "12\n12\n142\n281\n"
        do {
            let optLevel = TestOptimization.defaultLevel
            for allowDefaultStdlibLibrary in [true, false] {
                try assertKotlinOutput(
                    source,
                    moduleName: "StringHOFFirstLastInTemplate",
                    expected: expected,
                    optLevel: optLevel,
                    allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
                )
            }
        }
    }

    @Test
    func testCodegenStringNullableAccessors() throws {
        let source = """
        fun main() {
            println("abc".firstOrNull())
            println("".firstOrNull())
            println("abc".lastOrNull())
            println("".lastOrNull())
            println("a".singleOrNull())
            println("".singleOrNull())
            println("ab".singleOrNull())
            println("abc".singleOrNull())
            println("abc".firstOrNull { it == 'b' })
            println("abc".firstOrNull { it == 'z' })
            println("abc".lastOrNull { it < 'c' })
            println("abc".lastOrNull { it == 'z' })
            println("abc".singleOrNull { it == 'b' })
            println("abc".singleOrNull { it > 'a' })
            println("abc".getOrNull(1))
            println("abc".getOrNull(-1))
            println("abc".getOrNull(3))
            println("hello🌟".lastOrNull())
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StringHOFNullable",
            expected:
                """
                a
                null
                c
                null
                a
                null
                null
                null
                b
                null
                b
                null
                b
                null
                b
                null
                null
                ?
                """
                + "\n"
        )
    }

    @Test
    func testCodegenStringPartition() throws {
        let source = """
        fun main() {
            val p1 = "hello".partition { it == 'l' }
            println(p1.first)
            println(p1.second)
            val p2 = "".partition { it == 'a' }
            println(p2.first)
            println(p2.second)
            val p3 = "aaa".partition { it == 'a' }
            println(p3.first)
            println(p3.second)
            val p4 = "bbb".partition { it == 'a' }
            println(p4.first)
            println(p4.second)
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StringHOFPartition",
            expected:
                """
                ll
                heo


                aaa


                bbb
                """
                + "\n"
        )
    }

    @Test
    func testCodegenStringReduce() throws {
        let source = """
        fun main() {
            println("abc".reduce { acc, c -> if (acc == 'b') acc else c })
            println("x".reduce { acc, c -> acc })
            println("abc".reduce { acc, c -> acc })
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StringHOFReduce",
            expected:
                """
                b
                x
                a
                """
                + "\n"
        )
    }

    @Test
    func testCodegenStringTakeWhileDropWhile() throws {
        let source = """
        fun main() {
            println("abcde".takeWhile { it != 'c' })
            println("".takeWhile { it != 'c' })
            println("abcde".takeWhile { it != 'z' })
            println("".dropWhile { it == 'a' })
            println("aaabbc".dropWhile { it == 'a' })
            println("abcde".dropWhile { it == 'z' })
            println("aaaaa".dropWhile { it == 'a' })
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StringHOFTakeDropWhile",
            expected:
                """
                ab

                abcde

                bbc
                abcde

                """
                + "\n"
        )
    }

    @Test
    func testCodegenStringPureKotlinAccessorsAndParsing() throws {
        let source = """
        fun main() {
            val s = "hello"
            println(s.first())
            println(s.last())
            println(s.getOrNull(-1))
            println(s.getOrNull(0))
            println(s.getOrNull(4))
            println(s.getOrNull(5))

            val singleChar = "x"
            println(singleChar.single())
            println(singleChar.singleOrNull())
            println(s.singleOrNull())

            try {
                "".first()
            } catch (e: NoSuchElementException) {
                println("empty-first-caught")
            }

            try {
                "".last()
            } catch (e: NoSuchElementException) {
                println("empty-last-caught")
            }

            try {
                "abc".single()
            } catch (e: IllegalArgumentException) {
                println("multi-single-caught")
            }

            val t: String? = "True"
            val f: String? = "False"
            val n: String? = null
            println(t.toBoolean())
            println(f.toBoolean())
            println(n.toBoolean())
            println("true".toBooleanStrict())
            println("false".toBooleanStrict())
            println("invalid".toBooleanStrictOrNull())

            try {
                "not-bool".toBooleanStrict()
            } catch (e: IllegalArgumentException) {
                println("strict-bool-caught")
            }
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StringPureKotlinAccessors",
            expected:
                """
                h
                o
                null
                h
                o
                null
                x
                x
                null
                empty-first-caught
                empty-last-caught
                multi-single-caught
                true
                false
                false
                true
                false
                null
                strict-bool-caught
                """
                + "\n"
        )
    }

    @Test
    func testCodegenStringSignedIntRadixParsingBoundaries() throws {
        try assertKotlinOutput(
            """
            fun main() {
                println("-80000000".toInt(16))
                println("+7FFFFFFF".toIntOrNull(16))
                println("80000000".toIntOrNull(16))
                println("-80000001".toIntOrNull(16))
                println("٢Ｆ".toIntOrNull(16))
                println("𝟙".toIntOrNull())
                println("²".toIntOrNull())
                println("7\\uD800".toIntOrNull())
                println("00".toIntOrNull(2))
                println("z".toIntOrNull(36))
                println("2".toIntOrNull(2))
                println("-".toIntOrNull())
                println("+".toIntOrNull())
                println("".toIntOrNull())
                println(" 1".toIntOrNull())
                println("−1".toIntOrNull())
                println("-0".toIntOrNull())
                println("-2147483648".toInt())
                println("2147483648".toIntOrNull())
                println(("٠".repeat(2048) + "١").toIntOrNull())
                try { "".toIntOrNull(1) } catch (e: IllegalArgumentException) { println(e.message) }
                try { "1".toInt(37) } catch (e: IllegalArgumentException) { println(e.message) }
                try { "bad!".toInt() } catch (e: NumberFormatException) { println(e.message) }
                try { "bad!".toInt(16) } catch (e: NumberFormatException) { println(e.message) }
            }
            """,
            moduleName: "StringSignedIntRadix",
            expected: """
            -2147483648
            2147483647
            null
            null
            47
            null
            null
            null
            0
            35
            null
            null
            null
            null
            null
            null
            0
            -2147483648
            null
            1
            radix 1 was not in valid range 2..36
            radix 37 was not in valid range 2..36
            For input string: "bad!"
            For input string: "bad!" under radix 16
            """ + "\n"
        )
    }

    @Test
    func testCodegenStringPureKotlinNumberParsing() throws {
        let source = """
        fun main() {
            println("42".toInt())
            println("invalid".toIntOrNull())
            println("123456789012".toLong())
            println("bad".toLongOrNull())
            println("100".toShort())
            println("32767".toShort())
            println("7fff".toShort(16))
            println("bad".toShortOrNull())
            println("40000".toShortOrNull())
            println("120".toByte())
            println("7f".toByte(16))
            println("bad".toByteOrNull())
            println("200".toByteOrNull())
            println("255".toUByte())
            println("ff".toUByte(16))
            println("bad".toUByteOrNull())
            println("256".toUByteOrNull())
            println("65535".toUShort())
            println("ffff".toUShort(16))
            println("bad".toUShortOrNull())
            println("65536".toUShortOrNull())
            println("4000000000".toUInt())
            println("bad".toUIntOrNull())
            println("10000000000000000000".toULong())
            println("bad".toULongOrNull())

            try {
                "128".toByte()
            } catch (e: NumberFormatException) {
                println("byte-out-of-range-caught")
            }

            try {
                "32768".toShort()
            } catch (e: NumberFormatException) {
                println("short-out-of-range-caught")
            }
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "StringPureKotlinNumberParsing",
            expected:
                """
                42
                null
                123456789012
                null
                100
                32767
                32767
                null
                null
                120
                127
                null
                null
                255
                255
                null
                null
                65535
                65535
                null
                null
                4000000000
                null
                10000000000000000000
                null
                byte-out-of-range-caught
                short-out-of-range-caught
                """
                + "\n"
        )
    }
}
#endif
