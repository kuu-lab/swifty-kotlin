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

@Suite
struct CoroutineOverloadDeclarationIdentityTests {
    @Test
    func ordinaryOverloadDoesNotAcquireSuspendOverloadsStateMachine() throws {
        let ctx = try kirContext(from: """
        package sample
        fun pick(x: Int): Int = x + 1
        suspend fun pick(x: String): String = x
        suspend fun user(): Int = pick(7)
        suspend fun userSuspend(): String = pick("valid")
        """, emit: .kirDump, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let ordinary = try #require(functions.first {
            $0.name == ctx.interner.intern("pick") && !$0.isSuspend
        })
        let pass = CoroutineLoweringPass()
        let symbols = Set(functions.filter(\.isSuspend).map(\.symbol))
        let names = Set(functions.filter(\.isSuspend).map(\.name))
        let policy = SuspendCallIdentityPolicy(
            ordinaryFunctionSymbols: Set(functions.filter { !$0.isSuspend }.map(\.symbol))
        )
        for (name, expectedTransitions) in [("user", 0), ("userSuspend", 1)] {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            let plan = pass.analyzeSuspendLoweringPlan(
                originalBody: function.body, module: module,
                suspendFunctionSymbols: symbols, suspendFunctionNames: names,
                runtimeSuspendCallNames: [], identityPolicy: policy
            )
            #expect(plan.transitionsByResumeLabel.count == expectedTransitions)
        }

