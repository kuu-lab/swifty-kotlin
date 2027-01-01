@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test
    func testCoroutineLivenessAcrossBranchLoopAndCapturedSuspend() throws {
        let pass = CoroutineLoweringPass()
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let captured = arena.appendTemporary(type: types.intType)
        let condition = arena.appendTemporary(type: types.booleanType)
        let closure = arena.appendTemporary(type: types.anyType)
        let expressions = [captured, condition, closure] + (0..<62).map { _ in
            arena.appendTemporary(type: types.intType)
        }
        let expression63 = expressions[63]
        let expression64 = expressions[64]
        let callableSymbol = SymbolID(rawValue: 4814)
        arena.callableValueInfoByExprID[closure] = KIRCallableValueInfo(
            symbol: callableSymbol,
            callee: interner.intern("capturedSuspendBlock"),
            captureArguments: [captured],
            hasClosureParam: false
        )
        let instructions: [KIRInstruction] = [
            .constValue(result: captured, value: .intLiteral(42)),
            .constValue(result: condition, value: .boolLiteral(true)),
            .constValue(result: closure, value: .null),
            .jumpIfEqual(lhs: condition, rhs: condition, target: 20),
            .label(10),
            .call(callee: interner.intern("suspendPoint"), arguments: [], result: nil, canThrow: false),
            .call(callee: interner.intern("consume63"), arguments: [expression63], result: nil, canThrow: false),
            .call(callee: interner.intern("launch"), arguments: [closure], result: nil, canThrow: false),
            .jump(10),
            .label(20),
            .call(callee: interner.intern("consume64"), arguments: [expression64], result: nil, canThrow: false),
            .returnUnit,
        ]

        let lean = pass.computeLiveSetsByInstruction(instructions, arena: arena)
        #expect(pass.computeLiveOutByInstruction(instructions, arena: arena) == lean.liveOut)
        let zeroWidth: [KIRInstruction] = [.nop, .returnUnit]
        let zeroWidthFull = pass.computeLiveSetsByInstruction(zeroWidth, arena: arena)
        #expect(zeroWidthFull.liveIn == [0: [], 1: []])
        #expect(zeroWidthFull.liveOut == [0: [], 1: []])
        #expect(pass.computeLiveOutByInstruction(zeroWidth, arena: arena) == zeroWidthFull.liveOut)
        #expect(pass.computeLiveOutByInstruction([], arena: arena).isEmpty)
        // The branch target needs only expression64; the loop carries expression63,
        // the closure, and its capture across the suspension. The initial definitions
        // kill the corresponding incoming values. Pin both complete fixed-point
        // tables, including empty rows, rather than recomputing a second solver.
        let loopLive: Set<KIRExprID> = [captured, closure, expression63]
        let expectedIn: [Set<KIRExprID>] = [
            [expression63, expression64],
            [captured, expression63, expression64],
            [captured, condition, expression63, expression64],
            [captured, condition, closure, expression63, expression64],
            loopLive, loopLive, loopLive, loopLive, loopLive,
            [expression64], [expression64], [],
        ]
        let expectedOut: [Set<KIRExprID>] = [
            [captured, expression63, expression64],
            [captured, condition, expression63, expression64],
            [captured, condition, closure, expression63, expression64],
            [captured, closure, expression63, expression64],
            loopLive, loopLive, loopLive, loopLive, loopLive,
            [expression64], [], [],
        ]
        #expect(lean.liveIn == Dictionary(uniqueKeysWithValues: expectedIn.enumerated().map { ($0.offset, $0.element) }))
        #expect(lean.liveOut == Dictionary(uniqueKeysWithValues: expectedOut.enumerated().map { ($0.offset, $0.element) }))
        #expect(expression63.rawValue == 63)
        #expect(expression64.rawValue == 64)

        let spillPlan = pass.buildSpillPlan(
            transitionSourceIndexes: [5],
            liveOutByInstruction: lean.liveOut,
            transitionsByResumeLabel: [:]
        )
        #expect(spillPlan.exprsByTransitionSource[5]?.contains(captured) == true)

        let empty = pass.computeLiveSetsByInstruction([], arena: arena)
        #expect(empty.liveIn.isEmpty && empty.liveOut.isEmpty)
        let invalid = KIRExprID.invalid
        let negative = KIRExprID(rawValue: -2)
        let distant = KIRExprID(rawValue: Int32.max)
        let defsOnly = KIRExprID(rawValue: Int32.min)
        let duplicates: [KIRInstruction] = [
            .constValue(result: defsOnly, value: .intLiteral(0)),
            .call(callee: interner.intern("probe"), arguments: [invalid, invalid, closure, closure],
                  result: distant, canThrow: true, thrownResult: negative),
            .virtualCall(callee: interner.intern("probe"), receiver: distant, arguments: [distant, invalid],
                         result: nil, canThrow: false, dispatch: .vtable(slot: 0)),
            .copy(from: distant, to: captured),
            .returnValue(negative),
        ]
        let edgeCase = pass.computeLiveSetsByInstruction(duplicates, arena: arena)
        let initial: Set<KIRExprID> = [invalid, closure, captured]
        let beforeVirtual: Set<KIRExprID> = [distant, invalid, negative]
        let beforeCopy: Set<KIRExprID> = [distant, negative]
        #expect(edgeCase.liveIn == [0: initial, 1: initial, 2: beforeVirtual, 3: beforeCopy, 4: [negative]])
        #expect(edgeCase.liveOut == [0: initial, 1: beforeVirtual, 2: beforeCopy, 3: [negative], 4: []])
    }

}

