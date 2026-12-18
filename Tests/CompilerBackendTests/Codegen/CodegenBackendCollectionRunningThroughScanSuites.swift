#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendCollectionRunningFoldIndexedEdgeCasesTests {

    @Test
    func testCodegenCollectionRunningFoldIndexedUsesListRuntime() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3)
            println(values.runningFoldIndexed(10) { index, acc, value -> acc + index + value })
            println(listOf<Int>().runningFoldIndexed(7) { index, acc, value -> acc + index + value })
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionRunningFoldIndexedEdgeCases",
            expected:
                """
                [10, 11, 14, 19]
                [7]
                """ + "\n"
        )
    }
}

@Suite(.serialized)
struct CodegenBackendCollectionRunningReduceEdgeCasesTests {

    @Test func testCodegenCollectionRunningReduceUsesListRuntimeForParameterReceiver() throws {
        let source = """
        fun printReductions(values: List<Int>) {
            println(values.runningReduce { acc, value -> acc + value })
        }

        fun main() {
            printReductions(listOf(1, 2, 3))
            println(listOf<Int>().runningReduce { acc, value -> acc + value })
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionRunningReduceEdgeCases",
            expected:
                """
                [1, 3, 6]
                []
                """ + "\n"
        )
    }
}

@Suite
struct CodegenBackendCollectionRunningReduceIndexedEdgeCasesTests {

    @Test
    func testCodegenCollectionRunningReduceIndexedUsesListRuntimeForParameterReceiver() throws {
        let source = """
        fun printReductions(values: List<Int>) {
            println(values.runningReduceIndexed { index, acc, value -> acc + index + value })
        }

        fun main() {
            printReductions(listOf(1, 2, 3))
            println(listOf<Int>().runningReduceIndexed { index, acc, value -> acc + index + value })
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionRunningReduceIndexedEdgeCases",
            expected:
                """
                [1, 4, 9]
                []
                """ + "\n"
        )
    }

}

@Suite
struct CodegenBackendCollectionScanEdgeCasesTests {

    @Test
    func testCodegenCollectionScanUsesListRuntimeForParameterReceiver() throws {
        let source = """
        fun printScans(values: List<Int>) {
            println(values.scan(10) { acc, value -> acc + value })
        }

        fun main() {
            printScans(listOf(1, 2, 3))
            println(listOf<Int>().scan(7) { acc, value -> acc + value })
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionScanEdgeCases",
            expected:
                """
                [10, 11, 13, 16]
                [7]
                """ + "\n"
        )
    }
}
#endif
