@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapSelectorComparatorDeclarationTests {
    @Test
    func selectorResultAndComparatorDetermineOrdinaryGenericType() throws {
        let ctx = try semaContext(from: """
            fun check(
                values: Map<out Number, String?>,
                comparator: Comparator<Any?>,
                selector: (Map.Entry<Number, String?>) -> String
            ) {
                val maximum: String = values.maxOfWith(selector = selector, comparator = comparator)
                val minimum: String = values.minOfWith(comparator = comparator, selector = selector)
                val maybeMaximum: String? = values.maxOfWithOrNull(comparator = comparator) { it.value ?: "?" }
                val maybeMinimum: String? = values.minOfWithOrNull(selector = selector, comparator = comparator)
            }
            """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test
    func unrelatedComparatorAndUnknownSelectorLabelAreRejected() throws {
        let ctx = try semaContext(from: """
            fun check(values: Map<Int, String>, wrong: Comparator<Int>, valid: Comparator<String>) {
                values.maxOfWith(comparator = wrong, selector = { it.value })
                values.minOfWithOrNull(comparator = valid, transform = { it.value })
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 2)
    }
}
