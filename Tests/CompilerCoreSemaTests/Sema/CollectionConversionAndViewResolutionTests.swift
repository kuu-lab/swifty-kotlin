@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MutableSetConversionResolutionTests {
    @Test func mutableSetConversionsRequireDeclaredFunctionsWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun sequence(values: Sequence<Int>) = values.toMutableSet()
        fun <S : Sequence<Int>> bounded(values: S) = values.toMutableSet()
        fun iterable(values: Iterable<Int>) = values.toMutableSet()
        fun collection(values: Collection<Int>) = values.toMutableSet()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 4)], includeStdlib: false)
    }

    @Test func lexicalMutableSetConversionKeepsItsDeclaredResultWithoutStdlib() throws {
        _ = try semaContext(from: """
        private fun Sequence<Int>.toMutableSet(): String = "local"
        fun lexical(values: Sequence<Int>?): String? = values?.toMutableSet()
        """, includeStdlib: false)
    }
}

@Suite
struct CollectionAsSequenceDeclarationTests {
    enum ContextualArgument: CaseIterable {
        case call, template, mutableLocal

        var expression: String {
            switch self {
            case .call: "marker()"
            case .template: "\"${marker()}\""
            case .mutableLocal: "mutable"
            }
        }
    }

    @Test(arguments: ContextualArgument.allCases)
    func userExtensionsUseOrdinaryResolutionWithoutAProbe(_ argument: ContextualArgument) throws {
        let ctx = try semaContext(from: [
            """
            package alternate
            fun Collection<Int>.asSequence(marker: String, suffix: String = "custom"): String = suffix + marker
            """,
            """
            package witness
            import alternate.asSequence
            fun marker(): String = "hello"
            fun use(values: Collection<Int>): String {
                var mutable = "value"
                return values.asSequence(marker = \(argument.expression))
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, args, _) = expression, args.count == 1,
                  name == ctx.interner.intern("asSequence") else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ["alternate", "asSequence"].map(ctx.interner.intern))
        #expect(binding.parameterMapping == [0: 0])
    }
}

#if canImport(Testing)
@Suite
struct CollectionAsIterableDeclarationTests {
    @Test(arguments: ["Iterable<Int>", "List<Int>", "Sequence<Int>", "Array<Int>", "LongArray"])
    func withoutDeclarationReportsAnUnresolvedMember(receiver: String) throws {
        let ctx = try semaContext(from: """
        fun probe(value: \(receiver)) = value.asIterable()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024")], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    @Test
    func explicitDeclarationStillResolvesForAnArrayReceiver() throws {
        let ctx = try semaContext(from: """
        fun probe(value: Array<String>): String {
            fun Array<String>.asIterable(): String = "lexical"
            return value.asIterable()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif

#if canImport(Testing)
@Suite
struct CollectionAsSequenceBootstrapTests {
    @Test(arguments: [
        ("Iterable<Int>", "."), ("Collection<Int>", "."), ("Sequence<Int>", "."),
        ("Iterable<Int>?", "?."), ("Sequence<Int>?", "?."),
    ])
    func withoutAnImplementationReportsAnUnresolvedMember(receiver: String, operatorToken: String) throws {
        let ctx = try semaContext(from: """
        fun probe(v: \(receiver)) = v\(operatorToken)asSequence()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024")], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    @Test(arguments: ["List<Int>", "MutableList<Int>", "Array<Int>", "LongArray"])
    func existingNativeBootstrapCallsStillResolve(receiver: String) throws {
        let ctx = try kirContext(from: """
        fun probe(v: \(receiver)) = v.asSequence()
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        _ = try #require(ctx.kir)
    }

    @Test
    func explicitIterableExtensionStillResolvesWithoutStdlib() throws {
        let ctx = try semaContext(from: """
        fun probe(value: Iterable<Int>): String {
            fun Iterable<Int>.asSequence(): String = "lexical"
            return value.asSequence()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif

#if canImport(Testing)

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
