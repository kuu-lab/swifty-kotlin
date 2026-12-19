#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FunctionValueSamLeanTests {

    @Test func semaKeepsExistingSamAndSpreadArgumentsUnconverted() throws {
        let ctx = try semaContext(from: """
        fun interface Action : () -> Int
        fun take(vararg actions: Action) {}
        fun call(others: Array<Action>) {
            val action = object : Action {
                override fun invoke(): Int = 42
            }
            take(action, *others)
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let id = try #require(nameRefCallExprID(named: "take", in: ast, interner: ctx.interner))
        _ = try #require(sema.bindings.callBinding(for: id))
        guard case let .call(_, _, arguments, _) = ast.arena.expr(id) else {
            Issue.record("Expected a resolved ordinary call")
            return
        }
        #expect(arguments.map(\.isSpread) == [false, true])
        for argument in arguments {
            #expect(!sema.bindings.isSamConversion(argument.expr))
            #expect(sema.bindings.samInterfaceType(for: argument.expr) == nil)
        }
    }

    @Test func semaBindsLambdaToSubstitutedSamAndPreservesItsFunctionShape() throws {
        let ctx = try semaContext(from: """
        fun interface Action<T> { fun run(value: T): T }
        fun <T> take(action: Action<T>, value: T): T = action.run(value)
        fun call(): Int = take({ it }, 4)
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let id = try #require(nameRefCallExprID(named: "take", in: ast, interner: ctx.interner))
        guard case let .call(_, _, arguments, _) = ast.arena.expr(id) else {
            Issue.record("Expected a resolved ordinary call")
            return
        }
        let lambda = try #require(arguments.first?.expr)
        #expect(sema.bindings.isSamConversion(lambda))
        let interfaceType = try #require(sema.bindings.samInterfaceType(for: lambda))
        #expect(sema.bindings.exprType(for: lambda) == interfaceType)
        let underlying = try #require(sema.bindings.samUnderlyingFunctionType(for: lambda))
        guard case let .classType(interface) = sema.types.kind(of: interfaceType),
              case let .functionType(function) = sema.types.kind(of: underlying)
        else {
            Issue.record("Expected a nominal SAM type and a function type")
            return
        }
        #expect(interface.args == [.invariant(sema.types.intType)])
        #expect(function.params == [sema.types.intType])
        #expect(function.returnType == sema.types.intType)
    }
}
#endif
