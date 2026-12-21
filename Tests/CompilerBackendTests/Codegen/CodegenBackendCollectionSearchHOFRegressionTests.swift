@testable import CompilerCore
import Foundation
#if canImport(Testing)
import Testing

@Suite
struct CodegenBackendCollectionSearchHOFRegressionTests {

    @Test
    func codegenPrivateNestedContainsInFold() throws {
        _ = try testStdlibArtifactPath()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/private_nested_contains_fold.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "PrivateNestedContainsFold",
            expected: "13\n13\n3\n4\n23\n",
            optLevel: .O0,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func codegenListBinarySearchByGenericSelector() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/list_binary_search_by_generic_selector.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "ListBinarySearchByGenericSelector",
            expected: "2\n-3\n2\n2\n-3\n2\n2\n1\n1\n1\n1\n1\n-1\n-3\nselector threw\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func codegenArrayRequireNoNulls() throws {
        _ = try testStdlibArtifactPath()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/array_require_no_nulls.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "ArrayRequireNoNulls",
            expected: "[1, 2]\nnull rejected\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func codegenArrayIndexOfFirstUsesSourceImplementation() throws {
        let source = """
        fun main() {
            val maze=arrayOf(charArrayOf('S','.'));println(maze.indexOfFirst { 'S' in it })

            val emptyCalls = intArrayOf(0)
            val emptyIndex = emptyArray<Int>().indexOfFirst { emptyCalls[0]++; true }
            println(emptyIndex)
            println(emptyCalls[0])

            val noMatchCalls = intArrayOf(0)
            val noMatchIndex = arrayOf(1, 2, 3).indexOfFirst { noMatchCalls[0]++; it == 4 }
            println(noMatchIndex)
            println(noMatchCalls[0])

            val firstCalls = intArrayOf(0)
            val firstIndex = arrayOf(4, 5, 6).indexOfFirst { firstCalls[0]++; it == 4 }
            println(firstIndex)
            println(firstCalls[0])

            val middleCalls = intArrayOf(0)
            val middleIndex = arrayOf(4, 5, 6).indexOfFirst { middleCalls[0]++; it == 5 }
            println(middleIndex)
            println(middleCalls[0])

            val lastCalls = intArrayOf(0)
            val lastIndex = arrayOf(4, 5, 6).indexOfFirst { lastCalls[0]++; it == 6 }
            println(lastIndex)
            println(lastCalls[0])

            val covariant: Array<out String> = arrayOf("a", "b")
            println(covariant.indexOfFirst { it == "b" })
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ArrayIndexOfFirstSource",
            expected: "0\n-1\n0\n-1\n3\n0\n1\n1\n2\n2\n3\n1\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func codegenListBinarySearchUsesSourceImplementation() throws {
        let source = """
        fun main() {
            val nums = listOf(1, 3, 5, 7, 9)
            println(nums.binarySearch(5))
            println(nums.binarySearch(4))
            println(nums.binarySearch(5, 1, 4))
            println(nums.binarySearch { it - 7 })
            println(nums.binarySearchBy(7) { it })
            val natural = naturalOrder<Int>()
            println(nums.binarySearch(6, natural))
            println(nums.binarySearch(3, natural, fromIndex = 2))
            println(nums.binarySearch(9, natural, toIndex = 4))
            println(nums.binarySearch(6, natural, toIndex = 4))
            println(nums.binarySearch(6, natural, fromIndex = 1, toIndex = 4))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ListBinarySearchSource",
            expected: "2\n-3\n2\n3\n3\n-4\n-3\n-5\n-4\n-4\n",
            allowDefaultStdlibLibrary: true
        )
    }
}
#endif
