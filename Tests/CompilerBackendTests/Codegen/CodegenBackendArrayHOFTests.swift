#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendArrayHOFTests {

    @Test(arguments: [false, true])
    func testCodegenArraySumOfDoubleSelectorRepresentations(optimized: Bool) throws {
        let source = try diffCaseSource("array_sum_of_double.kt")

        try assertKotlinOutput(
            source,
            moduleName: "ArraySumOfDoubleSelectors",
            expected: "6.0\n-0.75\n5.0\n0.0\n0.75\n",
            optLevel: optimized ? .O2 : .O0,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test func testCodegenArrayFlatMapExpandsElements() throws {
        let source = """
        fun main() {
            val arr = arrayOf(1, 2, 3)
            val result = arr.flatMap { x -> listOf(x, x * 10) }
            println(result)
        }
        """

        try assertKotlinOutput(source, moduleName: "ArrayFlatMap", expected: "[1, 10, 2, 20, 3, 30]\n")
    }

    @Test func testCodegenArrayMapIndexedComputesIndexedTransform() throws {
        let source = """
        fun main() {
            val arr = arrayOf(10, 20, 30)
            // index=0: 0+10=10; index=1: 1+20=21; index=2: 2+30=32
            println(arr.mapIndexed { index, value -> index + value })
        }
        """

        try assertKotlinOutput(source, moduleName: "ArrayMapIndexed", expected: "[10, 21, 32]\n")
    }

    @Test func testCodegenArrayFilterIndexedKeepsOnlyIndexMatches() throws {
        let source = """
        fun main() {
            val arr = arrayOf(10, 20, 30, 40)
            println(arr.filterIndexed { index, value -> index % 2 == 0 })
        }
        """

        try assertKotlinOutput(source, moduleName: "ArrayFilterIndexed", expected: "[10, 30]\n")
    }

    @Test func testCodegenArrayMapNotNullDropsNullResults() throws {
        let source = """
        fun main() {
            val arr = arrayOf(1, 2, 3, 4, 5)
            println(arr.mapNotNull { if (it % 2 == 0) it * 10 else null })
        }
        """

        try assertKotlinOutput(source, moduleName: "ArrayMapNotNull", expected: "[20, 40]\n")
    }

    @Test func testCodegenArrayFilterNotExcludesMatchingElements() throws {
        let source = """
        fun main() {
            val arr = arrayOf(1, 2, 3, 4, 5)
            println(arr.filterNot { it % 2 == 0 })
        }
        """

        try assertKotlinOutput(source, moduleName: "ArrayFilterNot", expected: "[1, 3, 5]\n")
    }

    @Test func testCodegenArrayFilterNotNullDropsNullElements() throws {
        let source = """
        fun main() {
            val arr: Array<Int?> = arrayOf(1, null, 2, null, 3)
            println(arr.filterNotNull())
        }
        """

        try assertKotlinOutput(source, moduleName: "ArrayFilterNotNull", expected: "[1, 2, 3]\n")
    }

    @Test func testCodegenArrayFirstAndLastZeroArgReturnEndpointsAndThrowWhenEmpty() throws {
        let source = """
        fun main() {
            val arr = arrayOf(5, 10, 15)
            println(arr.first())
            println(arr.last())
            println(arr.firstOrNull())
            println(arr.lastOrNull())

            val empty = emptyArray<Int>()
            println(empty.firstOrNull())
            println(empty.lastOrNull())
            try {
                empty.first()
            } catch (e: NoSuchElementException) {
                println("first-empty: ${e.message}")
            }
            try {
                empty.last()
            } catch (e: NoSuchElementException) {
                println("last-empty: ${e.message}")
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ArrayFirstLastZeroArg",
            expected:
                """
                5
                15
                5
                15
                null
                null
                first-empty: Array is empty.
                last-empty: Array is empty.
                """
                + "\n"
        )
    }

    @Test func testCodegenArrayFirstAndLastWithPredicateReturnMatchOrThrow() throws {
        let source = """
        fun main() {
            val arr = arrayOf(5, 10, 15, 20)
            println(arr.first { it > 10 })
            println(arr.firstOrNull { it > 100 })
            println(arr.last { it < 20 })
            println(arr.lastOrNull { it > 100 })
            try {
                arr.first { it > 100 }
            } catch (e: NoSuchElementException) {
                println("first-pred: ${e.message}")
            }
            try {
                arr.last { it > 100 }
            } catch (e: NoSuchElementException) {
                println("last-pred: ${e.message}")
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ArrayFirstLastPredicate",
            expected:
                """
                15
                null
                15
                null
                first-pred: Array contains no element matching the predicate.
                last-pred: Array contains no element matching the predicate.
                """
                + "\n"
        )
    }
}
#endif
