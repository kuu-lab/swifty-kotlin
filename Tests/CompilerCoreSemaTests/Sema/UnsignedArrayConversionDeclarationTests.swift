#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct UnsignedArrayConversionDeclarationTests {
    @Test(arguments: ["UByte", "UShort", "UInt", "ULong"])
    func collectionConversionNeedsAVisibleDeclaration(element: String) throws {
        let ctx = try semaContext(from: """
        @file:OptIn(ExperimentalUnsignedTypes::class)
        fun list(values: List<\(element)>) = values.to\(element)Array()
        fun collection(values: Collection<\(element)>?) = values?.to\(element)Array()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0024"])
    }

    @Test
    func anExplicitSameNamedExtensionStillResolves() throws {
        let ctx = try semaContext(from: """
        fun probe(values: List<String>): String {
            fun List<String>.toUIntArray(): String = "lexical"
            return values.toUIntArray()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif
