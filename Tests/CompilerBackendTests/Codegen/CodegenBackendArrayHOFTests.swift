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
