@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapIteratorDeclarationTests {
    @Test
    func iteratorResolvesForProjectedMapAndKeepsIterableAndLocalOverloads() throws {
        let ctx = try semaContext(from: """
            fun readOnly(values: Map<out Number, String?>): Iterator<Map.Entry<Number, String?>> = values.iterator()
            fun nullable(values: Map<Int, String>?): Iterator<Map.Entry<Int, String>>? = values?.iterator()
            fun mutable(values: MutableMap<Int, String>): MutableIterator<MutableMap.MutableEntry<Int, String>> = values.iterator()
            fun iterable(values: Iterable<Int>): Iterator<Int> = values.iterator()
            fun lexical(values: Map<Int, String>): Iterator<Int> {
                fun Map<Int, String>.iterator(): Iterator<Int> = listOf(size).iterator()
                return values.iterator()
            }
            """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
    }
}
