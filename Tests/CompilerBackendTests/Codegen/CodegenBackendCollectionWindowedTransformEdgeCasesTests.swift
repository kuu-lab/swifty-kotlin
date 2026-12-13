#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionWindowedTransformEdgeCasesTests {

    @Test
    func testCodegenCollectionWindowedNonTransformOverloads() throws {
        let source = """
        fun main() {
            val list = listOf(1, 2, 3, 4, 5)
            println(list.windowed(3))
            println(list.windowed(3, 2))
            println(list.windowed(3, 2, true))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionWindowedNonTransformOverloads",
            expected:
                """
                [[1, 2, 3], [2, 3, 4], [3, 4, 5]]
                [[1, 2, 3], [3, 4, 5]]
                [[1, 2, 3], [3, 4, 5], [5]]
                """
                + "\n"
        )
    }

    @Test
    func testCodegenCollectionWindowedNamedPartialWindowsArguments() throws {
        let source = """
        fun main() {
            val numbers = listOf(1, 2, 3, 4, 5)
            println(numbers.windowed(size = 3, partialWindows = true))
            println(numbers.windowed(size = 3, step = 2, partialWindows = true))
            println(numbers.windowed(size = 3, step = 2, partialWindows = false))
            println(listOf(1, 2).windowed(size = 3, partialWindows = true))
            println(emptyList<Int>().windowed(size = 3, partialWindows = true))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionWindowedNamedPartialWindowsArguments",
            expected:
                """
                [[1, 2, 3], [2, 3, 4], [3, 4, 5], [4, 5], [5]]
                [[1, 2, 3], [3, 4, 5], [5]]
                [[1, 2, 3], [3, 4, 5]]
                [[1, 2], [2]]
                []
                """
                + "\n"
        )
    }

    @Test
    func testCodegenCollectionWindowedHandlesCollectionAndSetReceivers() throws {
        let source = """
        fun main() {
            val collection: Collection<Int> = setOf(1, 2, 3, 4)
            println(collection.windowed(2))
            println(collection.windowed(3, 2, true))

            val set = setOf(4, 5, 6)
            println(set.windowed(2))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionWindowedCollectionReceivers",
            expected:
                """
                [[1, 2], [2, 3], [3, 4]]
                [[1, 2, 3], [3, 4]]
                [[4, 5], [5, 6]]
                """
                + "\n"
        )
    }

    @Test
    func testCodegenCollectionWindowedTransformEdgeCases() throws {
        let source = """
        fun main() {
            val list = listOf(1, 2, 3, 4, 5)
            println(list.windowed(3, 2, true) { window -> window.size })
            println(list.windowed(3, 2, false) { window -> window.joinToString("-") })
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionWindowedTransformEdgeCases",
            expected:
                """
                [3, 3, 1]
                [1-2-3, 3-4-5]
                """
                + "\n"
        )
    }

    @Test
    func testCodegenWindowedNamedArgumentsAndCallableValues() throws {
        let source = """
        fun main() {
            val numbers: Iterable<Int> = listOf(1, 2, 3, 4, 5)
            val offset = 10
            val transform: (List<Int>) -> Int = { window -> window.sum() + offset }

            println(numbers.windowed(size = 3, partialWindows = true) { window ->
                window.sum() + offset
            })
            println(numbers.windowed(size = 3, step = 2, partialWindows = true) { window ->
                window.sum() + offset
            })
            printTransformedWindows(numbers, transform)
            println(numbers.windowed(size = 3) { window -> window.sum() })
        }

        fun printTransformedWindows(numbers: Iterable<Int>, transform: (List<Int>) -> Int) {
            println(numbers.windowed(3, 1, false, transform))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionWindowedNamedArgumentsAndCallableValues",
            expected:
                """
                [16, 19, 22, 19, 15]
                [16, 22, 15]
                [16, 19, 22]
                [6, 9, 12]
                """
                + "\n"
        )
    }

    @Test
    func testCodegenWindowChunkTransformKeepsBooleanCharTypeTag() throws {
        let source = """
        fun main() {
            val numbers = listOf(1, 2, 3, 4, 5, 6, 7, 8, 9, 10)
            println(numbers.chunked(3) { chunk -> chunk.map { it % 2 == 0 } })
            println(numbers.chunked(3) { it.size == 3 })
            println(numbers.windowed(3) { it.sum() > 10 })
            println(listOf(1, 3, 2).zipWithNext { a, b -> a < b })
            println(listOf(1, 2, 3).zip(listOf(3, 2, 1)) { a, b -> a < b })
            println(listOf('a', 'b', 'c').windowed(2) { it[1] })
            println(numbers.asSequence().chunked(3) { it.size == 3 }.toList())
            val pred: (List<Int>) -> Boolean = { it.size == 2 }
            println(listOf(1, 2, 3, 4).chunked(2, pred))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "WindowChunkTransformBooleanCharTag",
            expected:
                """
                [[false, true, false], [true, false, true], [false, true, false], [true]]
                [true, true, true, false]
                [false, false, true, true, true, true, true, true]
                [true, false]
                [true, false, false]
                [b, c]
                [true, true, true, false]
                [true, true]
                """
                + "\n"
        )
    }

}
#endif