extension LoweringPassRegressionTests {
    @Test(arguments: [0, 1, 63, 64, 65, 129], [false, true])
    func testCoroutineLivenessDecodesSparseAndDenseWordsInAscendingOrder(variableCount: Int, dense: Bool) throws {
        let selected = dense ? Array(0..<variableCount) : [0, 63, 64, 128].filter { $0 < variableCount }
        let killed = Array(selected.suffix(1))
        let remaining = Array(selected.dropLast())
        let rows = try #require(LeanCoroutineLivenessPlanner.solve(
            successors: [[1], [2], []],
            uses: [[], [], Array(selected.reversed()) + killed],
            defs: [[], killed, []],
            variableCount: variableCount
        ))
        #expect(rows.liveIn == [remaining, remaining, selected])
        #expect(rows.liveOut == [remaining, selected, []])
    }

    @Test
    func testElvisLowersToShortCircuitBranchInsteadOfStrictRuntimeCall() throws {
        let source = """
        fun firstOr(x: Int?): Int {
            val v = x ?: -1
            return v
        }
        fun main() {
            println(firstOr(5))
        }
        """
        let ctx = try kirContext(from: source, moduleName: "ElvisShortCircuit", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "firstOr", in: module, interner: ctx.interner)

        #expect(body.contains(where: { if case .jumpIfNotNull = $0 { true } else { false } }),
                "?: must guard its fallback with a non-null branch; body: \(body)")
    }

    @Test
    func testElvisDoesNotEmitFallbackCallBeforeNullCheck() throws {
        let source = """
        fun fallback(): Int = 0
        fun firstOr(x: Int?): Int {
            val v = x ?: fallback()
            return v
        }
        fun main() {
            println(firstOr(5))
        }
        """
        let ctx = try kirContext(from: source, moduleName: "ElvisFallbackOrder", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "firstOr", in: module, interner: ctx.interner)

        let branchIndex = try #require(
            body.firstIndex(where: { if case .jumpIfNotNull = $0 { true } else { false } }),
            "?: must guard its fallback with a non-null branch; body: \(body)"
        )
        let fallbackIndex = try #require(
            body.firstIndex(where: {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee).contains("fallback")
            }),
            "the fallback call must be emitted; body: \(body)"
        )
        #expect(fallbackIndex > branchIndex,
                "the fallback must be evaluated only on the null path; body: \(body)")
    }
}

