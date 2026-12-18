#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionListOfNotNullTests {

    @Test
    func testCodegenListOfNotNullFiltersNullElements() throws {
        let source = """
        fun maybeInt(value: Int): Int? = if (value > 0) value else null
        fun maybeString(value: String?): String? = value

        fun main() {
            val empty = listOfNotNull<Int>()
            println(empty)
            println(empty.size)

            val ints = listOfNotNull(maybeInt(1), maybeInt(-1), 2)
            println(ints)
            println(ints.size)

            val words = listOfNotNull(maybeString("alpha"), maybeString(null), "beta")
            println(words)
            println(words.size)
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionListOfNotNull", expected: "[]\n0\n[1, 2]\n2\n[alpha, beta]\n2\n")
    }
}

@Suite
struct CodegenBackendCollectionMapIndexedNotNullTests {

    @Test
    func testCodegenListMapIndexedNotNullUsesRuntimeHelper() throws {
        let source = """
        fun maybeWord(index: Int, value: String): String? = if (index % 2 == 0) value + index else null
        fun maybeInt(index: Int, value: Int): Int? = if (index + value > 2) index + value else null

        fun main() {
            val words = listOf("a", "bb", "ccc").mapIndexedNotNull { index, value -> maybeWord(index, value) }
            println(words)
            println(words.size)

            val numbers = listOf(0, 1, 2).mapIndexedNotNull { index, value -> maybeInt(index, value) }
            println(numbers)
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionMapIndexedNotNull", expected: "[a0, ccc2]\n2\n[4]\n")
    }
}

@Suite(.serialized)
struct CodegenBackendCollectionMapIndexedNotNullToTests {

    @Test
    func testCodegenListMapIndexedNotNullToUsesRuntimeHelper() throws {
        let source = """
        fun maybeWord(index: Int, value: String): String? = if (index % 2 == 0) value + index else null

        fun main() {
            val dest = mutableListOf("seed")
            val returned = listOf("a", "bb", "ccc").mapIndexedNotNullTo(dest) { index, value ->
                maybeWord(index, value)
            }
            println(dest)
            println(returned)
            println(dest.size)
        }
        """

        try assertKotlinOutput(source, moduleName: "ListMapIndexedNotNullToRuntime", expected: "[seed, a0, ccc2]\n[seed, a0, ccc2]\n3\n")
    }
}

@Suite
struct CodegenBackendCollectionMapTests {
    @Test
    func testCodegenListMapUsesRuntimeHelper() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3)
            val offset = 5
            val shifted = values.map { it + offset }
            println(shifted)
            println(shifted.size)

            val words = listOf("a", "bb").map { it + "!" }
            println(words)
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionMap", expected: "[6, 7, 8]\n3\n[a!, bb!]\n")
    }
}
#endif
