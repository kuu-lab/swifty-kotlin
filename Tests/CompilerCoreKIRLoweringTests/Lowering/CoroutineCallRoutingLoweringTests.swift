import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

/// Source-backed `async(start = CoroutineStart.X)` must pass X to the async
/// bridge, whose Deferred handle carries the block's result.
@Suite
struct AsyncStartModeLoweringTests {
    /// Scan the whole module: the builder lives in the lowered runBlocking
    /// lambda, and its receiver requires the continuation-aware scope bridge.
    private func launcherStartModes(startMode: String) throws -> [Int64] {
        let source = """
        import kotlinx.coroutines.*

        fun main() = runBlocking {
            val deferred = async(start = CoroutineStart.\(startMode)) {
                println("body")
                7
            }
            println(deferred.await())
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        try LoweringPhase().run(ctx)

        #expect(
            !ctx.diagnostics.hasError,
            """
            Expected no errors for CoroutineStart.\(startMode), \
            got: \(ctx.diagnostics.diagnostics.map { "\($0.code): \($0.message)" })
            """
        )

        let sema = try #require(ctx.sema)
        let asyncFQName = ["kotlinx", "coroutines", "async"].map(ctx.interner.intern)
        let owners = sema.symbols.lookupAll(fqName: asyncFQName).filter {
            sema.symbols.symbol($0)?.kind == .function
        }
        let owner = try #require(owners.count == 1 ? owners.first : nil)
        #expect(sema.symbols.isSourceBackedSymbol(owner))
        let signature = try #require(sema.symbols.functionSignature(for: owner))
        #expect(signature.receiverType != nil)
        #expect(signature.valueParameterHasDefaultValues == [true, true, false])
        let module = try #require(ctx.kir)
        return try LoweringTestRuntime.coroutineStartModes(
            for: "coroutine_scope_async_with_cont",
            legacyOperationPrefix: "kxmini_async", allowedLegacyOperations: ["kxmini_async_await"],
            in: module, interner: ctx.interner
        )
    }

    @Test(arguments: [
        ("DEFAULT", Int64(0)),
        ("ATOMIC", Int64(2)),
        ("LAZY", Int64(1)),
        ("UNDISPATCHED", Int64(3)),
    ])
    func testStartModeSelectsItsRuntimeLauncher(startMode: String, expected: Int64) throws {
        let modes = try launcherStartModes(startMode: startMode)
        #expect(
            modes == [expected],
            "CoroutineStart.\(startMode) must reach exactly one async builder with start \(expected); got: \(modes)"
        )
    }

    /// The capture-bearing shape must preserve the mode on the same
    /// continuation-aware bridge as the receiver-only shape.
    @Test(arguments: [
        ("DEFAULT", Int64(0)),
        ("ATOMIC", Int64(2)),
        ("LAZY", Int64(1)),
        ("UNDISPATCHED", Int64(3)),
    ])
    func testCapturingBlockSelectsWithContVariant(startMode: String, expected: Int64) throws {
        let source = """
        import kotlinx.coroutines.*

        fun main() = runBlocking {
            val captured = 7
            val deferred = async(start = CoroutineStart.\(startMode)) {
                println(captured)
                captured
            }
            println(deferred.await())
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        try LoweringPhase().run(ctx)

        #expect(
            !ctx.diagnostics.hasError,
            """
            Expected no errors for capturing CoroutineStart.\(startMode), \
            got: \(ctx.diagnostics.diagnostics.map { "\($0.code): \($0.message)" })
            """
        )

        let module = try #require(ctx.kir)
        let modes = try LoweringTestRuntime.coroutineStartModes(
            for: "coroutine_scope_async_with_cont",
            legacyOperationPrefix: "kxmini_async", allowedLegacyOperations: ["kxmini_async_await"],
            in: module, interner: ctx.interner
        )
        #expect(
            modes == [expected],
            "Capturing CoroutineStart.\(startMode) must preserve start \(expected); got: \(modes)"
        )
    }
}

@Suite
struct CoroutineReachabilityTests {

