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
    func maxOfOrNullWithoutADeclarationIsUnresolved() throws {
        _ = try semaContext(
            from: """
            fun probe(xs: List<Int>): Int? = xs.maxOfOrNull { it }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: false
        )
    }

    @Test
    func floatingSelectorsResolveWithoutAContextualResultType() throws {
        _ = try semaContext(
            from: """
            fun probe(singles: Iterable<Float>, doubles: Iterable<Double>) {
                val a = singles.maxOf { it }
                val b = singles.minOf { it }
                val c = doubles.maxOfOrNull { it }
                val d = doubles.minOfOrNull { it }
                val e = doubles.minOf<Double, Double> { it }
                val singleMax: Float = a
                val singleMin: Float = b
                val doubleMax: Double? = c
                val doubleMin: Double? = d
                val explicitGeneric: Double = e
            }
            """,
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
