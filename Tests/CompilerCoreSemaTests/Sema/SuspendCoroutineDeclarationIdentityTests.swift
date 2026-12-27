@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SuspendCoroutineDeclarationIdentityTests {
    @Test
    func lexicalDeclarationsRetainTheirOwnCallAndLambdaTypes() throws {
        let ctx = try semaContext(from: """
        package sample
        fun suspendCoroutine(block: (Int) -> Int): Int = block(7)
        fun user(): Int = suspendCoroutine { x -> x + 1 }
        fun shadow(suspendCoroutine: (Int) -> Int): Int = suspendCoroutine(7)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("suspendCoroutine")
        var functions = 0
        var values = 0
        for i in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(i))
            guard case let .call(callee, _, args, _) = ast.arena.expr(id),
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  calleeName == name, args.count == 1
            else { continue }
            if case .lambdaLiteral = ast.arena.expr(args[0].expr) {
                let selected = try #require(sema.bindings.callBindings[id]?.chosenCallee)
                #expect(sema.symbols.symbol(selected)?.fqName == [ctx.interner.intern("sample"), name])
                let lambdaType = try #require(sema.bindings.exprTypes[args[0].expr])
                guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
                    Issue.record("Expected ordinary lambda type")
                    continue
                }
                #expect(function.params == [sema.types.intType])
                #expect(function.returnType == sema.types.intType)
                functions += 1
            } else {
                guard case .localValue = sema.bindings.callableTarget(for: id) else {
                    Issue.record("Expected lexical function-valued parameter")
                    continue
                }
                values += 1
            }
        }
        #expect(functions == 1)
        #expect(values == 1)
    }
}
