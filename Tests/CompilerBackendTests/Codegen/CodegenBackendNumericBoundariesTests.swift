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
