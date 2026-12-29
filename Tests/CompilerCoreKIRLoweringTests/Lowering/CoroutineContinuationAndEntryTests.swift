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
        let ctx = try loweringContext(from: source, moduleName: "CapturedContinuation", emit: .kirDump, includeStdlib: true)
        let module = try #require(ctx.kir)
        let wrapper = try findKIRFunction(named: "expose", in: module, interner: ctx.interner)
        let function = try LoweringTestRuntime.loweredSuspendFunction(for: wrapper, in: module, interner: ctx.interner)
        let calls = extractCallees(from: function.body, interner: ctx.interner)
        #expect(!calls.contains("<suspendCoroutineUninterceptedOrReturn>"))
        #expect(function.body.contains { instruction in
            guard case let .call(_, _, _, _, canThrow, thrownResult, _, _) = instruction else {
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
        let ctx = try loweringContext(from: source, moduleName: "ExceptionAlias", emit: .kirDump, includeStdlib: true)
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
        let ctx = try loweringContext(from: source, moduleName: "InlineSuspend", emit: .kirDump, includeStdlib: true)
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

    private func mainCallees(for source: String) throws -> [String] {
        let ctx = makeContextFromSource(source, includeStdlib: true)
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
    func testCapturedStartCoroutinePreservesBoxedCallableForSourceBuilder() throws {
        let callees = try mainCallees(for: program(capturing: true, call: "startCoroutine"))
        #expect(callees.contains("startCoroutine"))
    }

}

@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SuspendObjectEntryLoweringTests {
    @Test
    func registersThunksAfterMatchingSlotsWithUnambiguousTypes() throws {
        let context = try kirContext(from: """
        suspend fun direct(value: Int): Int = value
        suspend fun bridged(value: Int): Int = value
        fun register() {}
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let sema = try #require(context.sema)
        let interner = context.interner
        let direct = try findKIRFunction(named: "direct", in: module, interner: interner)
        let bridged = try findKIRFunction(named: "bridged", in: module, interner: interner)
        let register = try findKIRFunction(named: "register", in: module, interner: interner)
        let suspendInterface = try #require(sema.types.suspendFunctionNInterfaceSymbols[1])
        let typeID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: suspendInterface, sema: sema, interner: interner
        )
        let otherTypeID = typeID ^ 1
        let intType = sema.types.make(.primitive(.int, .nonNull))
        let arena = module.arena
        let bridgeName = interner.intern("kk_itable_bridge_0_\(bridged.symbol.rawValue)_0")
        let bridge = sema.symbols.define(
            kind: .function, name: bridgeName, fqName: [bridgeName],
            declSite: nil, visibility: .private, flags: [.synthetic]
        )
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: bridge, name: bridgeName, params: [], returnType: sema.types.unitType,
            body: [.returnUnit], isSuspend: false, isInline: false
        )))

        let object = arena.appendTemporary()
        let otherObject = arena.appendTemporary()
        let slotA = arena.appendTemporary()
        let slotB = arena.appendTemporary()
        let slotConflict = arena.appendTemporary()
        let slotJoin = arena.appendTemporary()
        let slotUnknown = arena.appendTemporary()
        let seed = arena.appendTemporary(type: intType)
        let cycleA = arena.appendTemporary(type: intType)
        let cycleB = arena.appendTemporary(type: intType)
        let overwritten = arena.appendTemporary(type: intType)
        let conflictingAlias = arena.appendTemporary(type: intType)
        let other = arena.appendTemporary(type: intType)
        let joined = arena.appendTemporary(type: intType)
        let unknown = arena.appendTemporary(type: intType)
        let zero = arena.appendExpr(.intLiteral(0), type: intType)
        let directRef = arena.appendExpr(.symbolRef(direct.symbol), type: intType)
        let bridgeRef = arena.appendExpr(.symbolRef(bridge), type: intType)
        let ifaceCallee = interner.intern("kk_object_register_itable_iface")
        let methodCallee = interner.intern("kk_object_register_itable_method")

        func iface(_ type: KIRExprID, _ slot: KIRExprID, object receiver: KIRExprID? = nil) -> KIRInstruction {
            .call(callee: ifaceCallee, arguments: [receiver ?? object, type, slot], result: nil, canThrow: false)
        }
        func method(_ slot: KIRExprID, _ implementation: KIRExprID, object receiver: KIRExprID? = nil) -> KIRInstruction {
            .call(callee: methodCallee, arguments: [receiver ?? object, slot, zero, implementation], result: nil, canThrow: false)
        }

        let body: [KIRInstruction] = [
            .constValue(result: directRef, value: .symbolRef(direct.symbol)),
            .constValue(result: bridgeRef, value: .symbolRef(bridge)),
            method(slotA, directRef),
            iface(cycleA, slotA),
            iface(conflictingAlias, slotConflict),
            iface(joined, slotJoin),
            iface(unknown, slotUnknown),
            iface(cycleB, slotB, object: otherObject),
            method(slotB, bridgeRef, object: otherObject),
            method(slotConflict, directRef),
            method(slotA, directRef),
            method(slotJoin, bridgeRef),
            method(slotUnknown, bridgeRef),
            .copy(from: cycleB, to: cycleA),
            .copy(from: cycleA, to: cycleB),
            .copy(from: seed, to: cycleA),
            .copy(from: overwritten, to: conflictingAlias),
            .copy(from: cycleB, to: joined),
            .copy(from: other, to: joined),
            .copy(from: unknown, to: unknown),
            .constValue(result: seed, value: .intLiteral(typeID)),
            .constValue(result: seed, value: .intLiteral(typeID)),
            .constValue(result: other, value: .intLiteral(otherTypeID)),
            .constValue(result: overwritten, value: .intLiteral(typeID)),
            .constValue(result: overwritten, value: .intLiteral(otherTypeID)),
            .constValue(result: overwritten, value: .intLiteral(typeID)),
            .returnUnit,
        ]
        arena.transformFunctions { function in
            guard function.symbol == register.symbol else { return function }
            var updated = function
            updated.replaceBody(body, locations: Array(repeating: nil, count: body.count))
            return updated
        }
        try CoroutineLoweringPass().run(module: module, ctx: makeKIRContext(from: context))

        let lowered = try #require(arena.function(for: register.symbol))
        let methodArguments = lowered.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  callee == methodCallee else { return nil }
            return arguments
        }
        #expect(methodArguments.map { $0[1] } == [
            slotA, slotB, slotB, slotConflict, slotA, slotA, slotJoin, slotUnknown,
        ])
        let thunkCalls = methodArguments.filter {
            arena.expr($0[2]) == .intLiteral(Int64(UInt32.max))
        }
        #expect(thunkCalls.map { $0[0] } == [otherObject, object])
        #expect(thunkCalls.map { $0[1] } == [slotB, slotA])
        let thunkNames = thunkCalls.compactMap { arguments -> String? in
            guard case let .symbolRef(symbol)? = arena.expr(arguments[3]),
                  let thunk = arena.function(for: symbol) else { return nil }
            return interner.resolve(thunk.name)
        }
        #expect(thunkNames == ["kk_launcher_thunk_bridged", "kk_launcher_thunk_direct"])
    }
}

@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test
    func testTimeoutAdaptsStoredSuspendReceiverValue() throws {
        let ctx = makeContextFromSource(
            """
            import kotlinx.coroutines.*

            fun main() = runBlocking {
                val bonus = 42
                val block: suspend CoroutineScope.() -> Int = { bonus }
                println(withTimeout(1000L, block))
            }
            """,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        try runToKIR(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let adapter = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name).hasPrefix("kk_coroutine_block_adapter_")
            else { return nil }
            return function
        }.first)
        let currentScope = try #require(adapter.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, callee, _, result, _, _, _, _) = instruction,
                  callee == ctx.interner.intern("kk_coroutine_current_scope")
            else { return nil }
            return result
        }.first)
        let invocationArguments = try #require(adapter.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                  arguments.last == currentScope
            else { return nil }
            return arguments
        }.first)
        #expect(adapter.isSuspend)
        #expect(adapter.params.count == 1)
        #expect(invocationArguments.count == adapter.params.count + 1)
    }

    @Test(arguments: ["flow_create", "channel_flow_create", "callback_flow_create"], [false, true])
    func emitterContinuationPreservesCaptureSlotsAndEntryShape(operation: String, captured: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let type = fixture.types.intType
        let mainSymbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["main"])
        let emitter = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["emitter"])
        let producer = operation != "flow_create"
        let captures = captured ? [arena.appendExpr(.intLiteral(41), type: type),
                                   arena.appendExpr(.intLiteral(82), type: type)] : []
        let params = (0..<(captures.count + (producer ? 1 : 0))).map { index in
            KIRParameter(symbol: defineSemanticSymbol(in: fixture, kind: .valueParameter,
                                                      fqName: ["emitter", "param\(index)"]), type: type)
        }
        let block = arena.appendExpr(.symbolRef(emitter))
        let zero = arena.appendExpr(.intLiteral(0), type: type)
        let result = arena.appendTemporary(type: fixture.types.nullableAnyType)
        let callee = LoweringTestRuntime.callee(operation, interner: fixture.interner)
        if captured {
            arena.callableValueInfoByExprID[block] = KIRCallableValueInfo(
                symbol: emitter, callee: fixture.interner.intern("emitter"), captureArguments: captures, hasClosureParam: true
            )
        }
        let main = KIRFunction(
            symbol: mainSymbol, name: fixture.interner.intern("main"), params: [],
            returnType: fixture.types.nullableAnyType, body: [
                .constValue(result: block, value: .symbolRef(emitter)),
                .call(callee: callee, arguments: [block, zero], result: result, canThrow: false),
                .returnValue(result),
            ], isSuspend: false, isInline: false
        )
        let function = KIRFunction(symbol: emitter, name: fixture.interner.intern("emitter"), params: params,
                                   returnType: fixture.types.unitType, body: [.returnUnit], isSuspend: true, isInline: false)
        let mainID = arena.appendDecl(.function(main))
        let emitterID = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [mainID, emitterID])], arena: arena)
        let ctx = makeKIRContext(moduleName: "FlowEmitterSlots", interner: fixture.interner, sema: fixture.sema)
        try CoroutineLoweringPass().run(module: module, ctx: ctx)
        #expect(!ctx.diagnostics.hasError)
        let lowered = try #require(arena.function(for: mainSymbol))
        let calls = kirCalls(in: lowered.body)
        let factory = try #require(calls.first { $0.callee == LoweringTestRuntime.callee("coroutine_continuation_new", interner: fixture.interner) })
        let launch = try #require(calls.first { $0.callee == callee && $0.result == result })
        let slots = calls.filter { $0.callee == LoweringTestRuntime.callee("coroutine_launcher_arg_set", interner: fixture.interner) }
        let continuation = try #require(factory.result)
        try #require(launch.arguments.count == 2 && slots.allSatisfy { $0.arguments.count == 3 })
        #expect(factory.index < launch.index && launch.arguments[1] == continuation)
        #expect(!launch.canThrow && launch.thrownResult == nil)
        #expect(slots.map { $0.arguments[2] } == captures)
        #expect(slots.allSatisfy { $0.arguments[0] == continuation && factory.index < $0.index && $0.index < launch.index })
        #expect(slots.map { arena.expr($0.arguments[1]) } == captures.indices.map { .intLiteral(Int64($0 + (producer ? 1 : 0))) })
        let entry = launch.arguments[0]
        let entrySymbol: SymbolID
        if producer {
            guard case let .symbolRef(symbol)? = arena.expr(entry) else { Issue.record("expected direct emitter entry"); return }
            entrySymbol = symbol
        } else {
            entrySymbol = try #require(lowered.body[..<launch.index].compactMap { instruction -> SymbolID? in
                guard case let .constValue(result, .symbolRef(symbol)) = instruction, result == entry else { return nil }
                return symbol
            }.first)
            guard case .temporary? = arena.expr(entry) else { Issue.record("expected emitter entry temporary"); return }
        }
        let entryFunction = try #require(arena.function(for: entrySymbol))
        #expect(entryFunction.params.count == 1)
    }
}
