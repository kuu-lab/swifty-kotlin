@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ImplicitExtensionImportTierTests {
    @Test(arguments: [true, false])
    func implicitExtensionUsesFirstApplicableImportTier(importProvidesDefault: Bool) throws {
        let defaultValue = importProvidesDefault ? " = \"import\"" : ""
        let ctx = try semaContext(from: [
            """
            package foreign
            import witness.Box
            fun Box.pick(marker: String\(defaultValue)): String = marker
            """,
            """
            package witness
            import foreign.pick
            class Box
            private fun Box.pick(): String = "package"
            fun Box.implicit(): String = pick()
            fun Box.nested(): String {
                fun Box.pick(marker: String = "local", extra: Int = 0): String = marker
                return pick()
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("pick")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(candidate, _) = ast.arena.expr(callee), candidate == name
            else { return nil }
            let id = ExprID(rawValue: Int32(index))
            return isUserSourceExpr(id, in: ctx) ? id : nil
        }
        #expect(calls.count == 2)
        guard calls.count == 2 else { return }
        let binding = try #require(sema.bindings.callBinding(for: calls[0]))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        let expected = importProvidesDefault ? ["foreign", "pick"] : ["witness", "pick"]
        #expect(symbol.fqName == expected.map(ctx.interner.intern))
        let nested = try #require(sema.bindings.callBinding(for: calls[1]))
        #expect(sema.symbols.symbol(nested.chosenCallee)?.flags.contains(.localFunction) == true)
    }
}
