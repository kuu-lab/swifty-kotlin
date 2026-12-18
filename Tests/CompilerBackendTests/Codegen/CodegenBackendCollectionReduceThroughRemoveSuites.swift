#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionReduceRightIndexedEdgeCasesTests {

    @Test
    func codegenCollectionReduceRightIndexedReadsIterableReceivers() throws {
        let source = """
        fun main() {
            println(setOf(1, 2, 3).reduceRightIndexed { index, value, acc -> index - index + value - value + acc - acc + 7 })
            val values: Iterable<Int> = setOf(4, 5, 6)
            println(values.reduceRightIndexed { index, value, acc -> index - index + value - value + acc - acc + 7 })
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionReduceRightIndexedEdgeCases", expected: "7\n7\n")
    }
}

@Suite
struct CodegenBackendCollectionReduceRightIndexedOrNullEdgeCasesTests {

    @Test
    func testCodegenCollectionReduceRightIndexedOrNullReadsIterableReceivers() throws {
        let source = """
        fun main() {
            println(setOf(1, 2, 3).reduceRightIndexedOrNull { index, value, acc -> index - index + value - value + acc - acc + 7 } ?: -1)
            val values: Iterable<Int> = setOf(4, 5, 6)
            println(values.reduceRightIndexedOrNull { index, value, acc -> index - index + value - value + acc - acc + 7 } ?: -1)
            val emptyValues: Iterable<Int> = emptySet<Int>()
            println(emptyValues.reduceRightIndexedOrNull { index, value, acc -> index + value + acc } ?: -1)
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionReduceRightIndexedOrNullEdgeCases", expected: "7\n7\n-1\n")
    }
}

@Suite
struct CodegenBackendCollectionReduceRightOrNullEdgeCasesTests {

    @Test
    func testCodegenCollectionReduceRightOrNullReadsIterableReceivers() throws {
        let source = """
        fun main() {
            println(setOf(1, 2, 3).reduceRightOrNull { value, acc -> value - value + acc - acc + 7 } ?: -1)
            val values: Iterable<Int> = setOf(4, 5, 6)
            println(values.reduceRightOrNull { value, acc -> value - value + acc - acc + 7 } ?: -1)
            val emptyValues: Iterable<Int> = emptySet<Int>()
            println(emptyValues.reduceRightOrNull { value, acc -> value + acc } ?: -1)
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionReduceRightOrNullEdgeCases", expected: "7\n7\n-1\n")
    }
}

@Suite
struct CodegenBackendCollectionRemoveAllEdgeCasesTests {

    @Test
    func testCodegenCollectionRemoveAllMutatesListsAndSets() throws {
        let source = """
        fun main() {
            val numbers = mutableListOf(1, 2, 3, 4)
            println(numbers.removeAll(listOf(2, 4)))
            println(numbers)
            println(numbers.removeAll(setOf(9)))
            println(numbers)

            val values = mutableSetOf(1, 2, 3, 4)
            println(values.removeAll(listOf(1, 4)))
            println(values)
            println(values.removeAll(setOf(9)))
            println(values)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionRemoveAllEdgeCases",
            expected:
                """
                true
                [1, 3]
                false
                [1, 3]
                true
                [2, 3]
                false
                [2, 3]
                """ + "\n"
        )
    }

}
#endif
