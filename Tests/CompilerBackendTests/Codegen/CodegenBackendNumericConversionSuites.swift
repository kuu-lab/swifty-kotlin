#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendNumberConversionDispatchTests {

    @Test
    func testUserNumberSubclassToCharOverrideWins() throws {
        let source = """
        class Weird(private val raw: Int) : Number() {
            override fun toChar(): Char = 'Z'
            override fun toDouble(): Double = raw.toDouble()
            override fun toFloat(): Float = raw.toFloat()
            override fun toLong(): Long = raw.toLong()
            override fun toInt(): Int = raw
            override fun toShort(): Short = raw.toShort()
            override fun toByte(): Byte = raw.toByte()
        }

        @Suppress("DEPRECATION", "DEPRECATION_ERROR")
        fun main() {
            val n: Number = 65
            println(n.toChar())
            val w: Number = Weird(66)
            println(w.toChar())
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "UserNumberSubclassToCharOverride",
            expected: "A\nZ\n"
        )
    }

}

@Suite
struct CodegenBackendNumericBoundariesTests {

    @Test
    func testNumericBoundaryLongSourceBackedCharAndConversions() throws {
        let source = """
        @Suppress("DEPRECATION", "DEPRECATION_ERROR")
        fun main() {
            println(Long.MAX_VALUE.toDouble())
            println(Long.MAX_VALUE.toInt())
            println(Long.MIN_VALUE.toInt())
            println(Long.MAX_VALUE.toChar().code)
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "NumericBoundaryLongSourceBackedConversions",
            expected: """
            9.223372036854776E18
            -1
            0
            65535
            """ + "\n"
        )
    }

}
#endif
