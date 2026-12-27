@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct LambdaSuspendDeclarationIdentityTests {
    @Test
    func sameNamedOrdinaryCallDoesNotTurnLambdaIntoSuspendFunction() throws {
        let ctx = try kirContext(from: """
        package sample
        fun suspendCoroutineUninterceptedOrReturn(x: Int): Int = x + 1
        fun regularSuspendSpelled(): () -> Int = { suspendCoroutineUninterceptedOrReturn(7) }
        """, emit: .kirDump, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let source = try #require(functions.first {
            $0.name == ctx.interner.intern("suspendCoroutineUninterceptedOrReturn")
        })
        let lambda = try #require(functions.first { function in
            function.body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == source.symbol
            }
        })
        #expect(!lambda.isSuspend)
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let lowered = try #require(module.arena.function(for: lambda.symbol))
        #expect(!lowered.isSuspend)
        #expect(lowered.body.contains { instruction in
            guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
            return symbol == source.symbol && args.count == 1
        })
    }
}
