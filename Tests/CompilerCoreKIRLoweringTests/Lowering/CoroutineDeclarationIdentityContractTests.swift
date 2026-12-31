@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineContextDeclarationIdentityTests {
    @Test
    func selectedOrdinaryMembersNamedWithContextKeepTheirReceiverAndCallback() throws {
        let ctx = try kirContext(from: """
        package sample
        class Owner {
            fun withContext(callback: suspend () -> Int): Int = 123
        }
        fun ordinaryWithContext(owner: Owner): Int {
            val callback: suspend () -> Int = { 7 }
            return owner.withContext(callback)
        }
        class ExtensionOwner
        fun ExtensionOwner.withContext(callback: suspend () -> Int): Int = 456
        fun ordinaryWithContextExtension(owner: ExtensionOwner): Int {
            val callback: suspend () -> Int = { 7 }
            return owner.withContext(callback)
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)

        func checkSelectedCalls() throws {
            for (caller, fqName) in [
                ("ordinaryWithContext", ["sample", "Owner", "withContext"]),
                ("ordinaryWithContextExtension", ["sample", "withContext"]),
            ] {
                let selected = try #require(sema.symbols.lookup(fqName: fqName.map(ctx.interner.intern)))
                let function = try findKIRFunction(named: caller, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                    return symbol == selected && args.count == 2
                })
            }
        }

        try checkSelectedCalls()
        try CoroutineLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSelectedCalls()
    }
}

@Suite
struct CoroutineCreateIntrinsicIdentityTests {
    @Test
    func ordinaryCreateCoroutineOverloadsKeepTheirSelectedCall() throws {
        let ctx = try kirContext(from: """
        package sample
        fun createCoroutineUnintercepted(block: suspend () -> Int, marker: Int): Int = marker + 100
        fun createCoroutineUnintercepted(block: suspend () -> Int, first: Int, second: Int): Int =
            first + second + 200
        fun ordinaryTwo(): Int {
            val block: suspend () -> Int = { 7 }
            return createCoroutineUnintercepted(block, 3)
        }
        fun ordinaryThree(): Int {
            val block: suspend () -> Int = { 7 }
            return createCoroutineUnintercepted(block, 4, 5)
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let selectedSymbols = Set(sema.symbols.lookupAll(
            fqName: ["sample", "createCoroutineUnintercepted"].map(ctx.interner.intern)
        ))
        #expect(selectedSymbols.count == 2)

        func calls(in caller: String, withArity arity: Int) throws -> [SymbolID] {
            let function = try findKIRFunction(named: caller, in: module, interner: ctx.interner)
            return function.body.compactMap { instruction in
                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction,
                      let symbol, selectedSymbols.contains(symbol), args.count == arity
                else { return nil }
                return symbol
            }
        }

        let callers = [("ordinaryTwo", 2), ("ordinaryThree", 3)]
        let before = try callers.map { try calls(in: $0.0, withArity: $0.1) }
        #expect(before.allSatisfy { $0.count == 1 })
        #expect(Set(before.flatMap { $0 }).count == 2)
        try CoroutineLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(try callers.map { try calls(in: $0.0, withArity: $0.1) } == before)
    }
}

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

@Suite
struct CoroutinePlannerMarkerIdentityTests {
    @Test
    func resumeDecisionPreservesAllSixInputFlags() throws {
        for flags in 0 ..< 64 {
            let input = LeanCoroutineResumePlanner.Input(
                isFirstBlock: flags & 1 != 0, hasTransition: flags & 2 != 0,
                hasThrownResultSlot: flags & 4 != 0, isMutexAcquisition: flags & 8 != 0,
                hasOverrideSlot: flags & 16 != 0, hasPlanSlot: flags & 32 != 0
            )
            let decision = try #require(LeanCoroutineResumePlanner.decision(input))
            #expect(decision.needsDispatcherEntry == (input.isFirstBlock || input.hasTransition))
            #expect(decision.exceptionRoute == (input.hasThrownResultSlot ? .copyIntoThrownSlot : .exitContinuationAndRethrow))
            #expect(decision.skipCancellationCheck == input.isMutexAcquisition)
            #expect(decision.slotSource == (input.hasOverrideSlot ? .override : (input.hasPlanSlot ? .plan : .none)))
        }
    }

    @Test
    func ordinaryDeclarationInSuspendBodyDoesNotCreateSuspensionPoint() throws {
        let ctx = try kirContext(from: """
        package sample
        fun suspendCoroutineUninterceptedOrReturn(x: Int): Int = x + 1
        suspend fun user(): Int = suspendCoroutineUninterceptedOrReturn(7)
        """, emit: .kirDump, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let target = try findKIRFunction(named: "suspendCoroutineUninterceptedOrReturn",
                                         in: module, interner: ctx.interner)
        let original = try findKIRFunction(named: "user", in: module, interner: ctx.interner)
        #expect(!target.isSuspend)
        #expect(original.isSuspend)
        let sourceCall = try #require(original.body.first {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == target.symbol
        })
        guard case let .call(_, _, sourceArguments, _, _, _, _, _) = sourceCall else {
            Issue.record("Expected original selected call")
            return
        }
        let pass = CoroutineLoweringPass()
        try pass.run(module: module, ctx: makeKIRContext(from: ctx))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let retainedCalls = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }.flatMap(\.body).compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction,
                  symbol == target.symbol, callee == target.name else { return nil }
            return arguments
        }
        #expect(retainedCalls == [sourceArguments])
    }
}

@Suite
struct CoroutineYieldDeclarationIdentityTests {
    @Test
    func sameNamedUserSuspendFunctionRetainsOrdinaryCall() throws {
        let ctx = try kirContext(from: """
        package sample
        suspend fun yield(): Int = 7
        suspend fun user(): Int = yield()
        """, emit: .kirDump, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let target = try findKIRFunction(named: "yield", in: module, interner: ctx.interner)
        let original = try findKIRFunction(named: "user", in: module, interner: ctx.interner)
        let sourceCall = try #require(original.body.first {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == target.symbol
        })
        guard case let .call(_, _, sourceArguments, _, _, _, _, _) = sourceCall else {
            Issue.record("Expected original selected call")
            return
        }
        #expect(sourceArguments.isEmpty)
        let pass = CoroutineLoweringPass()
        let symbols = Set([original.symbol, target.symbol])
        let names = Set([original.name, target.name])
        let runtimeNames = Set([target.name, ctx.interner.intern("kk_coroutine_yield")])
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
