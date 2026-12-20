#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendComparatorMultiCaptureSelectorEdgeCasesTests {

    @Test
    func testCompareByVarargAdaptsStoredPrimitiveReturningSelectors() throws {
        try assertKotlinOutput("""
            data class Row(val first: Int, val second: Int)
            fun main() {
                val stored: (Row) -> Int = { it.second }
                val comparator = compareBy<Row>(stored, stored, stored, stored)
                println(comparator.compare(Row(1, 1), Row(1, 2)))
            }
            """,
            moduleName: "CompareByStoredPrimitiveSelectors",
            expected: "-1\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testCodegenCompilesCompareByVarargSelectorsWithMultiCaptureSelector() throws {
        let source = """
        fun main() {
            val hundredsDiv: Int = 100
            val tensBonus: Int = 3
            val cmp = compareBy<Int>(
                { x -> x / hundredsDiv + tensBonus },
                { x -> x % 100 / 10 },
                { x -> x % 10 },
                { x -> -x }
            )
            println(listOf(231, 132, 121, 221).sortedWith(cmp))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CompareByVarargMultiCaptureSelector",
            expected: "[121, 132, 221, 231]\n"
        )
    }

    @Test
    func testCodegenCompilesCompareValuesByVarargSelectorsWithMultiCaptureSelector() throws {
        let source = """
        fun main() {
            val hundredsDiv: Int = 100
            val tensBonus: Int = 3
            println(compareValuesBy(231, 132,
                { x -> x / hundredsDiv + tensBonus },
                { x -> x % 100 / 10 },
                { x -> x % 10 },
                { x -> -x }
            ))
        }
        """

        try assertKotlinOutput(source, moduleName: "CompareValuesByVarargMultiCaptureSelector", expected: "1\n")
    }

    @Test
    func testCodegenCompilesCompareValuesByComparatorSelectorWithMultiCaptureSelector() throws {
        let source = """
        fun main() {
            val mul: Int = 10
            val off: Int = 1
            val ascending = compareBy<Int> { it }
            println(compareValuesBy(13, 25, ascending) { x -> x % mul + off })
        }
        """

        try assertKotlinOutput(source, moduleName: "CompareValuesByComparatorMultiCaptureSelector", expected: "-1\n")
    }
}

#endif
