@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct MemberArgumentBindingContractTests {
    @Test func nameConditionalAndNestedArgumentsRetainSelectedMemberBinding() throws {
        let ctx = try semaContext(from: """
        class Box { fun take(value: String): String = value }
        fun <T> identity(value: T): T = value
        fun direct(box: Box, value: String): String = box.take(value)
        fun conditional(box: Box, flag: Boolean, value: String): String =
            box.take(if (flag) value else "fallback")
        fun nested(box: Box, value: String): String = box.take(identity(value))
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return ctx.interner.resolve(name) == "take"
        }
        #expect(calls.count == 3)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(chosen.fqName.map(ctx.interner.resolve) == ["Box", "take"])
            #expect(binding.parameterMapping == [0: 0])
            guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(call) else {
                Issue.record("Expected member call")
                continue
            }
            let arg = try #require(args.first)
            #expect(sema.bindings.exprType(for: arg.expr) == sema.types.stringType)
        }
    }
}
