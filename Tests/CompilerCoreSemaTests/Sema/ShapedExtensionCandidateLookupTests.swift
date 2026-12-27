@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct ShapedExtensionCandidateLookupTests {
    @Test func namedAndInfixCallsRetainTheirOwnSelectedOverloads() throws {
        let ctx = try semaContext(from: """
        class Box
        infix fun Box.pick(value: Int): Int = value
        fun Box.pick(value: String): String = value
        fun select(box: Box) {
            val named: String = box.pick(value = "named")
            val infixResult: Int = box pick 7
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return ctx.interner.resolve(name) == "pick"
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let isInfix = ast.arena.isInfixCall(call)
            #expect(selected.fqName.map(ctx.interner.resolve) == ["pick"])
            #expect(selected.flags.contains(.infixFunction) == isInfix)
            #expect(signature.parameterTypes == [isInfix ? sema.types.intType : sema.types.stringType])
            #expect(binding.parameterMapping == [0: 0])
        }
    }
}
