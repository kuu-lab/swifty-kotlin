#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PrimitiveArrayConversionDeclarationTests {
    @Test(arguments: ["Char", "Boolean", "Short", "Double", "Float", "Int", "Long"])
    func collectionConversionNeedsAVisibleDeclaration(element: String) throws {
        let ctx = try semaContext(from: """
        fun list(values: List<\(element)>) = values.to\(element)Array()
        fun collection(values: Collection<\(element)>) = values.to\(element)Array()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0024"])
    }

    @Test
    func anExplicitSameNamedExtensionStillResolves() throws {
        let ctx = try semaContext(from: """
        fun probe(values: List<String>): String {
            fun List<String>.toIntArray(): String = "lexical"
            return values.toIntArray()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif
