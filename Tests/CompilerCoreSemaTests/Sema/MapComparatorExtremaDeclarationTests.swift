@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapComparatorExtremaDeclarationTests {
    @Test
    func declaredComparatorAcceptsSupertypesOfProjectedEntries() throws {
        let ctx = try semaContext(from: """
            fun check(
                values: Map<out Number, String?>,
                comparator: Comparator<Any?>,
                optional: Map<Number, String?>?
            ) {
                val biggest: Map.Entry<Number, String?>? = values.maxWithOrNull(comparator = comparator)
                val smallest: Map.Entry<Number, String?>? = optional?.minWithOrNull(comparator = comparator)
            }
            """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test
    func unrelatedComparatorAndUnknownLabelAreRejected() throws {
        let ctx = try semaContext(from: """
            fun check(values: Map<Int, String>, wrong: Comparator<String>, valid: Comparator<Any?>) {
                values.maxWithOrNull(comparator = wrong)
                values.minWithOrNull(order = valid)
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 2)
    }
}
