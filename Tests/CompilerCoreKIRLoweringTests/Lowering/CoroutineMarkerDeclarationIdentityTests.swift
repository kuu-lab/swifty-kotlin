@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineMarkerDeclarationIdentityTests {
    @Test
    func ordinarySuspendDeclarationRetainsItsOwnCallShape() throws {
        let ctx = try kirContext(from: """
        package sample
        suspend fun suspendCoroutineUninterceptedOrReturn(x: Int): Int = x + 1
        suspend fun user(): Int = suspendCoroutineUninterceptedOrReturn(7)
        """, emit: .kirDump, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let target = try findKIRFunction(named: "suspendCoroutineUninterceptedOrReturn",
                                         in: module, interner: ctx.interner)
        let original = try findKIRFunction(named: "user", in: module, interner: ctx.interner)
        let sourceCall = try #require(original.body.first {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == target.symbol
        })
        guard case let .call(_, _, sourceArguments, _, _, _, _, _) = sourceCall else {
            Issue.record("Expected original selected call")
            return
        }
        #expect(sourceArguments.count == 1)

        let pass = CoroutineLoweringPass()
        let symbols = Set([original.symbol, target.symbol])
        let names = Set([original.name, target.name])
        let marker = ctx.interner.intern("<suspendCoroutineUninterceptedOrReturn>")
        let runtimeNames = Set([target.name, marker])
        let plan = pass.analyzeSuspendLoweringPlan(
            originalBody: original.body, module: module,
            suspendFunctionSymbols: symbols, suspendFunctionNames: names,
            runtimeSuspendCallNames: runtimeNames
        )
        let smTypes = StateMachineTypeContext(
            continuationType: sema.types.nullableAnyType, anyType: sema.types.nullableAnyType,
            intType: sema.types.intType, longType: sema.types.longType, unitType: sema.types.unitType
        )
        let emitted = pass.lowerSuspendBodyToStateMachineSkeleton(
            originalBody: original.body, originalLocations: original.instructionLocations,
            continuationParameterSymbol: SymbolID(rawValue: -971), loweredSymbol: SymbolID(rawValue: -972),
            module: module, interner: ctx.interner, externalLinkName: { sema.symbols.externalLinkName(for: $0) },
            suspendFunctionSymbols: symbols, suspendFunctionNames: names, runtimeSuspendCallNames: runtimeNames,
            runtimeDelayCallee: ctx.interner.intern("kk_kxmini_delay"),
            runtimeYieldCallee: ctx.interner.intern("kk_coroutine_yield"), sourceYieldCallee: ctx.interner.intern("yield"),
            suspendPlan: plan, spillSlotByExpr: [:], smTypes: smTypes,
            suspendReturnType: original.returnType, sema: sema, nominalDispatchCache: nil
        )
        let calls = emitted.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction,
                  symbol == target.symbol, callee == target.name else { return nil }
            return arguments
        }
        #expect(calls == [sourceArguments])
    }
}
