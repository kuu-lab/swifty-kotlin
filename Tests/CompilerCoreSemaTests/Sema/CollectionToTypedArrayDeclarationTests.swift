#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionToTypedArrayDeclarationTests {
    @Test(arguments: ["Collection<Int>", "List<Int>", "Iterable<Int>", "Sequence<Int>"])
    func withoutDeclarationReportsAnUnresolvedMember(receiver: String) throws {
        let ctx = try semaContext(from: """
        fun probe(value: \(receiver)) = value.toTypedArray()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024")], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    @Test
    func anExplicitIterableExtensionStillResolves() throws {
        let ctx = try semaContext(from: """
        fun probe(value: Iterable<Int>): String {
            fun Iterable<Int>.toTypedArray(): String = "lexical"
            return value.toTypedArray()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif
