#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionIteratorTests {
    @Test func testCodegenCollectionIteratorUsesListRuntimeHelper() throws {
        let source = """
        fun firstList(values: List<Int>): Int {
            val iterator = values.iterator()
            return if (iterator.hasNext()) iterator.next() else -1
        }

        fun firstSet(values: Set<Int>): Int {
            val iterator = values.iterator()
            return if (iterator.hasNext()) iterator.next() else -1
        }

        fun firstCollection(values: Collection<Int>): Int {
            val iterator = values.iterator()
            return if (iterator.hasNext()) iterator.next() else -1
        }
        """

        let ctx = try loweringContext(from: source, moduleName: "CollectionIteratorRuntime", emit: .kirDump, includeStdlib: true)

        let module = try #require(ctx.kir)
        for functionName in ["firstList", "firstSet", "firstCollection"] {
            let body = try findKIRFunctionBody(named: functionName, in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            #expect(callees.contains(try runtimeABICallee("list_iterator")), "\(functionName) should call kk_list_iterator")
            #expect(!callees.contains(try runtimeABICallee("range_iterator")), "\(functionName) should not call __kk_range_iterator")
        }
    }

}

@Suite
struct CodegenBackendCollectionLastIndexOfTests {

    @Test
    func testCodegenListLastIndexOfUsesRuntimeHelper() throws {
        let source = """
        fun main() {
            val ints: List<Int> = listOf(1, 2, 3, 2)
            println(ints.lastIndexOf(2))
            println(ints.lastIndexOf(4))

            val words: List<String> = listOf("alpha", "beta", "alpha")
            println(words.lastIndexOf("alpha"))
            println(words.lastIndexOf("gamma"))
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionLastIndexOf", expected: "3\n-1\n2\n-1\n")
    }
}

@Suite
struct CodegenBackendCollectionLastOrNullTests {

    @Test
    func codegenListLastOrNullUsesRuntimeHelper() throws {
        let source = """
        fun main() {
            val ints = listOf(1, 2, 3)
            println(ints.lastOrNull() ?: -1)

            val emptyInts = emptyList<Int>()
            println(emptyInts.lastOrNull() ?: -1)

            val words = listOf("alpha", "beta")
            println(words.lastOrNull() ?: "missing")

            val emptyWords = emptyList<String>()
            println(emptyWords.lastOrNull() ?: "missing")
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionLastOrNull", expected: "3\n-1\nbeta\nmissing\n")
    }
}

@Suite
struct CodegenBackendCollectionLastTests {
    @Test
    func testCodegenMapValuesFirstAndLast() throws {
        let source = """
        fun main() {
            val map = mutableMapOf("k" to 1)
            println(map.values.first())
            println(map.values.last())
        }
        """

        try assertKotlinOutput(source, moduleName: "IterableLastRuntime", expected: "1\n1\n")
    }
}
#endif
