#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendCompareValuesByImplicitSelectorsTests {
    @Test(arguments: [true, false])
    func implicitSelectorsResolve(allowDefaultStdlibLibrary: Bool) throws {
        let source = """
        fun main() {
            println(compareValuesBy(1, 2, { it }, { it }))
            println(compareValuesBy("a", "b", { it.length }, { it }))
            println(compareValuesBy(1, 2, { it }, { it }, { it }))
            println(compareValuesBy(1, 2, { x: Int -> x }, { it }))
            println(compareValuesBy(1, 2, { it }, { x: Int -> x }))
            println(compareValuesBy(1, 2, { it }, { it }, { it }, { it }))
            println(compareValuesBy(1, 2, { it }))
            println(compareValuesBy(1, 2, reverseOrder<Int>()) { it })
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "CompareValuesByImplicitSelectors",
            expected: "-1\n-1\n-1\n-1\n-1\n-1\n-1\n1\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

@Suite
struct CodegenBackendComparisonsRuntimeEdgeCasesTests {

    @Test
    func testCodegenCompilesCompareByDescendingSelector() throws {
        let source = """
        fun main() {
            val words = listOf("pear", "fig", "apple")
            val byLengthDesc = compareByDescending<String> { it.length }
            println(words.sortedWith(byLengthDesc))
        }
        """

        try assertKotlinOutput(source, moduleName: "CompareByDescendingSelector", expected: "[apple, pear, fig]\n")
    }

    @Test
    func testCodegenListMinWithReturnsComparatorMinimumAndThrowsOnEmpty() throws {
        let source = """
        fun main() {
            println(listOf(5, 2, 3).minWith(reverseOrder<Int>()))
            try {
                emptyList<Int>().minWith(reverseOrder<Int>())
                println("missing")
            } catch (e: NoSuchElementException) {
                println("empty")
            }
        }
        """

        try assertKotlinOutput(source, moduleName: "ListMinWithRuntime", expected: "5\nempty\n")
    }

}

@Suite
struct CodegenBackendConcurrentModificationExceptionTests {

    @Test
    func codegenCatchesConcurrentModificationException() throws {
        let source = """
        fun main() {
            try {
                throw ConcurrentModificationException("modified")
            } catch (e: ConcurrentModificationException) {
                println("concurrent")
            }

            try {
                throw ConcurrentModificationException()
            } catch (e: RuntimeException) {
                println("runtime")
            }
        }
        """

        try assertKotlinOutput(source, moduleName: "ConcurrentModificationExceptionCase", expected: "concurrent\nruntime\n")
    }
}
#endif
