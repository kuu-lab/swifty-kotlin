@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapEntryExtremaDeclarationTests {
    @Test
    func projectedKeyAndEntryResultArePreserved() throws {
        let ctx = try semaContext(from: """
            fun probe(
                values: Map<out Number, String?>,
                selector: (Map.Entry<Number, String?>) -> Int
            ) {
                val largest: Map.Entry<Number, String?>? = values.maxByOrNull(selector = selector)
                val smallest: Map.Entry<Number, String?>? = values.minByOrNull(selector = { it.value?.length ?: 0 })
            }
            """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test
    func mapCannotInventEntryExtremaWithoutTheDeclarations() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(values: Map<Int, String>) {
                values.maxByOrNull { candidate: Int -> candidate }
                values.minByOrNull { candidate: Int -> candidate }
            }
            """,
        ], expecting: [.error(count: 2)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0024"])
    }
}
