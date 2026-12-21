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

}

#endif
