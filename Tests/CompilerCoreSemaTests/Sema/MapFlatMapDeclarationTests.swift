@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapFlatMapDeclarationTests {
    @Test
    func projectedMapSelectsIterableAndSequenceTransformReturns() throws {
        let ctx = try semaContext(from: """
            fun expand(input: Map<out Number, String?>, optional: Map<out Number, String?>?) {
                val a: List<String?> = input.flatMap(transform = { listOf(it.value) })
                val b: List<Number> = input.flatMap(transform = { sequenceOf(it.key) })
                val c: List<Number>? = optional?.flatMap(transform = { sequenceOf(it.key) })
                val asSequence: (Map.Entry<Number, String?>) -> Sequence<Number> = { sequenceOf(it.key) }
                val d: List<Number> = input.flatMap(asSequence)
            }
            """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test
    func rejectsWrongTransformResultAndUnknownLabel() throws {
        let ctx = try semaContext(from: """
            fun wrong(input: Map<Int, String>) {
                input.flatMap(transform = { it.value })
                input.flatMap(operation = { listOf(7) })
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 2)
    }
}
