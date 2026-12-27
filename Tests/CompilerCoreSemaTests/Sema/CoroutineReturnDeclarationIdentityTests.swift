@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineReturnDeclarationIdentityTests {
    @Test
    func sameNamedOrdinaryFunctionsRetainDeclaredReturnType() throws {
        let ctx = try semaContext(from: """
        package sample
        fun coroutineScope(block: () -> Int): String = "context"
        fun supervisorScope(block: () -> Int): String = "supervisor"
        fun selectedContext(): String = coroutineScope { 1 }
        fun selectedSupervisor(): String = supervisorScope { 2 }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = Set(["coroutineScope", "supervisorScope"].map(ctx.interner.intern))
        var checked = 0
        for i in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(i))
            guard case let .call(callee, _, args, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  names.contains(name), args.count == 1
            else { continue }
            let chosen = try #require(sema.bindings.callBindings[id]?.chosenCallee)
            #expect(sema.symbols.symbol(chosen)?.fqName == [ctx.interner.intern("sample"), name])
            #expect(sema.bindings.exprTypes[id] == sema.types.stringType)
            checked += 1
        }
        #expect(checked == 2)
    }
}
