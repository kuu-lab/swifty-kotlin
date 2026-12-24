@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OrdinaryCallOuterTierTests {
    @Test(arguments: [true, false])
    func retryUsesFirstApplicableWildcardOrDefaultTier(wildcardAcceptsString: Bool) throws {
        let wildcardType = wildcardAcceptsString ? "String" : "Char"
        let ctx = try semaContext(from: [
            "package foreign; fun select(value: Boolean): String = \"explicit\"",
            "package nearby; fun select(value: \(wildcardType), mark: String = \"star\"): String = mark",
            "package kotlin.collections; fun select(value: String): String = \"default\"",
            """
            package witness
            import foreign.select
            import nearby.*
            private fun select(value: Int): String = "package"
            fun use(): String = select("value")
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(callee), name == ctx.interner.intern("select")
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        let expected = wildcardAcceptsString ? ["nearby", "select"] : ["kotlin", "collections", "select"]
        #expect(symbol.fqName == expected.map(ctx.interner.intern))
    }

    @Test
    func wildcardTierAmbiguityIsNotHiddenByShorterDefaultImport() throws {
        _ = try semaContext(from: [
            "package foreign; fun select(value: Boolean): String = \"explicit\"",
            "package first; fun select(value: String, mark: String = \"first\"): String = mark",
            "package second; fun select(value: String, mark: String = \"second\"): String = mark",
            "package kotlin.collections; fun select(value: String): String = \"default\"",
            """
            package witness
            import foreign.select
            import first.*
            import second.*
            private fun select(value: Int): String = "package"
            fun use(): String = select("value")
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
    @Test
    func retryKeepsImportedObjectDispatchEvidence() throws {
        let ctx = try semaContext(from: [
            """
            package foreign
            object Tools {
                fun pick(value: String, mark: String = "object"): String = mark
            }
            """,
            """
            package witness
            import foreign.Tools.pick
            private fun pick(value: String): String = "package"
            fun test(): String {
                fun pick(value: Boolean): String = "local"
                return pick("x")
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(callee), name == ctx.interner.intern("pick")
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(symbol.fqName == ["foreign", "Tools", "pick"].map(ctx.interner.intern))
        let dispatch = try #require(binding.dispatchReceiverSymbol)
        #expect(sema.symbols.symbol(dispatch)?.fqName == ["foreign", "Tools"].map(ctx.interner.intern))
    }
}
