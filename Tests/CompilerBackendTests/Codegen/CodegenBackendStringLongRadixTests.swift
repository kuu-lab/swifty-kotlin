import Testing

struct CodegenBackendStringLongRadixTests {
    @Test
    func signedLongRadixParsingBoundaries() throws {
        try assertKotlinOutput(
            """
            fun main() {
                println("-8000000000000000".toLong(16))
                println("-8000000000000000".toLongOrNull(16))
                println("+7FFFFFFFFFFFFFFF".toLongOrNull(16))
                println("8000000000000000".toLongOrNull(16))
                println("-8000000000000001".toLongOrNull(16))
                println("٢Ｆ".toLongOrNull(16))
                println("𝟙".toLongOrNull())
                println("²".toLongOrNull())
                println("7\\uD800".toLongOrNull())
                println("00".toLongOrNull(2))
                println("z".toLongOrNull(36))
                println("2".toLongOrNull(2))
                println("-".toLongOrNull())
                println("+".toLongOrNull())
                println("".toLongOrNull())
                println(" 1".toLongOrNull())
                println("−1".toLongOrNull())
                println("-0".toLongOrNull())
                println("-9223372036854775808".toLong())
                println("9223372036854775808".toLongOrNull())
                println(("٠".repeat(2048) + "١").toLongOrNull())
                try { "".toLongOrNull(1) } catch (e: IllegalArgumentException) { println(e.message) }
                try { "1".toLong(37) } catch (e: IllegalArgumentException) { println(e.message) }
                try { "bad!".toLong() } catch (e: NumberFormatException) { println(e.message) }
                try { "bad!".toLong(16) } catch (e: NumberFormatException) { println(e.message) }
            }
            """,
            moduleName: "StringSignedLongRadix",
            expected: """
            -9223372036854775808
            -9223372036854775808
            9223372036854775807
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
            -9223372036854775808
            null
            1
            radix 1 was not in valid range 2..36
            radix 37 was not in valid range 2..36
            For input string: "bad!"
            For input string: "bad!" under radix 16
            """ + "\n"
        )
    }
}
