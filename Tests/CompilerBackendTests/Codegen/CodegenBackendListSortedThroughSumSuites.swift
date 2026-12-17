#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendListSortedByDescendingTests {

    @Test
    func testCodegenListSortedByDescendingUsesPrimitiveAndObjectSelectorPaths() throws {
        let source = """
        fun main() {
            println(listOf(21, 12, 22, 11).sortedByDescending { it % 10 })
            println(listOf("b", "a", "c").sortedByDescending { it })
        }
        """

        try assertKotlinOutput(source, moduleName: "ListSortedByDescendingRuntime", expected: "[12, 22, 21, 11]\n[c, b, a]\n")
    }

    @Test
    func testCodegenListComparatorConsumersHonorContravarianceAndNullableSelector() throws {
        let source = """
        fun main() {
            val values = listOf("a", "bb", "ccc", "dddd")
            val comparator: Comparator<Any> = Comparator { left, right ->
                left.toString().length - right.toString().length
            }

            println(values.maxWith(comparator))
            println(values.maxWithOrNull(comparator))
            println(values.minWith(comparator))
            println(values.minWithOrNull(comparator))
            println(values.sortedWith(comparator))
            println(values.sortedByDescending { value ->
                if (value.length % 2 == 0) null else value.length
            })
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ListComparatorConsumersRuntime",
            expected: "dddd\ndddd\na\na\n[a, bb, ccc, dddd]\n[ccc, a, bb, dddd]\n"
        )
    }
}

@Suite(.serialized)
struct CodegenBackendListSortedByTests {

    @Test
    func testCodegenListSortedByUsesPrimitiveAndObjectSelectorPaths() throws {
        let source = """
        fun main() {
            println(listOf(22, 12, 21, 11).sortedBy { it % 10 })
            println(listOf("b", "a", "c").sortedBy { it })
        }
        """

        try assertKotlinOutput(source, moduleName: "ListSortedByRuntime", expected: "[21, 11, 22, 12]\n[a, b, c]\n")
    }
}

@Suite
struct CodegenBackendListSortedDescendingTests {

    @Test
    func testCodegenListSortedDescendingUsesPrimitiveAndObjectPaths() throws {
        let source = """
        fun main() {
            println(listOf(3, 1, 2).sortedDescending())
            println(listOf("b", "a", "c").sortedDescending())
        }
        """

        try assertKotlinOutput(source, moduleName: "ListSortedDescendingRuntime", expected: "[3, 2, 1]\n[c, b, a]\n")
    }
}

@Suite
struct CodegenBackendListSumByDoubleTests {

    @Test
    func testCodegenListSumByDoubleUsesListRuntime() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3)
            println(values.sumByDouble { if (it == 2) 1.5 else 0.25 })
            println(emptyList<Int>().sumByDouble { 1.0 })
        }
        """

        try assertKotlinOutput(source, moduleName: "ListSumByDoubleRuntime", expected: "2.0\n0.0\n")
    }
}

@Suite(.serialized)
struct CodegenBackendListSumByTests {

    @Test
    func testCodegenListSumByUsesListRuntime() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3)
            println(values.sumBy { it * it })
            println(emptyList<Int>().sumBy { it * 10 })
        }
        """

        try assertKotlinOutput(source, moduleName: "ListSumByRuntime", expected: "14\n0\n")
    }
}
#endif