    @Test
    func transitionsKeepTheOriginalCallAndExcludeOnlyItsOwnResultFromSpills() throws {
        let interner = StringInterner()
        let callee = interner.intern("suspendFixture")
        let arena = KIRArena()
        let firstResult = arena.appendTemporary()
        let thrown = arena.appendTemporary()
        let receiver = arena.appendTemporary()
        let direct = KIRInstruction.call(
            callee: callee, arguments: [], result: firstResult, canThrow: true, thrownResult: thrown
        )
        let virtual = KIRInstruction.virtualCall(
            callee: callee, receiver: receiver, arguments: [], result: nil,
            canThrow: false, dispatch: .vtable(slot: 0)
        )
        let body: [KIRInstruction] = [direct, virtual, .returnValue(firstResult)]
        let module = KIRModule(files: [], arena: arena)
        let plan = CoroutineLoweringPass().analyzeSuspendLoweringPlan(
            originalBody: body, module: module, suspendFunctionSymbols: [],
            suspendFunctionNames: [callee], runtimeSuspendCallNames: []
        )
        let transitions = plan.transitionsByResumeLabel.values.sorted {
            $0.sourceInstructionIndex < $1.sourceInstructionIndex
        }
        #expect(transitions.map(\.sourceInstructionIndex) == [0, 1])
        #expect(transitions.map { $0.suspendingInstructionCallInfo.originalInstruction } == [direct, virtual])
        let first = try #require(transitions.first?.suspendingInstructionCallInfo)
        let last = try #require(transitions.last?.suspendingInstructionCallInfo)
        #expect(first.result == firstResult)
        #expect(first.thrownResult == thrown)
        #expect(!first.isVirtual && last.isVirtual)
        #expect(last.result == nil && last.thrownResult == nil)
        let firstSpills = try #require(plan.spillPlan.exprsByTransitionSource[0])
        let lastSpills = try #require(plan.spillPlan.exprsByTransitionSource[1])
        #expect(!firstSpills.contains(firstResult))
        #expect(lastSpills.contains(firstResult))
    }

    @Test
    func onlyClassifiedSuspensionsWithAFollowingReachableStateBecomeTransitions() throws {
        let interner = StringInterner()
        let callee = interner.intern("suspendFixture")
        let ordinary = SymbolID(rawValue: 17)
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let pass = CoroutineLoweringPass()
        let policy = SuspendCallIdentityPolicy(ordinaryFunctionSymbols: [ordinary])
        let ordinaryCall = KIRInstruction.call(symbol: ordinary, callee: callee, arguments: [], result: nil, canThrow: false)
        let suspension = KIRInstruction.call(callee: callee, arguments: [], result: nil, canThrow: false)
        func plan(_ body: [KIRInstruction]) -> CoroutineLoweringPass.SuspendLoweringPlan {
            pass.analyzeSuspendLoweringPlan(
                originalBody: body, module: module, suspendFunctionSymbols: [],
                suspendFunctionNames: [callee], runtimeSuspendCallNames: [], identityPolicy: policy
            )
        }
        let terminal = plan([suspension])
        #expect(terminal.stateBlocks.count == 1)
        #expect(terminal.transitionsByResumeLabel.isEmpty)
        #expect(terminal.spillPlan.exprsByTransitionSource.isEmpty)

        let body: [KIRInstruction] = [
            ordinaryCall, .label(1), suspension, .returnUnit,
            .label(2), suspension, .returnUnit,
        ]
        let mixed = plan(body)
        let blocks = pass.buildSuspendStateBlocks(
            originalBody: body, suspendFunctionSymbols: [], suspendFunctionNames: [callee],
            runtimeSuspendCallNames: [], identityPolicy: policy
        )
        #expect(mixed.stateBlocks.map(\.resumeLabel) == blocks.map(\.resumeLabel))
        #expect(mixed.stateBlocks.map { $0.instructions.map(\.sourceIndex) } == [[0], [1, 2], [3]])
        #expect(mixed.transitionsByResumeLabel.count == 1)
        let transition = try #require(mixed.transitionsByResumeLabel[2])
        #expect(transition.sourceInstructionIndex == 2)
        #expect(transition.suspendingInstructionCallInfo.originalInstruction == suspension)
    }

