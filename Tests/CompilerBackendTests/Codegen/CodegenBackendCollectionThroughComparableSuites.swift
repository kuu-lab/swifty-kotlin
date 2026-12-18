#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionSliceTests {

    @Test func testCodegenListSliceUsesRangeAndIterableRuntimeHelpers() throws {
        let source = """
        fun printSlices(values: List<Int>) {
            println(values.slice(1..3))
            println(values.slice(listOf(3, 1, 3)))
        }

        fun main() {
            printSlices(listOf(10, 20, 30, 40, 50))
            println(listOf("a", "b", "c").slice(0..1))
            println(listOf("a", "b", "c").slice(listOf(2, 0)))
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionSlice", expected: "[20, 30, 40]\n[40, 20, 40]\n[a, b]\n[c, a]\n")
    }
}

@Suite
struct CodegenBackendCollectionZipTransformNonLocalReturnTests {

    @Test
    func testIterableZipTransformPreservesNonLocalReturn() throws {
        let source = """
        private fun returnFromZip(values: List<Int>): Int {
            values.zip(listOf(7, 8, 9)) { value, _ ->
                if (value == 2) return 36
                value
            }
            return 0
        }

        fun main() {
            println(returnFromZip(listOf(1, 2, 3)))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionZipTransformNonLocalReturn",
            expected: "36\n"
        )
    }
}

@Suite
struct CodegenBackendComparableMinOfEdgeCasesTests {

    @Test
    func testCodegenCompilesComparableMinOfEdgeCases() throws {
        let source = """
        fun main() {
            // 2-arg Comparable minOf
            println(minOf("banana", "apple"))

            // 3-arg Comparable minOf
            println(minOf("cherry", "apple", "banana"))

            // vararg Comparable minOf (4 args)
            println(minOf("date", "banana", "apple", "cherry"))

            // vararg with winner at start
            println(minOf("ant", "zebra", "cat"))

            // vararg with winner at end
            println(minOf("zebra", "cat", "ant"))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ComparableMinOfEdgeCases",
            expected:
                """
                apple
                apple
                apple
                ant
                ant

                """
        )
    }
}
#endif
