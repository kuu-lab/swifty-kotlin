@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeFunctionScopeTests {
    private static let range = "package kotlin.ranges; class IntRange"
    private static let extensionSource = """
    package other

    fun IntRange.take(n: Int): String = "user"
    """

    @Test
    func doesNotSelectUnimportedRangeFunction() throws {
        let ctx = try semaContext(from: [Self.range, Self.extensionSource, """
        fun check(range: IntRange): String = range.take(1)
        """], expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member function 'take'.", count: 1)])
        let sema = try #require(ctx.sema)
        let extensionSymbol = try #require(sema.symbols.lookup(fqName: ["other", "take"].map(ctx.interner.intern)))
        #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == extensionSymbol })
        let ast = try #require(ctx.ast)
        let call = try #require(firstExprID(in: ast) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return name == ctx.interner.intern("take")
        })
        let diagnostic = try #require(ctx.errorDiagnostics.first)
        #expect(diagnostic.primaryRange == ast.arena.exprRange(call))
        #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
        #expect(sema.bindings.callBinding(for: call) == nil)
    }

    @Test
    func selectsExplicitlyImportedRangeFunction() throws {
        let ctx = try semaContext(from: [Self.range, Self.extensionSource, """
        import other.take
        fun check(range: IntRange): String = range.take(1)
        """])
        let sema = try #require(ctx.sema)
        let extensionSymbol = try #require(sema.symbols.lookup(fqName: ["other", "take"].map(ctx.interner.intern)))
        #expect(sema.symbols.functionSignature(for: extensionSymbol)?.returnType == sema.types.stringType)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == extensionSymbol })
    }
}

@Suite
struct RangeFoldOverloadResolutionTests {
    @Test
    func bindsOutOfOrderNamedFoldByDeclaredSlots() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.fold(initial: String, operation: (String, Int) -> String): String = initial
            """,
            """
            fun foldRange(range: IntRange): String =
                range.fold(operation = { acc: String, item: Int -> acc }, initial = "start")
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let fold = ctx.interner.intern("fold")
        let call = try #require(ast.arena.exprs.indices.first {
            if case let .memberCall(_, name, _, _, _) = ast.arena.exprs[$0] { return name == fold }
            return false
        })
        let id = ExprID(rawValue: Int32(call))
        let binding = try #require(sema.bindings.callBinding(for: id))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(binding.parameterMapping == [0: 1, 1: 0])
        #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
    }
}