    @Test
    func resumeLabelsFollowSourceOrderAndSkipUnreachableBlocks() {
        let callee = StringInterner().intern("suspendPoint")
        let suspendPoint = KIRInstruction.call(callee: callee, arguments: [], result: nil, canThrow: false)
        let condition = KIRExprID(rawValue: 0)
        let expected = KIRExprID(rawValue: 1)
        let body: [KIRInstruction] = [
            .jumpIfEqual(lhs: condition, rhs: expected, target: 30),
            suspendPoint,
            .jump(40),
            .label(20),
            suspendPoint,
            .returnUnit,
            .label(30),
            suspendPoint,
            .jump(40),
            .label(40),
            suspendPoint,
            .jumpIfEqual(lhs: condition, rhs: expected, target: 30),
            .returnUnit,
        ]
        let states = CoroutineLoweringPass().buildSuspendStateBlocks(
            originalBody: body,
            suspendFunctionSymbols: [],
            suspendFunctionNames: [callee],
            runtimeSuspendCallNames: []
        )

        #expect(states.map(\.resumeLabel) == [0, 1, 2, 3, 4, 5, 6, 7])
        #expect(states.map { $0.instructions.map(\.sourceIndex) } == [[0], [1], [2], [6, 7], [8], [9, 10], [11], [12]])
    }
}

@Suite
struct CoroutineScopeAsyncLoweringTests {
    @Test(arguments: ["coroutine_scope_async", "coroutine_scope_launch_context"], [false, true])
    func builderHandleConversionPreservesDefaultsAndCaptures(operation: String, hasHandle: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let builder = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["fixture", "builder"])
        let link = try loweringRuntimeABI(operation).name
        fixture.symbols.setExternalLinkName(link, for: builder)
        let handle = hasHandle ? defineSemanticSymbol(
            in: fixture, kind: .function, fqName: ["kotlinx", "coroutines", "__kkScopeHandle"]
        ) : nil
        let receiver = appendTypedExpr(.intLiteral(0, makeRange()), type: fixture.types.anyType, fixture: fixture)
        let receiverID = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let context = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let start = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let block = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let capture = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let lambda = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["fixture", "lambda"])
        fixture.driver.ctx.registerCallableValue(
            block, symbol: lambda, callee: interner.intern("lambda"),
            captureArguments: [capture], hasClosureParam: false
        )
        let result = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let arguments = [receiverID, context, start, block]
        var instructions: [KIRInstruction] = []
        fixture.driver.callLowerer.emitMemberCallInstruction(
            normalized: NormalizedCallResult(arguments: arguments, defaultMask: 3),
            callBinding: nil, chosenCallee: builder, calleeName: interner.intern("builder"),
            receiver: MemberCallReceiver(expr: receiver, loweredID: receiverID), result: result,
            isSuperCall: false, qualifiedSuperType: nil,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            instructions: &instructions, arguments: arguments
        )
        let calls = kirCalls(in: instructions)
        let builderCall = try #require(calls.last)
        #expect(builderCall.symbol == builder)
        #expect(builderCall.callee == interner.intern(link))
        try #require(builderCall.arguments.count == 5)
        #expect(Array(builderCall.arguments.suffix(2)) == [block, capture])
        for index in 1...2 {
            #expect(fixture.kirArena.expr(builderCall.arguments[index]) == .intLiteral(0))
        }
        if let handle {
            try #require(calls.count == 2)
            #expect(calls[0].symbol == handle)
            #expect(calls[0].arguments == [receiverID])
            #expect(calls[0].canThrow)
            #expect(calls[0].result == builderCall.arguments[0])
            #expect(calls[0].index == 2) // Both default zero stores are emitted first.
        } else {
            #expect(calls.count == 1)
            #expect(builderCall.arguments[0] == receiverID)
        }
    }

    @Test(arguments: ["DEFAULT", "LAZY", "ATOMIC", "UNDISPATCHED"])
    func sourceBuilderUsesReceiverContinuationAndTypedAwait(start: String) throws {
        let source = """
        import kotlinx.coroutines.*
        fun main() = runBlocking {
            val scope = CoroutineScope(SupervisorJob())
            val captured = 41
            val deferred = scope.async(start = CoroutineStart.\(start)) { captured + 1 }
            val result: Int = deferred.await()
            println(result + 1)
            scope.cancel()
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let callees = findAllKIRFunctions(in: module).flatMap {
            extractCallees(from: $0.body, interner: ctx.interner)
        }
        #expect(!callees.contains(LoweringTestRuntime.name("coroutine_scope_launch")))
    }
    @Test
    func launchContextUsesReceiverContinuation() throws {
        let ctx = try kirContext(from: """
        import kotlin.coroutines.*
        import kotlinx.coroutines.*
        fun main() = runBlocking {
            val context: CoroutineContext = CoroutineName("child")
            val captured = 41
            launch(context, CoroutineStart.LAZY) { println(captured + 1) }.join()
            this.launch(context) { println(this.coroutineContext.job.isActive) }.join()
            val block: suspend CoroutineScope.() -> Unit = { println(captured) }
            this.launch(context, block = block).join()
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try LoweringPhase().run(ctx)
        let module = try #require(ctx.kir)
        let callees = findAllKIRFunctions(in: module).flatMap {
            extractCallees(from: $0.body, interner: ctx.interner)
        }
        #expect(!callees.contains(LoweringTestRuntime.name("coroutine_scope_launch")))
    }

}

