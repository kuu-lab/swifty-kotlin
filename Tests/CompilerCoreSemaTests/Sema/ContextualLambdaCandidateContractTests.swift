@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ContextualLambdaCandidateContractTests {
    @Test
    func singleResultContextAndOverloadedAnnotationBindTheirExpectedInputs() throws {
        let ctx = try semaContext(from: """
        fun <T> transform(f: (T) -> T): T = "value" as T
        fun <T> consume(value: T): T = value
        fun single(): String = consume<String>(transform { it })
        fun choose(f: (Int) -> Int): Int = f(1)
        fun choose(f: (String) -> String, extra: Boolean = true): String = f("value")
        fun multiple(): String = choose(f = { x: String -> x })
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let transform = try #require(nameRefCallExprID(named: "transform", in: ast, interner: ctx.interner))
        let choose = try #require(nameRefCallExprID(named: "choose", in: ast, interner: ctx.interner))
        let singleBinding = try #require(sema.bindings.callBinding(for: transform))
        #expect(singleBinding.chosenCallee == ctx.symbol("transform"))
        #expect(singleBinding.substitutedTypeArguments == [sema.types.stringType])
        #expect(singleBinding.parameterMapping == [0: 0])
        #expect(sema.bindings.exprType(for: transform) == sema.types.stringType)

        let multipleBinding = try #require(sema.bindings.callBinding(for: choose))
        let signature = try #require(sema.symbols.functionSignature(for: multipleBinding.chosenCallee))
        #expect(signature.parameterTypes.count == 2)
        #expect(signature.returnType == sema.types.stringType)
        #expect(multipleBinding.parameterMapping == [0: 0])
        #expect(sema.bindings.exprType(for: choose) == sema.types.stringType)

        for call in [transform, choose] {
            guard case let .call(_, _, args, _) = ast.arena.expr(call) else {
                Issue.record("Expected a call with lambda argument")
                continue
            }
            let lambda = try #require(args.first?.expr)
            let type = try #require(sema.bindings.exprType(for: lambda))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("Expected inferred lambda function type")
                continue
            }
            #expect(function.params == [sema.types.stringType])
            #expect(function.returnType == sema.types.stringType)
        }
    }
}
