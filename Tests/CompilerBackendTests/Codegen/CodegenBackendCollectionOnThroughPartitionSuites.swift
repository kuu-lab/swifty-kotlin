#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendCollectionOnEachIndexedEdgeCasesTests {

    @Test
    func testCodegenCollectionOnEachIndexedRunsActionAndReturnsReceiver() throws {
        let source = """
        fun consume(values: List<Int>) {
            var trace = ""
            val returned = values.onEachIndexed { index, value -> trace += "$index:$value;" }
            println(trace)
            println(returned)
        }

        fun main() {
            val values = listOf(10, 20, 30)
            var localTrace = ""
            val localReturned = values.onEachIndexed { index, value -> localTrace += "$index=${value / 10};" }
            println(localTrace)
            println(localReturned)
            consume(values)
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionOnEachIndexedEdgeCases", expected: "0=1;1=2;2=3;\n[10, 20, 30]\n0:10;1:20;2:30;\n[10, 20, 30]\n")
    }
}

@Suite(.serialized)
struct CodegenBackendCollectionOrEmptyEdgeCasesTests {

    @Test
    func testCodegenCollectionOrEmptyHandlesNullableListAndMapReceivers() throws {
        let source = """
        fun main() {
            val missingList: List<Int>? = null
            val presentList: List<Int>? = listOf(1, 2, 3)
            val missingMap: Map<String, Int>? = null
            val presentMap: Map<String, Int>? = mapOf("a" to 1, "b" to 2)

            println(missingList.orEmpty())
            println(presentList.orEmpty())
            println(missingMap.orEmpty().count())
            println(presentMap.orEmpty().count())
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionOrEmptyEdgeCases", expected: "[]\n[1, 2, 3]\n0\n2\n")
    }
}

@Suite(.serialized)
struct CodegenBackendCollectionPartitionEdgeCasesTests {

    @Test
    func testCodegenCollectionPartitionSplitsElementsAndHandlesEmptySources() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3, 4, 5)
            val (evens, odds) = values.partition { it % 2 == 0 }
            println(evens)
            println(odds)

            val empty = emptyList<Int>()
            val (matchingEmpty, restEmpty) = empty.partition { it > 0 }
            println(matchingEmpty.size)
            println(restEmpty.size)

            val (allMatch, noneLeft) = listOf(2, 4, 6).partition { it % 2 == 0 }
            println(allMatch)
            println(noneLeft.size)
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionPartitionEdgeCases", expected: "[2, 4]\n[1, 3, 5]\n0\n0\n[2, 4, 6]\n0\n")
    }
}
#endif
