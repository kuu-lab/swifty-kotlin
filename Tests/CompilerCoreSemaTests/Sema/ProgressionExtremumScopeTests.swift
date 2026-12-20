@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct ProgressionExtremumScopeTests {
    @Test func scopedExtensionDoesNotChangePropertyOrPredicateResolution() throws {
        let ctx = try semaContext(from: """
        fun ULongProgression.first(): String = "custom"
        fun use(p: ULongProgression): String = p.first()
        fun property(p: ULongProgression): ULong = p.first
        fun predicate(p: ULongProgression): ULong = p.first { it > 0UL }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("first")
        let sameScope = try #require(sema.symbols.lookup(fqName: [name]))
        var matchingExpressions = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, callee, _, args, range) = expression,
                  callee == name,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            matchingExpressions += 1
            let id = ExprID(rawValue: Int32(index))
            if !ast.arena.isExplicitCall(id) {
                #expect(sema.bindings.exprType(for: id) == sema.types.ulongType)
                #expect(sema.bindings.callBinding(for: id)?.chosenCallee != sameScope)
            } else if args.isEmpty {
                #expect(sema.bindings.callBinding(for: id)?.chosenCallee == sameScope)
            } else {
                let predicate = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
                #expect(predicate != sameScope)
                #expect(sema.bindings.exprType(for: id) == sema.types.ulongType)
            }
        }
        #expect(matchingExpressions == 3)
    }
}