extension LoweringPassRegressionTests {
    @Test(arguments: [false, true], [false, true])
    func directSuspendContinuationKeepsStagedArgumentsAndCallerRoute(suspendCaller: Bool, hasArguments: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let type = fixture.types.intType
        let caller = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["caller"])
        let child = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["child"])
        let args = hasArguments ? [arena.appendExpr(.intLiteral(41), type: type),
                                   arena.appendExpr(.intLiteral(82), type: type)] : []
        let params = args.indices.map { index in
            KIRParameter(symbol: defineSemanticSymbol(in: fixture, kind: .valueParameter,
                                                      fqName: ["child", "param\(index)"]), type: type)
        }
        let result = arena.appendTemporary(type: type)
        let thrown = arena.appendTemporary(type: fixture.types.nullableAnyType)
        let childFn = KIRFunction(symbol: child, name: fixture.interner.intern("child"), params: params,
                                  returnType: type, body: [.returnValue(arena.appendExpr(.intLiteral(7), type: type))],
                                  isSuspend: true, isInline: false)
        let callerFn = KIRFunction(
            symbol: caller, name: fixture.interner.intern("caller"), params: [], returnType: type,
            body: [.call(symbol: child, callee: childFn.name, arguments: args, result: result,
                         canThrow: true, thrownResult: thrown), .returnValue(result)],
            isSuspend: suspendCaller, isInline: false
        )
        let callerID = arena.appendDecl(.function(callerFn))
        let childID = arena.appendDecl(.function(childFn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID, childID])], arena: arena)
        let ctx = makeKIRContext(moduleName: "DirectSuspendContinuation", interner: fixture.interner, sema: fixture.sema)
        try CoroutineLoweringPass().run(module: module, ctx: ctx)
        #expect(!ctx.diagnostics.hasError)
        func runtime(_ operation: String) -> InternedString {
            LoweringTestRuntime.callee(operation, interner: fixture.interner)
        }
        let target = runtime(suspendCaller ? "coroutine_call_direct_suspend" : "coroutine_call_suspend_wrapper")
        let body = try #require(arena.declarations.compactMap { declaration -> [KIRInstruction]? in
            guard case let .function(function) = declaration,
                  kirCalls(in: function.body).contains(where: { $0.callee == target }) else { return nil }
            return function.body
        }.first)
        let calls = kirCalls(in: body)
        let launch = try #require(calls.first { $0.callee == target })
        try #require(launch.arguments.count == (suspendCaller ? 3 : 2))
        let continuation = launch.arguments[1]
        let factory = try #require(calls.first { $0.callee == runtime("coroutine_continuation_new") && $0.result == continuation })
        let slots = calls.filter { $0.callee == runtime("coroutine_launcher_arg_set") && $0.arguments.first == continuation }
        try #require(slots.allSatisfy { $0.arguments.count == 3 })
        #expect(slots.map { $0.arguments[2] } == args)
        #expect(slots.map { arena.expr($0.arguments[1]) } == args.indices.map { .intLiteral(Int64($0)) })
        #expect(factory.index < launch.index && slots.allSatisfy { factory.index < $0.index && $0.index < launch.index })
        #expect(launch.canThrow == !suspendCaller && launch.thrownResult == thrown)
        if !suspendCaller { #expect(launch.result == result) }
        guard case let .symbolRef(entry)? = arena.expr(launch.arguments[0]) else {
            Issue.record("expected direct suspend entry")
            return
        }
        let entryFn = try #require(arena.function(for: entry))
        #expect(entryFn.params.count == 1)
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testPairDestructuringAfterPartitionEmitsComponentNCalls() throws {
        let source = """
        fun main(): Int {
            val (evens, odds) = listOf(1, 2, 3, 4).partition { it % 2 == 0 }
            return evens.size + odds.size
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "PairDestructuringPartition",
                emit: .kirDump,
                includeStdlib: true
            )
            try runToLowering(ctx)

            #expect(
                !ctx.diagnostics.diagnostics.contains(where: { $0.severity == .error }),
                "Expected no errors, got: \(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map { "\($0.code): \($0.message)" })"
            )

            let module = try #require(ctx.kir, "KIR module must be present after lowering")

            var allCallees: [String] = []
            for function in findAllKIRFunctions(in: module) {
                allCallees.append(contentsOf: extractCallees(from: function.body, interner: ctx.interner))
            }

            #expect(
                allCallees.contains("component1"),
                "Expected component1() call for the first component; callees: \(allCallees)"
            )
            #expect(
                allCallees.contains("component2"),
                "Expected component2() call for the second component; callees: \(allCallees)"
            )
        }
    }

}

extension LoweringPassRegressionTests {
    @Test
    func testMemberFieldCompoundAssignCallsOverriddenToString() throws {
        let source = """
        class Foo(val x: Int) {
            override fun toString(): String = "Foo(" + x + ")"
        }
        class Holder(var s: String)
        fun appendFoo(h: Holder, f: Foo) {
            h.s += f
        }
        fun main() {
            val h = Holder("v=")
            appendFoo(h, Foo(1))
            println(h.s)
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "MemberCompoundAssignClass", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "appendFoo", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains("toString"),
                "the RHS class value must call its own toString() override; callees: \(callees)")
    }
}

