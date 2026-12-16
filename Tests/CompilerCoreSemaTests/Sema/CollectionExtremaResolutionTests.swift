#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionExtremaResolutionTests {
    @Test(arguments: [
        "listOf(Plain(1)).max()",
        "listOf(Plain(1)).minOrNull()",
        "setOf(Plain(1)).maxOrNull()",
        "setOf<Any>(1).minOrNull()",
        "sequenceOf(Plain(1)).max()",
        "listOf(Plain(1)).maxBy { it }",
        "setOf(1).minOfOrNull { Plain(it) }",
    ])
    func nonComparableElementsViolateTheComparableBound(call: String) throws {
        _ = try semaContext(
            from: """
            class Plain(val n: Int)
            fun probe() = \(call)
            """,
            expecting: [.error("KSWIFTK-SEMA-BOUND")],
            includeStdlib: true
        )
    }

    @Test
    func comparableReceiversResolveToBundledDeclarations() throws {
        _ = try semaContext(
            from: """
            data class Ver(val n: Int) : Comparable<Ver> {
                override fun compareTo(other: Ver): Int = n.compareTo(other.n)
            }
            fun probe(items: Iterable<Int>, words: Set<String>) {
                val a: Int = items.max()
                val b: String? = words.minOrNull()
                val c: Ver = listOf(Ver(1)).max()
                val d: Double? = sequenceOf(1.5).maxOrNull()
                val e: String = words.maxBy { it.length }
                val f: Int? = (1..3).minByOrNull { -it }
                val g: Map.Entry<String, Int>? = mapOf("a" to 1).maxByOrNull { it.value }
            }
            """,
            includeStdlib: true
        )
    }
}
#endif
