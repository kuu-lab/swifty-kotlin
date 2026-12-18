#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionReduceEdgeCasesTests {

    @Test
    func testCodegenCollectionReduceReadsIterableReceivers() throws {
        let source = """
        fun main() {
            println(setOf(1, 2, 3).reduce { acc, value -> acc + value })
            val values: Iterable<Int> = setOf(2, 3, 4)
            println(values.reduce { acc, value -> acc * value })
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionReduceEdgeCases", expected: "6\n24\n")
    }

    @Test
    func testCodegenIterableReducePrimitiveOperatorCallableReferences() throws {
        let source = """
        fun product(values: List<Long>): Long = values.reduce(Long::times)
        fun iterableProduct(values: Iterable<Long>): Long = values.reduce(Long::times)
        fun iterableSum(values: Iterable<Long>): Long = values.reduce(Long::plus)

        fun main() {
            println(product(listOf(2L, 3L, 4L)))
            println(iterableProduct(listOf(2L, 3L, 4L)))
            println(iterableSum(listOf(2L, 3L, 4L)))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "IterableReducePrimitiveOperatorCallableReferences",
            expected: "24\n24\n9\n"
        )
    }
}

@Suite
struct CodegenBackendCollectionReduceIndexedEdgeCasesTests {

    @Test
    func testCodegenCollectionReduceIndexedReadsIterableReceivers() throws {
        let source = """
        fun main() {
            println(setOf(1, 2, 3).reduceIndexed { index, acc, value -> index + acc - acc + value - value })
            val values: Iterable<Int> = setOf(4, 5, 6)
            println(values.reduceIndexed { index, acc, value -> index + acc - acc + value - value })
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionReduceIndexedEdgeCases", expected: "2\n2\n")
    }

    @Test
    func testCodegenIterableReduceIndexedRetainsCompatibilityBridge() throws {
        let source = """
        fun main() {
            val values: Iterable<Int> = setOf(4, 5, 6)
            println(values.reduceIndexed { index, acc, value -> index + acc - acc + value - value })
        }
        """

        try assertKotlinOutput(source, moduleName: "IterableReduceIndexedCompatibility", expected: "2\n")
    }
}

@Suite
struct CodegenBackendCollectionReduceIndexedOrNullEdgeCasesTests {

    @Test
    func codegenCollectionReduceIndexedOrNullUsesListRuntime() throws {
        let source = """
        fun main() {
            val empty = listOf<Int>().reduceIndexedOrNull { index, acc, value -> acc + index * value }
            println(empty)

            val single = listOf(42).reduceIndexedOrNull { index, acc, value -> acc + index * value }
            println(single)

            val multi = listOf(1, 2, 3, 4).reduceIndexedOrNull { index, acc, value -> acc + index * value }
            println(multi)
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionReduceIndexedOrNullEdgeCases", expected: "null\n42\n21\n")
    }
}

@Suite
struct CodegenBackendCollectionReduceRightEdgeCasesTests {

    @Test
    func testCodegenCollectionReduceRightReadsIterableReceivers() throws {
        let source = """
        fun main() {
            println(setOf(1, 2, 3).reduceRight { value, acc -> value - value + acc - acc + 7 })
            val values: Iterable<Int> = setOf(4, 5, 6)
            println(values.reduceRight { value, acc -> value - value + acc - acc + 7 })
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionReduceRightEdgeCases", expected: "7\n7\n")
    }
}
#endif
