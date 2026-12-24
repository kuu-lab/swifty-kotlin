#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionByteArrayConversionDeclarationTests {
    @Test(arguments: [("List<Byte>", "."), ("Collection<Byte>?", "?.")])
    func withoutADeclarationReportsAnUnresolvedMember(receiver: String, operatorToken: String) throws {
        let ctx = try semaContext(from: """
        fun probe(values: \(receiver)) = values\(operatorToken)toByteArray()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024")], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    @Test
    func anExplicitSameNamedExtensionStillResolves() throws {
        let ctx = try semaContext(from: """
        fun probe(values: List<String>): String {
            fun List<String>.toByteArray(): String = "lexical"
            return values.toByteArray()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif
