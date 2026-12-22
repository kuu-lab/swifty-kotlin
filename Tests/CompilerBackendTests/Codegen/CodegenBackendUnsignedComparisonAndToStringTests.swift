#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendUnsignedComparisonAndToStringTests {

    @Test
    func testUnsignedCompareHelperBothHighBits() throws {
        let source = """
        @file:Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
        package kotlin

        fun main() {
            println(ulongCompare(Long.MIN_VALUE, -1L))
            println(ulongCompare(-1L, Long.MIN_VALUE))
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "UnsignedCompareHelperBothHighBits",
            expected: """
            -1
            1
            """ + "\n"
        )
    }

    @Test
    func testUnsignedToStringHighBitSetULong() throws {
        let source = """
        fun main() {
            val big: ULong = 17663719463477156090uL
            println(big.toString())
            println(ULong.MAX_VALUE.toString())
            // 2^63 shares its raw bit pattern with the compiler's null
            // sentinel (Int.min); toString() must still render the real
            // unsigned value rather than the literal string "null".
            val boundary: ULong = 9223372036854775808uL
            println(boundary.toString())
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "UnsignedToStringHighBitSetULong",
            expected: """
            17663719463477156090
            18446744073709551615
            9223372036854775808
            """ + "\n"
        )
    }


    @Test
    func testUnsignedStringTemplateHighBitSetULong() throws {
        let source = """
        fun main() {
            val big: ULong = 17663719463477156090uL
            println("value=$big")
            println("concat=" + big)

            val nullableBig: ULong? = big
            println("nullable=$nullableBig")
            val nullableNone: ULong? = null
            println("isNull=$nullableNone")
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "UnsignedStringTemplateHighBitSetULong",
            expected: """
            value=17663719463477156090
            concat=17663719463477156090
            nullable=17663719463477156090
            isNull=null
            """ + "\n"
        )
    }

    @Test
    func testDataClassToStringUnitProperty() throws {
        let source = """
        data class UnitHolder(val value: Unit)
        data class NullableUnitHolder(val value: Unit?)
        fun main() {
            val unit = UnitHolder(Unit)
            println(unit.toString())
            println(unit)
            println(unit.component1())

            println(NullableUnitHolder(Unit))
            println(NullableUnitHolder(null))
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "DataClassToStringUnitProperty",
            expected: """
            UnitHolder(value=kotlin.Unit)
            UnitHolder(value=kotlin.Unit)
            kotlin.Unit
            NullableUnitHolder(value=kotlin.Unit)
            NullableUnitHolder(value=null)
            """ + "\n",
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false
        )
    }



}
#endif
