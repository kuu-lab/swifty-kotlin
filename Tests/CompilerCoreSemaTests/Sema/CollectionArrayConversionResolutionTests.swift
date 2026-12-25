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
