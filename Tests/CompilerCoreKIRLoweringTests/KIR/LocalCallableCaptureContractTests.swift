@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct LambdaCaptureEligibilityTests {
    @Test
    func receiverLambdaCapturesOnlyTheEnclosingParameter() throws {
        let context = try kirContext(from: """
            fun make(base: Int): Int.(Int) -> Int =
                { increment -> base + this + increment }
            """, includeStdlib: false)
        let module = try #require(context.kir)
        let make = try findKIRFunction(named: "make", in: module, interner: context.interner)
        let lambda = try #require(try findKIRLambdaFunctions(in: context).first)
        let captureArguments = try #require(module.arena.lambdaCaptureArgsBySymbol[lambda.symbol])
        let base = try #require(make.params.first)

        #expect(captureArguments.map { module.arena.expr($0) } == [.symbolRef(base.symbol)])
        #expect(lambda.params.count == 3)
    }
}

@Suite
struct LocalFunctionCaptureExpansionTests {

    @Test
    func recursiveCallInsideStoredLambdaReceivesLocalFunctionCapture() throws {
        let context = try kirContext(from: """
        fun host(seed: Int): Int {
            fun descend(n: Int): Int {
                if (n == 0) return seed
                val again: (Int) -> Int = { next -> descend(next) }
                return again(n - 1)
            }
            return descend(2)
        }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let lambda = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  context.interner.resolve(function.name).hasPrefix("kk_lambda_")
            else { return nil }
            return function
        }.first)
        let recursiveCallArguments = try #require(lambda.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  context.interner.resolve(callee) == "descend"
            else { return nil }
            return arguments
        }.first)
        #expect(recursiveCallArguments.count == 2)
        #expect(module.arena.lambdaCaptureArgsBySymbol[lambda.symbol]?.count == 2)
    }
}
