@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CancellableContinuationLoweringTests {
    @Test func intrinsicReceivesCurrentContinuationWhenBlockCapturesParameter() throws {
        let source = """
        import kotlin.coroutines.Continuation
        import kotlin.coroutines.intrinsics.suspendCoroutineUninterceptedOrReturn
        suspend fun expose(block: (Continuation<Int>) -> Unit): Int =
            suspendCoroutineUninterceptedOrReturn { continuation ->
                block(continuation)
                7
            }
        """
        let ctx = try loweringContext(from: source, moduleName: "CapturedContinuation", emit: .kirDump)
        let module = try #require(ctx.kir)
        let wrapper = try findKIRFunction(named: "expose", in: module, interner: ctx.interner)
        let function = try LoweringTestRuntime.loweredSuspendFunction(for: wrapper, in: module, interner: ctx.interner)
        let calls = extractCallees(from: function.body, interner: ctx.interner)
        // KUU-3833: the block is invoked through the OrReturn-aware bridge so
        // an in-block resume marks the continuation state instead of folding
        // into the suspend call's synchronous return value.
        #expect(calls.contains(LoweringTestRuntime.name("suspend_coroutine_orreturn")))
        #expect(!calls.contains("<suspendCoroutineUninterceptedOrReturn>"))
        #expect(function.body.contains { instruction in
            guard case let .call(_, callee, _, _, canThrow, thrownResult, _, _) = instruction,
                  callee == LoweringTestRuntime.callee("suspend_coroutine_orreturn", interner: ctx.interner) else {
                return false
            }
            return canThrow && thrownResult != nil
        })
        let failures = KIRVerifier.verify(module: module, symbols: ctx.sema?.symbols, interner: ctx.interner)
        #expect(failures.isEmpty)
    }

    @Test func escapingLambdaPreservesIndirectThrowChannel() throws {
        let source = """
        fun wrapped(block: (Int) -> Int): (Int) -> Int = { value -> block(value) }
        """
        let ctx = try loweringContext(from: source, moduleName: "ThrowingCallback", emit: .kirDump, includeStdlib: false)
        let module = try #require(ctx.kir)
        let adapterCalls = findAllKIRFunctions(in: module).filter {
            LoweringTestRuntime.operation(of: ctx.interner.resolve($0.name))?.hasPrefix("function_value_adapter_") == true
        }.flatMap(\.body).compactMap { instruction -> (Bool, KIRExprID?)? in
            guard case let .call(_, callee, _, _, canThrow, thrownResult, _, _) = instruction else {
                return nil
            }
            let calleeName = ctx.interner.resolve(callee)
            guard calleeName.hasPrefix("kk_lambda_") || calleeName.hasPrefix("kk_closure_invoke_") else {
                return nil
            }
            return (canThrow, thrownResult)
        }
        #expect(!adapterCalls.isEmpty)
        #expect(adapterCalls.allSatisfy { $0.0 && $0.1 != nil })
        let failures = KIRVerifier.verify(module: module, symbols: ctx.sema?.symbols, interner: ctx.interner)
        #expect(failures.isEmpty)
    }

    @Test func exceptionAliasExposesThrowableMembersInCatch() throws {
        let source = """
        typealias CallbackFailure = IllegalStateException
        fun failureMessage(): String? {
            try {
                throw IllegalStateException("cancelled")
            } catch (e: CallbackFailure) {
                return e.message
            }
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "ExceptionAlias", emit: .kirDump)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let failures = KIRVerifier.verify(module: module, symbols: ctx.sema?.symbols, interner: ctx.interner)
        #expect(failures.isEmpty)
    }

    @Test func inlineSuspendBodyPreservesIntrinsicForLibraryConsumers() throws {
        let source = """
        import kotlin.coroutines.Continuation
        import kotlin.coroutines.intrinsics.suspendCoroutineUninterceptedOrReturn

        suspend inline fun expose(crossinline block: (Continuation<Int>) -> Unit): Int =
            suspendCoroutineUninterceptedOrReturn { continuation ->
                block(continuation)
                7
            }
        """
        let ctx = try loweringContext(from: source, moduleName: "InlineSuspend", emit: .kirDump)
        let module = try #require(ctx.kir)
        let function = try findKIRFunction(named: "expose", in: module, interner: ctx.interner)
        let inlineBody = try #require(module.inlineBodiesBeforeCoroutineLowering[function.symbol])
        #expect(inlineBody.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return callee == ctx.interner.intern("<suspendCoroutineUninterceptedOrReturn>")
        })
    }
}

@Suite
struct CoroutineAwaitContinuationLoweringTests {
    @Test
    func ordinaryInlineLambdaAwaitSuppliesOnlyAMissingContinuation() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let handle = arena.appendExpr(.intLiteral(10), type: intType)
        let continuation = arena.appendExpr(.intLiteral(20), type: intType)
        let awaitCallee = interner.intern("kk_kxmini_async_await")
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("inlineLambda"),
            params: [],
            returnType: types.unitType,
            body: [
                .call(callee: awaitCallee, arguments: [handle],
                      result: nil, canThrow: false),
                .call(callee: awaitCallee, arguments: [handle, continuation],
                      result: nil, canThrow: false),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: true
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [], arena: arena)
        let ctx = makeKIRContext(interner: interner)
        try CoroutineLoweringPass().run(module: module, ctx: ctx)
        let lowered = try #require(arena.decl(declaration)?.function)
        let arguments = lowered.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  callee == awaitCallee else { return nil }
            return arguments
        }
        #expect(arguments.count == 2)
        let first = try #require(arguments.first)
        #expect(first.count == 2)
        #expect(first.first == handle)
        let fallback = try #require(first.last)
        #expect(arena.expr(fallback) == .intLiteral(0))
        #expect(arguments.last == [handle, continuation])
    }
}

@Suite
struct CoroutineResumePlannerTests {
    private static func inputFromFlags(_ flags: UInt64) -> LeanCoroutineResumePlanner.Input {
        .init(
            isFirstBlock: flags & 1 != 0,
            hasTransition: flags & 2 != 0,
            hasThrownResultSlot: flags & 4 != 0,
            isMutexAcquisition: flags & 8 != 0,
            hasOverrideSlot: flags & 16 != 0,
            hasPlanSlot: flags & 32 != 0
        )
    }

    @Test
    func leanDecisionMatchesLegacyFallbackForEveryInputCombination() throws {
        for flags in UInt64(0)..<UInt64(64) {
            let input = Self.inputFromFlags(flags)
            let lean = try #require(LeanCoroutineResumePlanner.decision(input))
            let fallback = LeanCoroutineResumePlanner.fallbackDecision(input)
            #expect(lean == fallback)
        }
    }

    @Test
    func dispatcherEntryRequiresFirstBlockOrTransition() throws {
        func decision(first: Bool, transition: Bool) throws -> LeanCoroutineResumePlanner.Decision {
            try #require(LeanCoroutineResumePlanner.decision(.init(
                isFirstBlock: first,
                hasTransition: transition,
                hasThrownResultSlot: false,
                isMutexAcquisition: false,
                hasOverrideSlot: false,
                hasPlanSlot: false
            )))
        }
        #expect(try decision(first: true, transition: false).needsDispatcherEntry)
        #expect(try decision(first: false, transition: true).needsDispatcherEntry)
        #expect(try !decision(first: false, transition: false).needsDispatcherEntry)
    }

    @Test
    func exceptionRouteFollowsThrownSlotPresence() throws {
        func route(hasSlot: Bool) throws -> LeanCoroutineResumePlanner.ExceptionRoute {
            try #require(LeanCoroutineResumePlanner.decision(.init(
                isFirstBlock: false,
                hasTransition: true,
                hasThrownResultSlot: hasSlot,
                isMutexAcquisition: false,
                hasOverrideSlot: false,
                hasPlanSlot: false
            ))).exceptionRoute
        }
        #expect(try route(hasSlot: true) == .copyIntoThrownSlot)
        #expect(try route(hasSlot: false) == .exitContinuationAndRethrow)
    }

    @Test
    func overrideSlotWinsOverPlanSlot() throws {
        func source(override: Bool, plan: Bool) throws -> LeanCoroutineResumePlanner.SlotSource {
            try #require(LeanCoroutineResumePlanner.decision(.init(
                isFirstBlock: false,
                hasTransition: false,
                hasThrownResultSlot: false,
                isMutexAcquisition: false,
                hasOverrideSlot: `override`,
                hasPlanSlot: plan
            ))).slotSource
        }
        #expect(try source(override: true, plan: true) == .override)
        #expect(try source(override: false, plan: true) == .plan)
        #expect(try source(override: false, plan: false) == .none)
    }

    @Test
    func mutexAcquisitionSkipsCancellationCheck() throws {
        func skip(mutex: Bool) throws -> Bool {
            try #require(LeanCoroutineResumePlanner.decision(.init(
                isFirstBlock: false,
                hasTransition: true,
                hasThrownResultSlot: false,
                isMutexAcquisition: mutex,
                hasOverrideSlot: false,
                hasPlanSlot: false
            ))).skipCancellationCheck
        }
        #expect(try skip(mutex: true))
        #expect(try !skip(mutex: false))
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = CoroutineResumePlanScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(CoroutineResumePlanScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = CoroutineResumePlanScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(CoroutineResumePlanInput(isFirstBlock: 1, hasTransition: 0, hasThrownResultSlot: 1, isMutexAcquisition: 0, hasOverrideSlot: 0, hasPlanSlot: 0))?.needsDispatcherEntry == 1)
    }

}

private extension LeanCoroutineResumePlanner {
    static func fallbackDecision(_ input: Input) -> Decision {
        Decision(
            needsDispatcherEntry: input.isFirstBlock || input.hasTransition,
            exceptionRoute: input.hasThrownResultSlot ? .copyIntoThrownSlot : .exitContinuationAndRethrow,
            skipCancellationCheck: input.isMutexAcquisition,
            slotSource: input.hasOverrideSlot ? .override : (input.hasPlanSlot ? .plan : .none)
        )
    }
}

@Suite
struct MutexContinuationLoweringTests {
    @Test(arguments: [false, true], [false, true])
    func lockContinuationPreservesABI(owner: Bool, suspend: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let handle = arena.appendExpr(.intLiteral(10), type: types.intType)
        let ownerToken = arena.appendExpr(.intLiteral(20), type: types.nullableAnyType)
        let placeholder = arena.appendExpr(.intLiteral(0), type: types.intType)
        let thrown = arena.appendTemporary(type: types.nullableAnyType)
        let callee = interner.intern(owner ? "__kk_mutex_lock_owner" : "kk_mutex_lock")
        let arguments = (owner ? [handle, ownerToken] : [handle]) + [placeholder]
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("waitForMutex"),
            params: [], returnType: types.unitType,
            body: [
                .call(callee: callee, arguments: arguments,
                      result: nil, canThrow: owner, thrownResult: owner ? thrown : nil),
                .returnUnit,
            ],
            isSuspend: suspend, isInline: false
        )
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [], arena: arena)
        try CoroutineLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner))
        let functions = arena.declarations.compactMap { $0.function }
        let lowered = try #require(suspend ? functions.first { function in
            function.body.contains { instruction in
                guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
                return interner.resolve(name) == "kk_coroutine_state_enter"
            }
        } : arena.decl(declaration)?.function)
        let call = try #require(lowered.body.first { instruction in
            guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
            return name == callee
        })
        guard case let .call(_, _, actual, _, canThrow, thrownResult, _, _) = call else {
            Issue.record("Expected a mutex bridge call")
            return
        }
        #expect(actual.count == arguments.count)
        #expect(Array(actual.dropLast()) == Array(arguments.dropLast()))
        #expect(canThrow == owner)
        #expect(thrownResult == (owner ? thrown : nil))
        if suspend {
            #expect(actual.last != placeholder)
            let continuation = try #require(actual.last)
            #expect(lowered.body.contains {
                guard case let .constValue(result, .symbolRef(symbol)) = $0 else { return false }
                return result == continuation && symbol == lowered.params.last?.symbol
            })
            #expect(lowered.body.contains { if case .returnIfEqual = $0 { return true }; return false })
            #expect(!lowered.body.contains {
                guard case let .call(_, name, _, _, _, _, _, _) = $0 else { return false }
                return interner.resolve(name) == "kk_coroutine_check_cancellation"
            })
        } else {
            #expect(actual == arguments)
        }
    }
}

@Suite
struct UninterceptedStartCapturedClosureLoweringTests {
    @Test
    func testStandaloneStartMarkersIncludeUnusedContextSlot() throws {
        let ctx = try loweringContext(from: "fun main() { println(\"hello\") }", emit: .object)
        let module = try #require(ctx.kir)
        let expectedArities = [
            LoweringTestRuntime.name("start_coroutine_unintercepted_or_return_no_receiver"): 3,
            LoweringTestRuntime.name("start_coroutine_unintercepted_or_return_with_receiver"): 4,
        ]
        var seen = Set<String>()
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration else { continue }
            for instruction in function.body {
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      let expectedArity = expectedArities[ctx.interner.resolve(callee)] else { continue }
                seen.insert(ctx.interner.resolve(callee))
                #expect(arguments.count == expectedArity)
            }
        }
        #expect(seen == Set(expectedArities.keys))
    }

    private func mainCallees(for source: String) throws -> [String] {
        let ctx = makeContextFromSource(source)
        try runToLowering(ctx)
        let module = try #require(ctx.kir)
        let main = try findKIRFunction(named: "main", in: module, interner: ctx.interner)
        return extractCallees(from: main.body, interner: ctx.interner)
    }

    private func program(capturing: Bool, call: String) -> String {
        let body = capturing ? "starts++; 7" : "7"
        return """
        import kotlin.coroutines.*
        import kotlin.coroutines.intrinsics.*

        fun main() {
            var starts = 0
            val completion = Continuation<Int>(EmptyCoroutineContext) { r -> println(r.getOrThrow()) }
            val function: suspend () -> Int = { \(body) }
            println(function.\(call)(completion))
        }
        """
    }

    @Test
    func testCapturedVarThreadsClosureStateIntoLauncherArgSlot() throws {
        let callees = try mainCallees(for: program(capturing: true, call: "startCoroutineUninterceptedOrReturn"))
        #expect(callees.contains(LoweringTestRuntime.name("create_coroutine_unintercepted")))
        #expect(callees.contains(LoweringTestRuntime.name("start_coroutine_unintercepted_or_return")))
        #expect(callees.contains(LoweringTestRuntime.name("coroutine_launcher_arg_set")))
    }

    @Test
    func testCapturedStartCoroutinePreservesBoxedCallableForSourceBuilder() throws {
        let callees = try mainCallees(for: program(capturing: true, call: "startCoroutine"))
        #expect(callees.contains("startCoroutine"))
        #expect(callees.contains(LoweringTestRuntime.name("suspend_function_create")))
    }

    @Test
    func testNonCapturingSuspendFunctionValueThreadsClosureEnvironment() throws {
        let callees = try mainCallees(for: program(capturing: false, call: "startCoroutineUninterceptedOrReturn"))
        #expect(callees.contains(LoweringTestRuntime.name("start_coroutine_unintercepted_or_return")))
        #expect(callees.contains(LoweringTestRuntime.name("coroutine_launcher_arg_set")))
    }
}