/// Source-backed `launch(start = CoroutineStart.X)` must pass X to the launch
/// bridge, preserving eager, lazy, atomic and undispatched start modes.
///
/// Lowering used to route *any* `CoroutineStart`-typed first argument to the
/// lazy launcher and never read the value, so `DEFAULT`, `ATOMIC` and
/// `UNDISPATCHED` all compiled to a body that did not start until something
/// joined it.
@Suite
struct CoroutineStartModeLoweringTests {
    /// Scan the whole module: the builder lives in the lowered runBlocking
    /// lambda, and its receiver requires the continuation-aware scope bridge.
    private func launcherStartModes(startMode: String) throws -> [Int64] {
        let source = """
        import kotlinx.coroutines.*

        fun main() = runBlocking {
            val job = launch(start = CoroutineStart.\(startMode)) {
                println("body")
            }
            job.join()
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        try LoweringPhase().run(ctx)

        #expect(
            !ctx.diagnostics.hasError,
            """
            Expected no errors for CoroutineStart.\(startMode), \
            got: \(ctx.diagnostics.diagnostics.map(\.code))
            """
        )

        let module = try #require(ctx.kir)
        return try LoweringTestRuntime.coroutineStartModes(
            for: "coroutine_scope_launch_context_with_cont", legacyOperationPrefix: "kxmini_launch",
            in: module, interner: ctx.interner
        )
    }

    @Test(arguments: [
        ("DEFAULT", Int64(0)),
        ("ATOMIC", Int64(2)),
        ("LAZY", Int64(1)),
        ("UNDISPATCHED", Int64(3)),
    ])
    func testStartModeSelectsItsRuntimeLauncher(startMode: String, expected: Int64) throws {
        let modes = try launcherStartModes(startMode: startMode)
        #expect(
            modes == [expected],
            "CoroutineStart.\(startMode) must reach exactly one launch builder with start \(expected); got: \(modes)"
        )
    }
}

@Suite
struct NestedWithContextLoweringTests {
    @Test
    func clonedBlockReferencesUseRuntimeEntryPoints() throws {
        let source = """
        import kotlinx.coroutines.*
        fun main() {
            runBlocking {
                val prefix = "nested"
                println(withContext(Dispatchers.Default) {
                    withContext(Dispatchers.IO) { prefix }
                })
            }
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let adapters = functions.filter {
            guard let operation = LoweringTestRuntime.operation(of: ctx.interner.resolve($0.name)),
                  operation.hasPrefix("suspend_") else { return false }
            let originalName = String(operation.dropFirst("suspend_".count))
            return LoweringTestRuntime.operation(of: originalName)?.hasPrefix("coroutine_block_adapter_") == true
        }
        #expect(!adapters.isEmpty)
        let callees = functions.flatMap { extractCallees(from: $0.body, interner: ctx.interner) }
        #expect(!callees.contains("withContext"))
    }
}

@Suite
struct SafeCoroutineOrdinaryFallbackTests {
    @Test
    func safeAndOrdinaryUseTheSameNominalCompatibilityDispatch() throws {
        let cases: [(String, String, Int, String)] = [
            ("Deferred", "await", 0, "kk_kxmini_async_await"),
            ("Job", "join", 0, "kk_job_join"),
            ("Job", "awaitCompletion", 0, "kk_job_await_completion"),
            ("Job", "cancel", 0, "kk_job_cancel"),
            ("Job", "cancel", 1, "kk_job_cancel_with_cause"),
            ("Job", "complete", 0, "kk_job_complete"),
            ("Job", "completeExceptionally", 1, "kk_job_complete_exceptionally"),
            ("Job", "isActive", 0, "kk_job_is_active"),
            ("Job", "isCompleted", 0, "kk_job_is_completed"),
            ("Job", "isCancelled", 0, "kk_job_is_cancelled"),
        ]
        for (owner, name, arity, expectedLink) in cases {
            let fixture = makeKIRDirectLoweringFixture()
            let nominal = defineSemanticSymbol(in: fixture, kind: .interface,
                                               fqName: ["kotlinx", "coroutines", owner])
            let receiverType = fixture.types.make(.classType(ClassType(
                classSymbol: nominal, nullability: .nullable
            )))
            let receiver = appendTypedExpr(.nameRef(fixture.interner.intern("receiver"), makeRange()),
                                           type: receiverType, fixture: fixture)
            let receiverID = fixture.kirArena.appendTemporary(type: receiverType)
            let args = (0..<arity).map { _ in
                CallArgument(expr: appendTypedExpr(.nullLiteral(makeRange()),
                                                  type: fixture.types.nullableAnyType, fixture: fixture))
            }
            let callee = fixture.interner.intern(name)
            let expr = appendSafeMemberExpr(receiver: receiver, callee: callee, args: args,
                                            type: fixture.types.nullableAnyType, fixture: fixture)
            let ordinary = fixture.driver.callLowerer.loweredMemberCalleeName(
                chosenCallee: nil, fallback: callee, receiverExpr: receiver,
                argumentCount: arity + 1, sourceArgumentCount: arity,
                sema: fixture.sema, interner: fixture.interner
            )
            #expect(fixture.interner.resolve(ordinary) == expectedLink)
            var emit = KIRLoweringEmitContext()
            let sourceRange = makeRange()
            emit.currentSourceRange = sourceRange
            let result = fixture.driver.callLowerer.lowerSafeMemberCallExpr(
                expr, receiverExpr: receiver, calleeName: callee, args: args,
                shared: fixture.makeShared(), emit: &emit, precomputedReceiverID: receiverID
            )
            let callIndex = try #require(emit.instructions.firstIndex {
                guard case let .call(_, actual, _, _, _, _, _, _) = $0 else { return false }
                return actual == ordinary
            })
            guard case let .call(_, _, loweredArgs, _, _, _, _, _) = emit.instructions[callIndex] else {
                Issue.record("Expected ordinary compatibility call")
                continue
            }
            #expect(loweredArgs.count == arity + 1)
            #expect(loweredArgs.first == receiverID)
            #expect(loweredArgs.filter { $0 == receiverID }.count == 1)
            let nullGuard = try #require(emit.instructions.firstIndex {
                if case let .jumpIfNotNull(value, _) = $0 { return value == receiverID }
                return false
            })
            #expect(nullGuard < callIndex)
            let arm = Array(emit.instructions.dropFirst(nullGuard).prefix(5))
            try #require(arm.count == 5)
            guard case let .jumpIfNotNull(_, callLabel) = arm[0],
                  case let .constValue(nullValue, .null) = arm[1],
                  case let .jump(endLabel) = arm[3]
            else { Issue.record("Expected complete safe null arm"); continue }
            #expect(arm == [
                .jumpIfNotNull(value: receiverID, target: callLabel), .constValue(result: nullValue, value: .null),
                .copy(from: nullValue, to: result), .jump(endLabel), .label(callLabel),
            ])
            #expect(endLabel == callLabel + 1)
            #expect(fixture.kirArena.expr(nullValue) == .null)
            try #require(emit.instructionLocations.count >= nullGuard + 5)
            #expect(emit.instructionLocations[nullGuard..<(nullGuard + 5)].allSatisfy { $0 == sourceRange })
            if let argument = loweredArgs.dropFirst().first {
                let argumentEvaluation = try #require(emit.instructions.firstIndex {
                    if case let .constValue(result, _) = $0 { return result == argument }
                    return false
                })
                #expect(nullGuard < argumentEvaluation && argumentEvaluation < callIndex)
            }
        }
    }

    @Test(arguments: ["Job", "Deferred", "Other"])
    func unrelatedReceiverDoesNotAcquireCoroutineABIFromMemberSpelling(_ owner: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let nominal = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["example", owner])
        let receiverType = fixture.types.make(.classType(ClassType(
            classSymbol: nominal, nullability: .nullable
        )))
        let receiver = appendTypedExpr(.nameRef(fixture.interner.intern("receiver"), makeRange()),
                                       type: receiverType, fixture: fixture)
        let callee = fixture.interner.intern("cancel")
        let expr = appendSafeMemberExpr(receiver: receiver, callee: callee, args: [],
                                        type: fixture.types.nullableAnyType, fixture: fixture)
        let ordinary = fixture.driver.callLowerer.loweredMemberCalleeName(
            chosenCallee: nil, fallback: callee, receiverExpr: receiver, argumentCount: 0,
            sourceArgumentCount: 0, sema: fixture.sema, interner: fixture.interner
        )
        #expect(ordinary == callee)
        var emit = KIRLoweringEmitContext()
        _ = fixture.driver.callLowerer.lowerSafeMemberCallExpr(
            expr, receiverExpr: receiver, calleeName: callee, args: [],
            shared: fixture.makeShared(), emit: &emit,
            precomputedReceiverID: fixture.kirArena.appendTemporary(type: receiverType)
        )
        let callees = extractCallees(from: emit.instructions, interner: fixture.interner)
        #expect(!callees.contains("kk_job_cancel"))
        #expect(callees.contains("cancel"))
    }
}

