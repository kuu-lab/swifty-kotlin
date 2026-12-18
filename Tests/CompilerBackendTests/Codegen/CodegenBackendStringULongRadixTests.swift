@testable import CompilerCore
import Testing

struct CodegenBackendStringULongRadixTests {
    @Test
    func unsignedLongRadixParsingBoundaries() throws {
        let optimizationLevel = TestOptimization.defaultLevel.rawValue
        let optLevel = try #require(OptimizationLevel(rawValue: optimizationLevel))
        try assertKotlinOutput(
            """
            private fun throwing(text: String, radix: Int) {
                try { println(text.toULong(radix)) }
                catch (e: NumberFormatException) { println("NFE:" + e.message) }
                catch (e: IllegalArgumentException) { println("IAE:" + e.message) }
            }
            private fun nullable(text: String, radix: Int) {
                try { println(text.toULongOrNull(radix)) }
                catch (e: IllegalArgumentException) { println("IAE:" + e.message) }
            }
            private fun show(value: Any?) {
                println(value)
                println(value is ULong)
            }
            fun main() {
                println("18446744073709551615".toULong())
                println("18446744073709551616".toULongOrNull())
                println("9223372036854775807".toULongOrNull())
                println("9223372036854775808".toULongOrNull())
                println("9223372036854775809".toULongOrNull())
                show("9223372036854775808".toULongOrNull())
                show("18446744073709551615".toULongOrNull())
                show("18446744073709551616".toULongOrNull())
                throwing("+ffffffffffffffff", 16)
                nullable("10000000000000000", 16)
                nullable("3w5e11264sgsf", 36)
                nullable("3w5e11264sgsg", 36)
                nullable("1".repeat(64), 2)
                nullable("1" + "0".repeat(64), 2)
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
                throwing("18446744073709551616", 10)
            }
            """,
            moduleName: "StringUnsignedLongRadix",
            expected: """
            18446744073709551615
            null
            9223372036854775807
            9223372036854775808
            9223372036854775809
            9223372036854775808
            true
            18446744073709551615
            true
            null
            false
            18446744073709551615
            null
            18446744073709551615
            null
            18446744073709551615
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
            NFE:Invalid number format: '18446744073709551616'
            """ + "\n",
            optLevel: optLevel
        )
    }
}
