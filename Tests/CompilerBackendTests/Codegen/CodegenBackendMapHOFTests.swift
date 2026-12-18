#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendMapHOFTests {
    @Test
    func mapKeysCollapsesDuplicateTransformedKeysKeepingTheLastWrite() throws {
        let source = """
        fun main() {
            val m = mapOf(11 to "eleven", 1 to "one", 2 to "two")
            val collapsed = m.mapKeys { it.key % 10 }
            println(collapsed.size)
            println(collapsed[1])
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "MapKeysDuplicateRuntime",
            expected: """
            2
            one

            """
        )
    }

    @Test
    func filterAndTransformPreserveInsertionOrder() throws {
        let source = """
        fun main() {
            val m = linkedMapOf(3 to "c", 1 to "a", 2 to "b", 4 to "d")
            println(m.filterKeys { it != 1 }.keys.joinToString(","))
            println(m.filterValues { it != "a" }.keys.joinToString(","))
            println(m.mapValues { it.value.uppercase() }.keys.joinToString(","))
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "MapHOFInsertionOrderRuntime",
            expected: """
            3,2,4
            3,2,4
            3,1,2,4

            """
        )
    }

    @Test
    func mapAndFlatMapReturnListsInIterationOrderWhileFilterAndTransformReturnMaps() throws {
        let source = """
        fun main() {
            val m = linkedMapOf(1 to "a", 2 to "bb", 3 to "ccc")
            val mapped: List<Int> = m.map { it.value.length }
            println(mapped)
            val flatMapped: List<Int> = m.flatMap { listOf(it.key, it.value.length) }
            println(flatMapped)
            val filtered: Map<Int, String> = m.filter { it.key > 1 }
            println(filtered.size)
            println(filtered[2])
            val transformed: Map<Int, Int> = m.mapValues { it.value.length }
            println(transformed.size)
            println(transformed[3])
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "MapHOFReturnClassificationRuntime",
            expected: """
            [1, 2, 3]
            [1, 1, 2, 2, 3, 3]
            2
            bb
            3
            3

            """
        )
    }

    @Test
    func lambdaExceptionsPropagateOutOfMapValuesAndFilter() throws {
        let source = """
        fun main() {
            val m = mapOf("a" to 1, "b" to 2, "c" to 3)
            try {
                m.mapValues { if (it.key == "b") throw RuntimeException("mapValues-boom") else it.value }
                println("mapValues-no-throw")
            } catch (e: RuntimeException) {
                println("mapValues-caught: ${e.message}")
            }
            try {
                m.filter { if (it.key == "c") throw RuntimeException("filter-boom") else it.value > 0 }
                println("filter-no-throw")
            } catch (e: RuntimeException) {
                println("filter-caught: ${e.message}")
            }
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "MapHOFLambdaExceptionRuntime",
            expected: """
            mapValues-caught: mapValues-boom
            filter-caught: filter-boom

            """
        )
    }
}
#endif