        try pass.run(module: module, ctx: makeKIRContext(from: ctx))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let loweredOrdinaryCaller = try #require(module.arena.declarations.compactMap {
            declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }.first { function in
            function.body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == ordinary.symbol
            }
        })
        #expect(!loweredOrdinaryCaller.body.contains {
            if case .returnIfEqual = $0 { return true }
            return false
        })
    }

    @Test
    func ordinaryYieldNameDoesNotAcquireSuspensionPoint() throws {
        let ctx = try kirContext(from: [
            """
            package sample
            fun yield(): Int = 7
            suspend fun user(): Int = yield()
            """,
            """
            package kotlinx.coroutines
            suspend fun yield(): Unit {}
            suspend fun canonicalUser(): Unit = yield()
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let ordinary = try #require(functions.first {
            $0.name == ctx.interner.intern("yield") && !$0.isSuspend
        })
        let pass = CoroutineLoweringPass()
        let symbols = Set(functions.filter(\.isSuspend).map(\.symbol))
        let names = Set(functions.filter(\.isSuspend).map(\.name))
        let policy = SuspendCallIdentityPolicy(
            ordinaryFunctionSymbols: Set(functions.filter { !$0.isSuspend }.map(\.symbol)),
            ordinarySourceMarkerCallees: [ordinary.name]
        )
        for (name, expectedTransitions) in [("user", 0), ("canonicalUser", 1)] {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            let plan = pass.analyzeSuspendLoweringPlan(
                originalBody: function.body, module: module,
                suspendFunctionSymbols: symbols, suspendFunctionNames: names,
                runtimeSuspendCallNames: [ordinary.name], identityPolicy: policy
            )
            #expect(plan.transitionsByResumeLabel.count == expectedTransitions)
        }

        try pass.run(module: module, ctx: makeKIRContext(from: ctx))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let loweredOrdinaryCaller = try #require(module.arena.declarations.compactMap {
            declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }.first { function in
            function.body.contains { instruction in
                guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction else { return false }
                return symbol == ordinary.symbol && callee == ordinary.name && arguments.isEmpty
            }
        })
        #expect(!loweredOrdinaryCaller.body.contains {
            if case .returnIfEqual = $0 { return true }
            return false
        })
    }

    @Test
    func ordinaryDelayAndWithContextDoNotAcquireSuspensionPoints() throws {
        let ctx = try kirContext(from: [
            """
            package sample
            fun delay(x: Int): Int = x + 1
            fun withContext(x: Int): Int = x + 2
            suspend fun userDelay(): Int = delay(7)
            suspend fun userWithContext(): Int = withContext(7)
            """,
            """
            package kotlinx.coroutines
            suspend fun delay(x: Int): Int = x
            suspend fun withContext(x: Int): Int = x
            suspend fun canonicalDelay(): Int = delay(3)
            suspend fun canonicalWithContext(): Int = withContext(4)
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let pass = CoroutineLoweringPass()
        let names = Set(functions.filter(\.isSuspend).map(\.name))
        let symbols = Set(functions.filter(\.isSuspend).map(\.symbol))
        let sourceNames = Set(["delay", "withContext"].map(ctx.interner.intern))
        let ordinary = functions.filter { !$0.isSuspend && sourceNames.contains($0.name) }
        let policy = SuspendCallIdentityPolicy(
            ordinaryFunctionSymbols: Set(functions.filter { !$0.isSuspend }.map(\.symbol)),
            ordinarySourceMarkerCallees: sourceNames
        )
        for (name, expectedTransitions) in [
            ("userDelay", 0), ("userWithContext", 0), ("canonicalDelay", 1), ("canonicalWithContext", 1),
        ] {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            let plan = pass.analyzeSuspendLoweringPlan(
                originalBody: function.body, module: module,
                suspendFunctionSymbols: symbols, suspendFunctionNames: names,
                runtimeSuspendCallNames: sourceNames, identityPolicy: policy
            )
            #expect(plan.transitionsByResumeLabel.count == expectedTransitions)
        }

        try pass.run(module: module, ctx: makeKIRContext(from: ctx))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(ordinary.count == 2)
        for target in ordinary {
            let loweredCaller = try #require(module.arena.declarations.compactMap {
                declaration -> KIRFunction? in
                guard case let .function(function) = declaration else { return nil }
                return function
            }.first { function in
                function.body.contains { instruction in
                    guard case let .call(symbol, callee, args, _, _, _, _, _) = instruction else { return false }
                    return symbol == target.symbol && callee == target.name && args.count == 1
                }
            })
            #expect(!loweredCaller.body.contains {
                if case .returnIfEqual = $0 { return true }
                return false
            })
        }
    }

    @Test
    func continuationNamesReserveOnlyOriginalSnapshotAndEarlierReservations() {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner, symbols = fixture.symbols
        let prefix = [interner.intern("pkg")]
        let base = interner.intern("resume$Cont")
        let one = interner.intern("resume$Cont$1")
        let two = interner.intern("resume$Cont$2")
        let three = interner.intern("resume$Cont$3")
        _ = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "resume$Cont"])
        _ = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "resume$Cont"])
        _ = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "resume$Cont$1"],
                                 flags: [.importedLibrary])
        let cutoff = symbols.count
        _ = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "resume$Cont$2"])
        var reserved: Set<[InternedString]> = []
        let pass = CoroutineLoweringPass()
        var loaded: [SymbolID] = []
        symbols.setLazyImportedMetadataLoader { loaded.append($0) }
        defer { symbols.setLazyImportedMetadataLoader(nil) }
        let (names, reads) = symbols.collectOverloadReads {
            (0..<2).map { _ in
                pass.uniqueNestedSymbolName(
                    preferred: base, ownerFQNamePrefix: prefix, symbols: symbols,
                    originalSymbolCount: cutoff, reservedContinuationFQNames: &reserved,
                    interner: interner
                )
            }
        }
        #expect(names == [two, three])
        #expect(reserved == [prefix + [two], prefix + [three]])
        #expect(symbols.containsStoredFQName(prefix + [base], before: cutoff))
        #expect(symbols.containsStoredFQName(prefix + [one], before: cutoff))
        #expect(!symbols.containsStoredFQName(prefix + [two], before: cutoff))
        #expect(reads.symbolVersions.isEmpty)
        #expect(reads.fqNameVersions.isEmpty)
        #expect(loaded.isEmpty)
    }

    @Test(arguments: [false, true])
    func continuationFieldsKeepTypedLayoutAndSpillOrder(hasSpills: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let owner = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["pkg", "suspendOwner"])
        let name = fixture.interner.intern("suspendOwner")
        let original = KIRFunction(
            symbol: owner, name: name, params: [], returnType: fixture.types.intType,
            body: [.returnUnit], isSuspend: true, isInline: false
        )
        let first = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let second = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let third = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let slots: [KIRExprID: Int64] = hasSpills ? [third: 0, second: 1, first: 1] : [:]
        let plan = CoroutineLoweringPass.SuspendLoweringPlan(
            stateBlocks: [], transitionsByResumeLabel: [:],
            spillPlan: .init(slotByExpr: slots, exprsByTransitionSource: [:])
        )
        let originalSymbolCount = fixture.symbols.count
        var existingNames: Set<[InternedString]> = []
        let nominal = try #require(CoroutineLoweringPass().synthesizeContinuationNominalIfPossible(
            original: original, loweredName: name, plan: plan, sema: fixture.sema,
            interner: fixture.interner, originalSymbolCount: originalSymbolCount,
            reservedContinuationFQNames: &existingNames
        ))
        let symbol = try #require(fixture.symbols.symbol(nominal.typeSymbol))
        let layout = try #require(fixture.symbols.nominalLayout(for: nominal.typeSymbol))
        let names = ["$label", "$completion"] + (hasSpills ? ["$spill0", "$spill1", "$spill2"] : [])
        #expect(layout.objectHeaderWords == 2)
        #expect(layout.instanceFieldCount == names.count)
        #expect(layout.instanceSizeWords == names.count + 2)
        for (index, fieldName) in names.enumerated() {
            let id = try #require(fixture.symbols.lookup(fqName: symbol.fqName + [fixture.interner.intern(fieldName)]))
            let field = try #require(fixture.symbols.symbol(id))
            #expect(field.kind == .field)
            #expect(field.visibility == .private)
            #expect(field.flags.contains(.synthetic))
            #expect(fixture.symbols.propertyType(for: id) == (index == 0 ? fixture.types.intType : fixture.types.nullableAnyType))
            #expect(layout.fieldOffsets[id] == index + 2)
        }
        let expectedSlots: [KIRExprID: Int64] = hasSpills ? [third: 0, first: 1, second: 2] : [:]
        #expect(nominal.spillSlotByExpr == expectedSlots)
    }
}
