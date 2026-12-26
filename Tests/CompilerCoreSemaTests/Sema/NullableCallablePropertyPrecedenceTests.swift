@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NullableCallablePropertyPrecedenceTests {
    @Test
    func directNullableCallableMemberWithoutExtensionIsRejected() throws {
        let ctx = makeContextFromSource("""
        class Box(val f: () -> Int)
        fun bad(b: Box?): Int = b.f()
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let id = try #require(calls(ast: ast, interner: ctx.interner).first)
        #expect(sema.bindings.callableValueCalls[id] == nil)
    }

    @Test
    func applicableNullableExtensionCallablePropertyWinsOverUnsafeMember() throws {
        let ctx = try semaContext(from: """
        class Box(val f: () -> Int)
        val Box?.f: () -> String get() = { "extension" }
        fun direct(b: Box?): String = b.f()
        fun safe(b: Box?): Int? = b?.f()
        fun member(b: Box): Int = b.f()
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = calls(ast: ast, interner: ctx.interner)
        #expect(ids.count == 3)
        let direct = try #require(ids.first)
        let property = try #require(sema.bindings.identifierSymbol(for: direct))
        #expect(sema.symbols.extensionPropertyReceiverType(for: property) != nil)
        #expect(sema.bindings.exprType(for: direct) == sema.types.stringType)
        let safe = try #require(ids.dropFirst().first)
        let member = try #require(ids.last)
        #expect(sema.bindings.exprType(for: safe) == sema.types.makeNullable(sema.types.intType))
        #expect(sema.bindings.exprType(for: member) == sema.types.intType)
    }

    @Test
    func nullableTypeParameterBoundCannotInvokeNonnullMemberProperty() throws {
        let ctx = makeContextFromSource("""
        open class Box(val f: () -> Int)
        fun <T: Box?> bad(b: T): Int = b.f()
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let id = try #require(calls(ast: ast, interner: ctx.interner).first)
        #expect(sema.bindings.callableValueCalls[id] == nil)
    }

    @Test
    func nullableBoundSelectsExtensionButSafeAndNonNullBoundsKeepMember() throws {
        let ctx = try semaContext(from: """
        open class Box(val f: () -> Int)
        val Box?.f: () -> String get() = { "extension" }
        fun <T: Box?> direct(b: T): String = b.f()
        fun <T: Box?> safe(b: T): Int? = b?.f()
        fun <T: Box> member(b: T): Int = b.f()
        fun <T: Box?> checked(b: T): Int = if (b == null) 0 else b.f()
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = calls(ast: ast, interner: ctx.interner)
        #expect(ids.count == 4)
        let direct = try #require(ids.first)
        let property = try #require(sema.bindings.identifierSymbol(for: direct))
        #expect(sema.symbols.extensionPropertyReceiverType(for: property) != nil)
        #expect(sema.bindings.exprType(for: direct) == sema.types.stringType)
        let safe = try #require(ids.dropFirst().first)
        #expect(sema.bindings.exprType(for: safe) == sema.types.makeNullable(sema.types.intType))
        for id in ids.dropFirst(2) {
            #expect(sema.bindings.exprType(for: id) == sema.types.intType)
        }
    }

    private func calls(ast: ASTModule, interner: StringInterner) -> [ExprID] {
        ast.arena.exprs.enumerated().compactMap { index, expr in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                let id = ExprID(rawValue: Int32(index))
                return interner.resolve(name) == "f" && ast.arena.isExplicitCall(id) ? id : nil
            default:
                return nil
            }
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
    }
}