@Suite
struct CoroutineSymbolPropagationOrderTests {
    @Test
    func ordinaryBuilderNamesKeepCallsWithoutLocalSuspendTargets() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let target = SymbolID(rawValue: 101)
        let source = arena.appendExpr(.symbolRef(target))
        let alias = arena.appendTemporary()
        let result = arena.appendTemporary()
        let builderNames = [
            "__kk_sequence_builder_build",
            "__kk_iterator_builder_build",
            "__kk_deep_recursive_function_new",
        ]
        let calls = builderNames.map { name in
            KIRInstruction.call(callee: interner.intern(name), arguments: [alias], result: result, canThrow: false)
        }
        let body: [KIRInstruction] = [
            .constValue(result: source, value: .symbolRef(target)),
            .copy(from: source, to: alias),
        ] + calls + [.returnUnit]
        let owner = SymbolID(rawValue: 100)
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: owner, name: interner.intern("probe"), params: [],
            returnType: .invalid, body: body, isSuspend: false, isInline: false
        )))
        let module = KIRModule(files: [], arena: arena)
        let pass = CoroutineLoweringPass()
        try pass.run(module: module, ctx: makeKIRContext(interner: interner))
        let function = try #require(arena.function(for: owner))
        #expect(function.body == body)
        #expect(function.instructionLocations.count == body.count)
        #expect(interner.snapshotValues().contains("kk_callable_ref_tag_kfunction"))
        #expect(module.arena.declarations.compactMap(\.function).count == 1)
    }

    @Test
    func reverseOrderEdgesAndAmbiguityReachTheSameFixedPoint() {
        let interner = StringInterner()
        let marker = interner.intern("callableRefTag")
        let create = interner.intern("kk_function_create_0")
        let suspendCreate = interner.intern("kk_suspend_function_create")
        let functionPointer = interner.intern("kk_function_value_fn_ptr")
        let unrelated = interner.intern("ordinaryFunction")
        let first = SymbolID(rawValue: 101)
        let second = SymbolID(rawValue: 102)
        func expr(_ raw: Int32) -> KIRExprID { KIRExprID(rawValue: raw) }

        let body: [KIRInstruction] = [
            // Consumer-before-producer chains need multiple ordered rounds.
            .call(callee: functionPointer, arguments: [expr(4)], result: expr(5), canThrow: false),
            .copy(from: expr(3), to: expr(4)),
            .call(callee: create, arguments: [expr(2)], result: expr(3), canThrow: false),
            .copy(from: expr(1), to: expr(2)),
            // A conflicting pair must invalidate the previously propagated
            // destination and every downstream alias.
            .copy(from: expr(8), to: expr(9)),
            .call(callee: marker, arguments: [expr(1)], result: expr(8), canThrow: false),
            .call(callee: suspendCreate, arguments: [expr(6)], result: expr(8), canThrow: false),
            .copy(from: expr(10), to: expr(11)),
            // Non-bridges or malformed calls do not contribute edges.
            .call(callee: unrelated, arguments: [expr(1)], result: expr(12), canThrow: false),
            .call(callee: create, arguments: [], result: expr(13), canThrow: false),
            .call(callee: marker, arguments: [expr(1)], result: nil, canThrow: false),
            .constValue(result: expr(1), value: .symbolRef(first)),
            .constValue(result: expr(6), value: .symbolRef(second)),
            .constValue(result: expr(9), value: .symbolRef(first)),
            .constValue(result: expr(10), value: .symbolRef(first)),
            .constValue(result: expr(10), value: .symbolRef(second)),
            .constValue(result: expr(11), value: .symbolRef(first)),
        ]
        func function(_ body: [KIRInstruction]) -> KIRFunction {
            KIRFunction(
                symbol: SymbolID(rawValue: 100), name: interner.intern("probe"), params: [],
                returnType: .invalid, body: body, isSuspend: false, isInline: false
            )
        }
        let pass = CoroutineLoweringPass()
        let resolved = pass.propagatedSymbolReferences(
            for: function(body), interner: interner, callableRefTagFunctionCallee: marker
        )
        #expect(resolved == [1: first, 2: first, 3: first, 4: first, 5: first, 6: second])
        let seedless = pass.propagatedSymbolReferences(
            for: function(Array(body.prefix(5))), interner: interner,
            callableRefTagFunctionCallee: marker
        )
        #expect(seedless.isEmpty)

        // Force the deeper fallback with reverse edges, a late conflict,
        // and a cycle. Both copy-only Flow and callable-wrapper modes agree
        // on these copy edges; wrapper eligibility above stays covered.
        let chain = (Int32(20)..<Int32(52)).reversed().map {
            KIRInstruction.copy(from: expr($0), to: expr($0 + 1))
        }
        let deep = chain + [
            .copy(from: expr(52), to: expr(30)),
            .copy(from: expr(52), to: expr(54)),
            .copy(from: expr(53), to: expr(48)),
            .constValue(result: expr(20), value: .symbolRef(first)),
            .constValue(result: expr(53), value: .symbolRef(second)),
            .constValue(result: expr(54), value: .symbolRef(first)),
        ]
        let expected = Dictionary(uniqueKeysWithValues:
            (Int32(20)..<Int32(30)).map { ($0, first) } + [(Int32(53), second)]
        )
        for wrapper in [Optional(marker), nil] {
            #expect(pass.propagatedSymbolReferences(
                for: function(deep), interner: interner, callableRefTagFunctionCallee: wrapper
            ) == expected)
        }
    }
}
