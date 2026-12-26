@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapComparatorRequiringEntryDeclarationTests {
    @Test
    func declaredComparatorAcceptsSupertypesOfProjectedEntries() throws {
        let ctx = try semaContext(from: """
            fun check(
                values: Map<out Number, String?>,
                comparator: Comparator<Any?>,
                optional: Map<Number, String?>?
            ) {
                val biggest: Map.Entry<Number, String?> = values.maxWith(comparator = comparator)
                val smallest: Map.Entry<Number, String?>? = optional?.minWith(comparator = comparator)
            }
            """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test
    func unrelatedComparatorAndUnknownLabelAreRejected() throws {
        let ctx = try semaContext(from: """
            fun check(values: Map<Int, String>, wrong: Comparator<String>, valid: Comparator<Any?>) {
                values.maxWith(comparator = wrong)
                values.minWith(order = valid)
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 2)
    }
}
