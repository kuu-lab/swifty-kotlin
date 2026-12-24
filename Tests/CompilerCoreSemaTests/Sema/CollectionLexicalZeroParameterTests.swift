@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionLexicalZeroParameterTests {
    enum Scenario: CaseIterable {
        case packageOverride, explicitImport, localOverride, safeCall
    }

    @Test(arguments: Scenario.allCases)
    func applicableDeclarationOwnsReceiverOnlyCall(_ scenario: Scenario) throws {
        let specificImport = scenario == .explicitImport ? "import foreign.requireNoNulls" : ""
        let nullable = scenario == .safeCall ? "?" : ""
        let localExtension = scenario == .localOverride
            ? "fun Collection<Int?>.requireNoNulls(): String = \"local\"" : ""
        let ctx = try semaContext(from: [
            """
            package foreign
            fun Collection<Int?>.requireNoNulls(): String = "imported"
            """,
            """
            package witness
            \(specificImport)
            private fun Collection<Int?>.requireNoNulls(): String = "package"
            fun use(values: Collection<Int?>\(nullable)): String\(nullable) {
                \(localExtension)
                return values\(nullable).requireNoNulls()
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                guard name == ctx.interner.intern("requireNoNulls") else { return nil }
                return ExprID(rawValue: Int32(index))
            default:
                return nil
            }
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        switch scenario {
        case .packageOverride, .safeCall:
            #expect(callee.fqName == ["witness", "requireNoNulls"].map(ctx.interner.intern))
        case .explicitImport:
            #expect(callee.fqName == ["foreign", "requireNoNulls"].map(ctx.interner.intern))
        case .localOverride:
            #expect(callee.flags.contains(.localFunction))
        }
    }

    @Test(arguments: [
        "marker: String = \"default\"",
        "vararg markers: String",
    ])
    func emptyCallUsesAnApplicableDeclarationWithOmittableParameters(_ parameters: String) throws {
        let ctx = try semaContext(from: [
            "package imported; fun Collection<Int?>.requireNoNulls(\(parameters)): String = \"imported\"",
            """
            package witness
            import imported.requireNoNulls
            private fun Collection<Int?>.requireNoNulls(): String = "package"
            fun use(values: Collection<Int?>): String = values.requireNoNulls()
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, args, _) = expression,
                  name == ctx.interner.intern("requireNoNulls"), args.isEmpty
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ["imported", "requireNoNulls"].map(ctx.interner.intern))
        #expect(binding.parameterMapping.isEmpty)
    }

    @Test
    func competingExplicitImportsDoNotChoosePackageOrBootstrap() throws {
        _ = try semaContext(from: [
            "package first; fun Collection<Int?>.requireNoNulls(): String = \"first\"",
            "package second; fun Collection<Int?>.requireNoNulls(): String = \"second\"",
            """
            package witness
            import first.requireNoNulls
            import second.requireNoNulls
            fun Collection<Int?>.requireNoNulls(): String = "package"
            fun use(values: Collection<Int?>): String = values.requireNoNulls()
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
}
