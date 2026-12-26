@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangePredicateExtremumResolutionTests {
    private let declarations = """
    package kotlin.ranges
    open class IntProgression { val first: Int = 1; val last: Int = 5 }
    class IntRange : IntProgression()
    fun IntProgression.first(): Int = this.first
    fun IntProgression.last(): Int = this.last
    fun IntRange.first(predicate: (Int) -> Boolean): Int = this.first
    fun IntRange.last(predicate: (Int) -> Boolean): Int = this.last
    fun IntRange.firstOrNull(predicate: (Int) -> Boolean): Int? = this.first
    fun IntRange.lastOrNull(predicate: (Int) -> Boolean): Int? = this.last
    """

    @Test
    func preservesPropertiesAndNoArgumentCallsAndResolvesUserOverload() throws {
        let ctx = try semaContext(from: [
            declarations,
            """
            private fun IntRange.first(marker: String): String = marker
            fun readFirst(range: IntProgression): Int = range.first
            fun callFirst(range: IntProgression): Int = range.first()
            fun readLast(range: IntProgression): Int = range.last
            fun callLast(range: IntProgression): Int = range.last()
            fun scoped(): String = (1..5).first(marker = "local")
            fun filter(range: IntRange): Int = range.last(predicate = { it < 5 })
            fun safe(range: IntRange?): Int? = range?.firstOrNull(predicate = { it > 1 })
            """,
        ])
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test
    func rejectsUnknownPredicateLabels() throws {
        _ = try semaContext(from: [
            declarations,
            """
            fun first(range: IntRange) = range.first(other = { x: Int -> x > 1 })
            fun last(range: IntRange) = range.last(other = { x: Int -> x > 1 })
            fun nullable() = (1..5).firstOrNull(other = { x: Int -> x > 1 })
            fun safe(range: IntRange?) = range?.lastOrNull(other = { x: Int -> x > 1 })
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0002", count: 4)])
    }
}
