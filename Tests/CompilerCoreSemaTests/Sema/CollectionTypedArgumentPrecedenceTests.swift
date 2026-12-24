@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionTypedArgumentPrecedenceTests {
    @Test(arguments: [true, false])
    func typedArgumentUsesFirstApplicableExtensionScope(named: Bool) throws {
        let argument = named ? "marker = value" : "value"
        let ctx = try semaContext(from: [
            """
            package imported
            fun Collection<Int>.asSequence(marker: String, suffix: String = "imported"): String = suffix
            """,
            """
            package witness
            import imported.asSequence
            private fun Collection<Int>.asSequence(marker: String): String = "package"
            fun use(values: Collection<Int>, value: String): String = values.asSequence(\(argument))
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
        #expect(callee.fqName == ["imported", "asSequence"].map(ctx.interner.intern))
        #expect(binding.parameterMapping == [0: 0])
    }

    enum FixedLiteral: CaseIterable {
        case string, boolean, character

        var fixture: (type: String, expression: String) {
            switch self {
            case .string: ("String", "\"typed\"")
            case .boolean: ("Boolean", "true")
            case .character: ("Char", "'c'")
            }
        }
    }

    @Test(arguments: FixedLiteral.allCases)
    func fixedLiteralUsesFirstApplicableExtensionScope(_ literal: FixedLiteral) throws {
        let (type, expression) = literal.fixture
        let ctx = try semaContext(from: [
            """
            package imported
            fun Collection<Int>.asSequence(marker: \(type), suffix: String = "imported"): String = suffix
            """,
            """
            package witness
            import imported.asSequence
            private fun Collection<Int>.asSequence(marker: \(type)): String = "package"
            fun use(values: Collection<Int>): String = values.asSequence(marker = \(expression))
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
        #expect(callee.fqName == ["imported", "asSequence"].map(ctx.interner.intern))
        #expect(binding.parameterMapping == [0: 0])
    }
}
