#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionRemoveLastOrNullEdgeCasesTests {

    @Test
    func testCodegenCollectionRemoveLastOrNullMutatesMutableList() throws {
        let source = """
        fun main() {
            val values = mutableListOf(10, 20)
            println(values.removeLastOrNull() ?: -1)
            println(values)
            println(values.removeLastOrNull() ?: -1)
            println(values)
            println(values.removeLastOrNull() ?: -1)
            println(values)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionRemoveLastOrNullEdgeCases",
            expected:
                """
                20
                [10]
                10
                []
                -1
                []
                """ + "\n"
        )
    }
}

@Suite
struct CodegenBackendCollectionRequireNoNullsEdgeCasesTests {

    @Test
    func codegenCollectionRequireNoNullsChecksIterableReceivers() throws {
        let source = """
        fun main() {
            val values: Iterable<String?> = listOf("a", "b")
            val checked: Iterable<String> = values.requireNoNulls()
            println(checked.toList())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionRequireNoNullsEdgeCases",
            expected: "[a, b]\n"
        )
    }

    @Test
    func codegenListRequireNoNullsPreservesListReturnType() throws {
        let source = """
        fun main() {
            val values: List<String?> = listOf("a", "b")
            val checked: List<String> = values.requireNoNulls()
            println(checked)

            try {
                listOf<String?>("a", null).requireNoNulls()
                println("unexpected")
            } catch (e: IllegalArgumentException) {
                println("null")
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionRequireNoNullsListReturnType",
            expected: "[a, b]\nnull\n"
        )
    }
}

@Suite
struct CodegenBackendCollectionRunningFoldEdgeCasesTests {

    @Test
    func testCodegenCollectionRunningFoldUsesListRuntime() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3)
            println(values.runningFold(10) { acc, value -> acc + value })
            println(listOf<Int>().runningFold(7) { acc, value -> acc + value })
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionRunningFoldEdgeCases",
            expected:
                """
                [10, 11, 13, 16]
                [7]
                """ + "\n"
        )
    }
}
#endif
