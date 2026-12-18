#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionScanIndexedEdgeCasesTests {

    @Test func testCodegenCollectionScanIndexedUsesListRuntime() throws {
        let source = """
        fun main() {
            val empty = listOf<Int>().scanIndexed(100) { index, acc, value -> acc + index + value }
            println(empty)

            val single = listOf(5).scanIndexed(100) { index, acc, value -> acc + index + value }
            println(single)

            val multi = listOf(1, 2, 3).scanIndexed(0) { index, acc, value -> acc + value * index }
            println(multi)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionScanIndexedEdgeCases",
            expected:
                """
                [100]
                [100, 105]
                [0, 0, 2, 8]
                """ + "\n"
        )
    }
}

@Suite
struct CodegenBackendCollectionShuffledEdgeCasesTests {

    @Test
    func testCodegenCollectionShuffledPreservesElementsForListReceivers() throws {
        let source = """
        import kotlin.random.Random

        fun printShuffled(values: List<Int>) {
            println(values.shuffled().sorted())
            println(values.shuffled(Random(42)).sorted())
        }

        fun main() {
            printShuffled(listOf(3, 1, 2))
            println(listOf(6, 4, 5).shuffled().sorted())
            println(listOf<Int>().shuffled())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionShuffledEdgeCases",
            expected:
                """
                [1, 2, 3]
                [1, 2, 3]
                [4, 5, 6]
                []
                """ + "\n"
        )
    }
}

@Suite(.serialized)
struct CodegenBackendCollectionSingleOrNullTests {

    @Test
    func testCodegenListSingleOrNullUsesRuntimeHelper() throws {
        let source = """
        fun printSingleOrNull(values: List<Int>) {
            println(values.singleOrNull() ?: -1)
        }

        fun main() {
            printSingleOrNull(listOf(42))
            printSingleOrNull(emptyList<Int>())
            printSingleOrNull(listOf(1, 2))

            println(listOf("only").singleOrNull() ?: "missing")
            println(emptyList<String>().singleOrNull() ?: "missing")
            println(listOf("a", "b").singleOrNull() ?: "missing")
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionSingleOrNull", expected: "42\n-1\n-1\nonly\nmissing\nmissing\n")
    }
}

@Suite
struct CodegenBackendCollectionSingleTests {

    @Test
    func testCodegenListSingleUsesRuntimeHelper() throws {
        let source = """
        fun printSingle(values: List<Int>) {
            println(values.single())
        }

        fun main() {
            printSingle(listOf(42))
            println(listOf("only").single())
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionSingle", expected: "42\nonly\n")
    }
}
#endif
