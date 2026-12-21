#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendNumericBoundariesTests {

    @Test
    func testNumericBoundaryUIntCompanionSourceBacked() throws {
        let source = """
        fun main() {
            val directMax: UInt = UInt.MAX_VALUE
            val directMin: UInt = UInt.MIN_VALUE
            val receiverMax: UInt = UInt.Companion.MAX_VALUE
            val receiverMin: UInt = UInt.Companion.MIN_VALUE
            println(directMax)
            println(directMin)
            println(receiverMax)
            println(receiverMin)
            println(UInt.MAX_VALUE + 1u)
            println(UInt.MIN_VALUE - 1u)
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "NumericBoundaryUIntCompanionSourceBacked",
            expected: """
            4294967295
            0
            4294967295
            0
            0
            4294967295
            """ + "\n"
        )
    }

    @Test
    func testNumericBoundaryUIntArithmeticWraps() throws {
        let source = """
        fun main() {
            println(UInt.MAX_VALUE + 1u)
            println(0u - 1u)
            println(UInt.MAX_VALUE * 2u)
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "NumericBoundaryUIntOverflow",
            expected: """
            0
            4294967295
            4294967294
            """ + "\n"
        )
    }

    @Test
    func testNumericBoundaryUnsignedNarrowingConversions() throws {
        let source = """
        fun main() {
            println(UInt.MAX_VALUE.toByte())
            println(UInt.MAX_VALUE.toShort())
            println(ULong.MAX_VALUE.toByte())
            println(ULong.MAX_VALUE.toShort())
            println(UByte.MAX_VALUE.toByte())
            println(UByte.MAX_VALUE.toShort())
            println(UShort.MAX_VALUE.toByte())
            println(UShort.MAX_VALUE.toShort())
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "NumericBoundaryUnsignedNarrowingConversions",
            expected: """
            -1
            -1
            -1
            -1
            -1
            255
            -1
            -1
            """ + "\n"
        )
    }

    @Test
    func testNumericBoundarySignedUnsignedReinterpretation() throws {
        let source = """
        fun main() {
            val n: Long = -1L
            println(n.toUInt())
            println(n.toUInt() == 4294967295u)
            println((-1).toUInt())
            println((-1).toLong().toUInt())
            println((n and 0xffffffffL).toInt().toUInt())
            println(4294967295u.toInt())
            println(2147483648u.toInt())
            println(4294967296uL.toInt())
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "NumericBoundarySignedUnsignedReinterpretation",
            expected: """
            4294967295
            true
            4294967295
            4294967295
            4294967295
            -1
            -2147483648
            0
            """ + "\n"
        )
    }

    @Test
    func testNumericBoundaryULongToUIntTruncates() throws {
        let source = """
        fun main() {
            println(ULong.MAX_VALUE.toUInt())
            println(ULong.MAX_VALUE.toUInt() == UInt.MAX_VALUE)
            println(4294967301uL.toUInt())
            println(100uL.toUInt())
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "NumericBoundaryULongToUIntTruncates",
            expected: """
            4294967295
            true
            5
            100
            """ + "\n"
        )
    }

    @Test
    func testNumericBoundaryLongSourceBackedCharAndConversions() throws {
        let source = """
        @Suppress("DEPRECATION")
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
