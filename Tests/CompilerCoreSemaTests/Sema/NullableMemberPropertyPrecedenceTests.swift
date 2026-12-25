@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NullableMemberPropertyPrecedenceTests {
    @Test
    func nullableExtensionCanWinOverInapplicableMemberProperty() throws {
        let ctx = makeContextFromSource("""
        class Box(val mark: Int)
        val Box?.mark: String get() = "extension"
        fun direct(b: Box?): String = b.mark
        fun safe(b: Box?): Int? = b?.mark
        fun member(b: Box): Int = b.mark
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ids = propertyReads(named: "mark", ast: ast, interner: ctx.interner)
        #expect(ids.count == 3)
        let direct = try #require(ids.first)
        let binding = try #require(sema.bindings.extensionPropertyGetterCalls[direct])
        let accessor = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(sema.symbols.functionSignature(for: accessor.id)?.returnType == sema.types.stringType)
        #expect(sema.bindings.exprType(for: direct) == sema.types.stringType)
        let safe = try #require(ids.dropFirst().first)
        let member = try #require(ids.last)
        #expect(sema.bindings.extensionPropertyGetterCalls[safe] == nil)
        #expect(sema.bindings.extensionPropertyGetterCalls[member] == nil)
        #expect(sema.bindings.exprType(for: safe) == sema.types.makeNullable(sema.types.intType))
        #expect(sema.bindings.exprType(for: member) == sema.types.intType)
    }

    @Test(arguments: [false, true])
    func nonNullOrUnimportedExtensionCannotMakeMemberAccessSafe(unimported: Bool) throws {
        let sources = unimported ? [
            """
            package hidden
            class Box(val mark: Int)
            val Box?.mark: String get() = "extension"
            """,
            """
            package client
            import hidden.Box
            fun bad(b: Box?): String = b.mark
            """,
        ] : [
            """
            class Box(val mark: Int)
            val Box.mark: String get() = "extension"
            fun bad(b: Box?): String = b.mark
            """,
        ]
        let ctx = makeContextFromSources(sources, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let id = try #require(propertyReads(named: "mark", ast: ast, interner: ctx.interner).first)
        #expect(sema.bindings.extensionPropertyGetterCalls[id] == nil)
        #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
    }

    private func propertyReads(named name: String, ast: ASTModule, interner: StringInterner) -> [ExprID] {
        let callee = interner.intern(name)
        return ast.arena.exprs.enumerated().compactMap { index, expr in
            switch expr {
            case let .memberCall(_, member, _, _, _), let .safeMemberCall(_, member, _, _, _):
                let id = ExprID(rawValue: Int32(index))
                return member == callee && !ast.arena.isExplicitCall(id) ? id : nil
            default:
                return nil
            }
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
    }
}
