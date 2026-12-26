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