extension LoweringPassRegressionTests {
    @Test(arguments: [0, 1, 2, 3], [false, true])
    func coroutineBuilderPreservesAdapterCalls(mode: Int, iterator: Bool) throws {
        // A suspend caller can see an already-rewritten adapter in the first pass.
        for suspendCaller in [false, true] {
            for callerFirst in [false, true] {
                try checkBuilderAdapter(mode: mode, iterator: iterator, suspendCaller: suspendCaller, callerFirst: callerFirst)
            }
        }
    }

    private func checkBuilderAdapter(mode: Int, iterator: Bool, suspendCaller: Bool, callerFirst: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let type = fixture.types.intType
        func symbol(_ name: String) -> SymbolID {
            defineSemanticSymbol(in: fixture, kind: .function, fqName: [name])
        }
        let caller = symbol("caller"), adapter = symbol("adapter")
        let first = symbol("firstProducer"), second = symbol("secondProducer")
        func parameter(_ name: String) -> KIRParameter {
            KIRParameter(symbol: defineSemanticSymbol(in: fixture, kind: .valueParameter,
                                                      fqName: [name, "scope"]), type: type)
        }
        let adapterParam = parameter("adapter")
        let scope = arena.appendExpr(.symbolRef(adapterParam.symbol), type: type)
        let targets = [[], [first, first], [first, first, second], [first]][mode]
        let body = targets.map { target in
            KIRInstruction.call(symbol: target,
                                callee: fixture.interner.intern(target == first ? "firstProducer" : "secondProducer"),
                                arguments: [scope], result: nil, canThrow: false)
        } + [.returnUnit]
        let adapterFn = KIRFunction(symbol: adapter, name: fixture.interner.intern("adapter"),
                                    params: [adapterParam], returnType: fixture.types.unitType,
                                    body: body, isSuspend: true, isInline: false)
        let block = arena.appendExpr(.symbolRef(adapter))
        let environment = arena.appendExpr(.intLiteral(19), type: type)
        let result = arena.appendTemporary(type: fixture.types.nullableAnyType)
        func runtime(_ operation: String) -> InternedString {
            LoweringTestRuntime.callee(operation, interner: fixture.interner)
        }
        let builder = iterator ? "iterator_builder_build" : "sequence_builder_build"
        let callerFn = KIRFunction(
            symbol: caller, name: fixture.interner.intern("caller"), params: [], returnType: fixture.types.nullableAnyType,
            body: [.call(callee: runtime(builder), arguments: [block, environment], result: result, canThrow: false),
                   .returnValue(result)], isSuspend: suspendCaller, isInline: false
        )
        let producerFns = [(first, "firstProducer"), (second, "secondProducer")].map { producer, name in
            KIRFunction(symbol: producer, name: fixture.interner.intern(name), params: [parameter(name)],
                        returnType: fixture.types.unitType, body: [.returnUnit], isSuspend: true, isInline: false)
        }
        let functions = callerFirst ? [callerFn, adapterFn] + producerFns : producerFns + [adapterFn, callerFn]
        let ids = functions.map { arena.appendDecl(.function($0)) }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: ids)], arena: arena)
        let ctx = makeKIRContext(moduleName: "BuilderAdapter", interner: fixture.interner, sema: fixture.sema)
        try CoroutineLoweringPass().run(module: module, ctx: ctx)
        #expect(!ctx.diagnostics.hasError)
        func loweredSymbol(_ original: SymbolID) throws -> SymbolID {
            let wrapper = try #require(arena.function(for: original))
            let factory = try #require(kirCalls(in: wrapper.body).first {
                $0.callee == runtime("coroutine_continuation_new")
            })
            let id = try #require(factory.arguments.first)
            let value: Int64? = if case let .intLiteral(raw)? = arena.expr(id) { raw } else { nil }
            let raw = try #require(value)
            return SymbolID(rawValue: Int32(raw))
        }
        func referencedFunction(_ expression: KIRExprID) throws -> KIRFunction {
            let symbol: SymbolID? = if case let .symbolRef(id)? = arena.expr(expression) { id } else { nil }
            let id = try #require(symbol)
            return try #require(arena.function(for: id))
        }
        let callerSymbol = suspendCaller ? try loweredSymbol(caller) : caller
        let rewritten = try #require(arena.function(for: callerSymbol))
        let launches = kirCalls(in: rewritten.body).filter { $0.callee == runtime(builder + "_coro") }
        try #require(launches.count == 1)
        let launch = launches[0]
        try #require(launch.arguments.count == 3)
        #expect(launch.arguments[2] == environment && launch.result == result && !launch.canThrow)

        let loweredAdapter = try loweredSymbol(adapter)
        let entry = try referencedFunction(launch.arguments[0])
        #expect(entry.params.count == 1)
        #expect(kirCalls(to: loweredAdapter, in: entry.body).count == 1)
        #expect(arena.expr(launch.arguments[1]) == .intLiteral(Int64(loweredAdapter.rawValue)))

        let function = try #require(arena.function(for: loweredAdapter))
        let calls = kirCalls(in: function.body)
        let children = calls.filter { $0.callee == runtime("coroutine_call_direct_suspend") }
        try #require(children.count == targets.count)
        var continuations = Set<KIRExprID>()
        for (child, target) in zip(children, targets) {
            try #require(child.arguments.count == 3)
            let thunk = try referencedFunction(child.arguments[0])
            let loweredChild = try loweredSymbol(target)
            #expect(kirCalls(to: loweredChild, in: thunk.body).count == 1)
            let continuation = child.arguments[1]
            continuations.insert(continuation)
            let slots = calls.filter {
                $0.callee == runtime("coroutine_launcher_arg_set") && $0.arguments.first == continuation
            }
            try #require(slots.count == 1 && slots[0].arguments.count == 3)
            #expect(slots[0].index < child.index)
            #expect(arena.expr(slots[0].arguments[1]) == .intLiteral(0))
            #expect(slots[0].arguments[2] == scope)
        }
        #expect(continuations.count == targets.count)
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testStringEncodingRangeDefaultKeepsSelectedOverload() throws {
        let source = """
        fun byIndex(text: String): ByteArray = text.encodeToByteArray(1)
        fun byCharset(text: String, charset: Charset): ByteArray = text.encodeToByteArray(charset)
        """
        let ctx = try loweringContext(from: source, emit: .kirDump, includeStdlib: true)
        let module = try #require(ctx.kir)
        let indexed = try findKIRFunction(named: "byIndex", in: module, interner: ctx.interner)
        let charset = try findKIRFunction(named: "byCharset", in: module, interner: ctx.interner)
        let indexCallees = extractCallees(from: indexed.body, interner: ctx.interner)
        let charsetCallees = extractCallees(from: charset.body, interner: ctx.interner)
        #expect(indexCallees.contains { $0.contains("encodeToByteArray") && $0.contains("$default") })
        #expect(charsetCallees == ["encodeToByteArray"], "Callees: \(charsetCallees)")
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testCoroutineSpillPlanNeedsOnlyReachableSuspensionTransitions() {
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let retained = arena.appendExpr(.intLiteral(7))
        let result = arena.appendTemporary()
        let callee = StringInterner().intern("suspendCall")
        let value = KIRInstruction.constValue(result: retained, value: .intLiteral(7))
        let call = KIRInstruction.call(callee: callee, arguments: [], result: result, canThrow: false)
        let pass = CoroutineLoweringPass()
        func plan(_ body: [KIRInstruction]) -> CoroutineLoweringPass.SuspendLoweringPlan {
            pass.analyzeSuspendLoweringPlan(
                originalBody: body, module: module,
                suspendFunctionSymbols: [], suspendFunctionNames: [], runtimeSuspendCallNames: [callee]
            )
        }
        let ordinary: [KIRInstruction] = [value, .returnValue(retained)]
        let dead: [KIRInstruction] = [
            value, .jump(20), .label(10), call, .returnValue(result),
            .label(20), .returnValue(retained),
        ]
        for body in [[], ordinary, dead] {
            let analyzed = plan(body)
            #expect(analyzed.transitionsByResumeLabel.isEmpty)
            #expect(analyzed.spillPlan.slotByExpr.isEmpty)
            #expect(analyzed.spillPlan.exprsByTransitionSource.isEmpty)
            #expect(!analyzed.stateBlocks.isEmpty)
            #expect(!analyzed.stateBlocks.flatMap(\.instructions).contains { $0.instruction == call })
        }
        let terminal = plan([value, call])
        #expect(terminal.transitionsByResumeLabel.isEmpty)
        #expect(terminal.spillPlan.slotByExpr.isEmpty)
        #expect(terminal.stateBlocks.flatMap(\.instructions).map(\.instruction) == [value, call])

        let reachable = [value, call, KIRInstruction.returnValue(retained)]
        let analyzed = plan(reachable)
        #expect(analyzed.transitionsByResumeLabel.count == 1)
        #expect(analyzed.spillPlan.exprsByTransitionSource == [1: [retained]])
        #expect(analyzed.spillPlan.slotByExpr == [retained: 0])
        #expect(!analyzed.spillPlan.slotByExpr.keys.contains(result))
    }

    @Test
    func testCoroutineSpillRowsExcludeOwnResultButKeepEarlierResults() {
        let first = KIRExprID(rawValue: 9)
        let second = KIRExprID(rawValue: 2)
        let shared = KIRExprID(rawValue: 7)
        let ignored = KIRExprID(rawValue: 1)
        let callee = StringInterner().intern("suspendCall")
        func transition(_ index: Int, _ result: KIRExprID?) -> CoroutineLoweringPass.SuspendTransition {
            .init(sourceInstructionIndex: index, suspendingInstructionCallInfo: .init(
                symbol: nil, callee: callee, arguments: [], result: result, canThrow: false,
                thrownResult: nil, isVirtual: false, isSuperCall: false, originalInstruction: .returnUnit
            ))
        }
        let plan = CoroutineLoweringPass().buildSpillPlan(
            transitionSourceIndexes: [5, 9, 12, 15],
            liveOutByInstruction: [
                5: [first, shared, second], 9: [first, second],
                15: [shared], 77: [ignored],
            ],
            transitionsByResumeLabel: [
                1: transition(5, first),
                2: transition(9, second),
                3: transition(12, nil),
                4: transition(15, ignored),
            ]
        )
        #expect(plan.exprsByTransitionSource == [5: [second, shared], 9: [first], 12: [], 15: [shared]])
        #expect(plan.slotByExpr == [second: 0, shared: 1, first: 2])
        let empty = CoroutineLoweringPass().buildSpillPlan(
            transitionSourceIndexes: [], liveOutByInstruction: [77: [ignored]], transitionsByResumeLabel: [:]
        )
        #expect(empty.exprsByTransitionSource.isEmpty)
        #expect(empty.slotByExpr.isEmpty)
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testCoroutineCFGPreservesOrdinaryFallthroughAcrossManyBlocks() throws {
        let labels = (1 ... 80).map(Int32.init)
        let body: [KIRInstruction] = labels.map { .label($0) } + [.returnUnit]
        let blocks = try #require(CoroutineLoweringPass().leanControlFlowBlocks(body))
        #expect(blocks.count == labels.count)
        #expect(blocks.flatMap(\.instructions).map(\.instruction) == body)
        for (index, block) in blocks.enumerated() {
            #expect(block.successors == (index + 1 < labels.count ? [index + 1] : []))
        }
    }
}
