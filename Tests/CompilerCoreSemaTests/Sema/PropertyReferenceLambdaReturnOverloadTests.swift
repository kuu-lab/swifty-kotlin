#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct PropertyReferenceLambdaReturnOverloadTests {
    @Test
    func propertyReferenceSelectsComparableOverloadByItsValueType() throws {
        _ = try semaContext(
            from: """
            import kotlin.experimental.ExperimentalTypeInference

            data class P(val n: Int)
            fun lenOf(p: P): Int = p.n

            @OptIn(ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T> Iterable<T>.pick(selector: (T) -> Double): Double = 0.0

            @OptIn(ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T, R : Comparable<R>> Iterable<T>.pick(selector: (T) -> R): R = selector(first())

            fun probe(ps: List<P>, words: List<String>) {
                val byProperty: Int = ps.pick(P::n)
                val byFunction: Int = ps.pick(::lenOf)
                val byLambda: Double = ps.pick { it.n.toDouble() }
                val byMemberProperty: Int = words.pick(String::length)
            }
            """,
            includeStdlib: true
        )
    }

    @Test
    func propertyReferenceInGenericComparableCallKeepsItsValueType() throws {
        _ = try semaContext(
            from: """
            data class P(val n: Int)
            fun <T, R : Comparable<R>> Iterable<T>.top(selector: (T) -> R): R = selector(first())
            fun probe(ps: List<P>) {
                val n: Int = ps.top(P::n)
            }
            """,
            includeStdlib: true
        )
    }
}
#endif
