import Testing

struct CodegenBackendStringUIntRadixTests {
    @Test
    func unsignedIntRadixParsingBoundaries() throws {
        try assertKotlinOutput(
            """
            private fun throwing(text: String, radix: Int) {
                try { println(text.toUInt(radix)) }
                catch (e: NumberFormatException) { println("NFE:" + e.message) }
                catch (e: IllegalArgumentException) { println("IAE:" + e.message) }
            }
            private fun nullable(text: String, radix: Int) {
                try { println(text.toUIntOrNull(radix)) }
                catch (e: IllegalArgumentException) { println("IAE:" + e.message) }
            }
            fun main() {
                println("4294967295".toUInt())
                println("4294967296".toUIntOrNull())
                println("2147483648".toUIntOrNull())
                throwing("+ffffffff", 16)
                nullable("100000000", 16)
                nullable("zik0zj", 36)
                nullable("1z141z3", 36)
                nullable("1z141z4", 36)
                nullable("11111111111111111111111111111111", 2)
                nullable("100000000000000000000000000000000", 2)
                nullable("٢Ｆ", 16)
                nullable("𝟙", 10)
                nullable("²", 10)
                nullable("7\\uD800", 10)
                nullable("−1", 10)
                nullable("-0", 10)
                nullable("-1", 10)
                nullable("+0", 10)
                nullable("+", 10)
                nullable("", 10)
                nullable(" 1", 10)
                nullable("2", 2)
                nullable("٠".repeat(2048) + "١", 10)
                nullable("", 1)
                throwing("1", 37)
                throwing("4294967296", 10)
            }
            """,
            moduleName: "StringUnsignedIntRadix",
            expected: """
            4294967295
            null
            2147483648
            4294967295
            null
            2147483647
            4294967295
            null
            4294967295
            null
            47
            null
            null
            null
            null
            null
            null
            0
            null
            null
            null
            null
            1
            IAE:radix 1 was not in valid range 2..36
            IAE:radix 37 was not in valid range 2..36
            NFE:Invalid number format: '4294967296'
            """ + "\n"
        )
    }
}
