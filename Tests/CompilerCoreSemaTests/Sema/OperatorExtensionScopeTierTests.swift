@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OperatorExtensionScopeTierTests {
    @Test
    func operatorExtensionsUseTheFirstApplicableLexicalTier() throws {
        let ctx = try semaContext(from: [
            """
            package foreign
            import witness.Box
            operator fun Box.plus(value: Int): String = "import"
            operator fun Box.minus(value: String): String = "inapplicable"
            """,
            """
            package witness
            import foreign.plus
            import foreign.minus
            class Box
            private operator fun Box.plus(value: Int): String = "package"
            private operator fun Box.minus(value: Int): String = "package-minus"
            fun imported(box: Box): String = box + 1
            fun packageFallback(box: Box): String = box - 2
            fun nested(box: Box): String {
                operator fun Box.plus(value: Int): String = "local"
                return box + 3
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let operators = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .binary(op, _, _, range) = expression,
                  op == .add || op == .subtract,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(operators.count == 3)
        guard operators.count == 3 else { return }
        let selected = try operators.map {
            let binding = try #require(sema.bindings.callBinding(for: $0))
            return try #require(sema.symbols.symbol(binding.chosenCallee))
        }
        #expect(selected[0].fqName == ["foreign", "plus"].map(ctx.interner.intern))
        #expect(selected[1].fqName == ["witness", "minus"].map(ctx.interner.intern))
        #expect(selected[2].flags.contains(.localFunction))
    }
}
