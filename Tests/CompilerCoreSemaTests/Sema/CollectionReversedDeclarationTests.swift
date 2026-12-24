#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionReversedDeclarationTests {
    @Test(arguments: ["List<Int>", "Collection<Int>", "Iterable<Int>", "Sequence<Int>"])
    func withoutADeclarationReportsAnUnresolvedMember(receiver: String) throws {
        let ctx = try semaContext(from: """
        fun probe(values: \(receiver)) = values.reversed()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024")], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    @Test
    func anExplicitSameNamedExtensionStillResolves() throws {
        let ctx = try semaContext(from: """
        fun probe(values: List<String>): String {
            fun List<String>.reversed(): String = "lexical"
            return values.reversed()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif
