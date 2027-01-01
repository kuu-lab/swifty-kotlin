@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowArgumentClosureLoweringTests {

    @Test(arguments: ["kk_array_set", "kk_coroutine_launcher_arg_set"], [(false, false), (false, true), (true, false), (true, true)])
    func loweringSeedsCallbackSymbolsThroughProducersAndContainerWrites(
        containerWriteCallee: String, mode: (Bool, Bool)
    ) throws {
        let (virtual, overwrite) = mode
        let (rewritten, interner) = try lowerContainerSeededGraph(
            writeCallee: containerWriteCallee, virtualProducer: virtual, overwriteProducer: overwrite
        )
        #expect(containsFlowEmitBridge(rewritten, interner: interner) == !overwrite)
    }

    @Test(arguments: ["kk_array_set", "kk_coroutine_launcher_arg_set", "writeOpaque"])
    func reverseCopyChainPreservesTheCallbackSeedAndContainerWriteRules(writeCallee: String) throws {
        let (rewritten, interner) = try lowerContainerSeededGraph(
            writeCallee: writeCallee, reverseCopyChain: true
        )
        #expect(containsFlowEmitBridge(rewritten, interner: interner) == (writeCallee != "writeOpaque"))
    }

    @Test
    func loweringDoesNotSeedThroughOrdinaryThreeArgumentWrites() throws {
        let (rewritten, interner) = try lowerContainerSeededGraph(writeCallee: "writeOpaque")
        #expect(!containsFlowEmitBridge(rewritten, interner: interner))
    }

    @Test
    func loweringDoesNotSeedAnUnrelatedProducerWithoutFlowArguments() throws {
        let (rewritten, interner) = try lowerContainerSeededGraph(
            writeCallee: "kk_array_set", seedCallee: "ordinaryCall"
        )
        #expect(!containsFlowEmitBridge(rewritten, interner: interner))
    }

    private func containsFlowEmitBridge(_ function: KIRFunction, interner: StringInterner) -> Bool {
        let bridge = interner.intern("kk_flow_emit")
        return function.body.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return callee == bridge
        }
    }

    private func lowerContainerSeededGraph(
        writeCallee: String, seedCallee: String = "flow", reverseCopyChain: Bool = false,
        virtualProducer: Bool = false, overwriteProducer: Bool = false
    ) throws -> (KIRFunction, StringInterner) {
        let interner = StringInterner()
        let arena = KIRArena()
        let callbackSymbol = SymbolID(rawValue: 20)
        let callbackName = interner.intern("seededCallback")
        let callbackSymbolExpr = arena.appendTemporary()
        let producedCallback = arena.appendTemporary()
        let callbackAlias = arena.appendTemporary()
        let container = arena.appendTemporary()
        let containerAlias = arena.appendTemporary()
        let flowHandle = arena.appendTemporary()
        let zero = arena.appendExpr(.intLiteral(0))
        let emitted = arena.appendExpr(.intLiteral(7))

        var callbackInput = callbackSymbolExpr
        var reverseCopies: [KIRInstruction] = []
        if reverseCopyChain {
            let firstAlias = arena.appendTemporary()
            let secondAlias = arena.appendTemporary()
            reverseCopies = [
                .copy(from: firstAlias, to: secondAlias),
                .copy(from: callbackSymbolExpr, to: firstAlias),
            ]
            callbackInput = secondAlias
        }
        let producer: KIRInstruction = virtualProducer
            ? .virtualCall(callee: interner.intern("produceCallback"), receiver: callbackInput, arguments: [],
                           result: producedCallback, canThrow: false, dispatch: .vtable(slot: 0))
            : .call(callee: interner.intern("produceCallback"), arguments: [callbackInput],
                    result: producedCallback, canThrow: false)
        let overwrite: [KIRInstruction] = overwriteProducer
            ? [.call(callee: interner.intern("replaceCallback"), arguments: [], result: producedCallback, canThrow: false)] : []
        let ownerBody: [KIRInstruction] = reverseCopies + [
            .constValue(result: callbackSymbolExpr, value: .symbolRef(callbackSymbol)), producer,
        ] + overwrite + [
            .copy(from: producedCallback, to: callbackAlias),
            .call(callee: interner.intern(writeCallee), arguments: [container, zero, callbackAlias],
                  result: nil, canThrow: false),
            .copy(from: container, to: containerAlias),
            .call(callee: interner.intern(seedCallee), arguments: [containerAlias],
                  result: flowHandle, canThrow: false),
            .returnUnit,
        ]
        let callbackBody: [KIRInstruction] = [
            .call(callee: interner.intern("emit"), arguments: [emitted], result: nil, canThrow: false),
            .returnUnit,
        ]
        let ownerID = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("owner"), params: [],
            returnType: TypeSystem().unitType, body: ownerBody, isSuspend: true, isInline: false
        )))
        let callbackID = arena.appendDecl(.function(KIRFunction(
            symbol: callbackSymbol, name: callbackName, params: [],
            returnType: TypeSystem().unitType, body: callbackBody, isSuspend: true, isInline: false
        )))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [ownerID, callbackID])],
            arena: arena
        )

        CoroutineLoweringPass().lowerFlowExpressions(module: module, ctx: makeKIRContext(interner: interner))
        guard case let .function(function)? = arena.decl(callbackID) else {
            Issue.record("Expected the callback function declaration")
            throw FlowArgumentClosureTestError.missingCallback
        }
        return (function, interner)
    }

    private enum FlowArgumentClosureTestError: Error {
        case missingCallback
    }
}

@Suite(.serialized)
struct FlowBuilderRewriteLoweringTests {
    @Test
    func builderScopeDiscoveryUsesFinalSymbolWritesAndOriginalCallOrder() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let flow = interner.intern("flow"), emit = interner.intern("emit")
        let runtimeEmit = LoweringTestRuntime.callee("flow_emit", interner: interner)
        let fresh = arena.appendTemporary()
        let late = arena.appendTemporary(), virtual = arena.appendTemporary()
        let copySource = arena.appendTemporary(), copied = arena.appendTemporary()
        let wrong = arena.appendTemporary(), unrelated = arena.appendTemporary()
        let payload = arena.appendExpr(.intLiteral(1))
        let selected = SymbolID(rawValue: 201), stale = SymbolID(rawValue: 202)
        let virtualTarget = SymbolID(rawValue: 203), copyTarget = SymbolID(rawValue: 204)
        let caller: [KIRInstruction] = [
            .call(callee: flow, arguments: [late], result: nil, canThrow: false),
            .virtualCall(callee: flow, receiver: payload, arguments: [virtual], result: nil,
                         canThrow: false, dispatch: .vtable(slot: 0)),
            .call(callee: flow, arguments: [late], result: nil, canThrow: false),
            .call(callee: flow, arguments: [fresh], result: nil, canThrow: false),
            .call(callee: flow, arguments: [wrong, payload], result: nil, canThrow: false),
            .call(callee: interner.intern("other"), arguments: [unrelated], result: nil, canThrow: false),
            .constValue(result: late, value: .symbolRef(stale)),
            .constValue(result: late, value: .symbolRef(selected)),
            .constValue(result: virtual, value: .symbolRef(virtualTarget)),
            .constValue(result: copySource, value: .symbolRef(copyTarget)),
            .copy(from: copySource, to: copied),
            .call(callee: flow, arguments: [copied], result: nil, canThrow: false),
        ]
        func function(_ symbol: SymbolID, _ name: String, _ body: [KIRInstruction]) -> KIRDeclID {
            arena.appendDecl(.function(KIRFunction(symbol: symbol, name: interner.intern(name),
                params: [], returnType: .invalid, body: body + [.returnUnit], isSuspend: false, isInline: false)))
        }
        _ = function(SymbolID(rawValue: 200), "caller", caller)
        let foreign = SymbolID(rawValue: 209)
        _ = function(SymbolID(rawValue: 210), "unrelatedCaller", [
            .constValue(result: late, value: .symbolRef(foreign)),
            .call(callee: flow, arguments: [late, payload], result: nil, canThrow: false),
            .virtualCall(callee: flow, receiver: payload, arguments: [], result: nil,
                         canThrow: false, dispatch: .vtable(slot: 0)),
        ])
        let probes: [(SymbolID, String, Bool)] = [
            (foreign, "foreign", false),
            (selected, "selected", true), (stale, "stale", false),
            (virtualTarget, "virtualTarget", true), (copyTarget, "copyTarget", false),
            (SymbolID(rawValue: 205), "kk_lambda_\(copied.rawValue)", true),
            (SymbolID(rawValue: 206), "kk_lambda_\(wrong.rawValue)", false),
            (SymbolID(rawValue: 207), "kk_lambda_\(unrelated.rawValue)", false),
            (SymbolID(rawValue: 208), "kk_lambda_\(late.rawValue)", true),
        ]
        let ids = probes.map { symbol, name, _ in
            function(symbol, name, [.call(callee: emit, arguments: [payload], result: nil, canThrow: false)])
        }
        try FlowLoweringPass().run(module: KIRModule(files: [], arena: arena), ctx: makeKIRContext(interner: interner))
        let interned = interner.snapshotValues()
        let virtualFallback = try #require(interned.firstIndex(of: "kk_lambda_\(virtual.rawValue)"))
        let freshFallback = try #require(interned.firstIndex(of: "kk_lambda_\(fresh.rawValue)"))
        #expect(virtualFallback < freshFallback)
        for (id, probe) in zip(ids, probes) {
            let lowered = try #require(arena.decl(id)?.function)
            let calls = loweringCalls(in: lowered.body)
            #expect(calls.map(\.callee) == [probe.2 ? runtimeEmit : emit])
        }
    }

    @Test(arguments: [
        ("import kotlinx.coroutines.flow.flow as makeFlow", "makeFlow", true),
        ("", "kotlinx.coroutines.flow.flow", true),
        ("import kotlinx.coroutines.flow.flow", "flow", false),
    ])
    func selectedColdFlowBuilderPreservesItsCaptureContinuation(
        header: String, callee: String, selected: Bool
    ) throws {
        let ctx = try kirContext(from: """
        \(header)
        fun consume(value: Int) {}
        fun probe(value: Int): Any = \(callee)<Int> { consume(value) }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let bridge = try loweringRuntimeABI("flow_create")
        let bridgeName = ctx.interner.intern(bridge.name)
        let raw = try findKIRFunction(named: "probe", in: module, interner: ctx.interner)
        let rawCalls = loweringCalls(in: raw.body).filter {
            $0.callee == (selected ? bridgeName : ctx.interner.intern("flow"))
        }
        try #require(rawCalls.count == 1)
        #expect(rawCalls[0].arguments.count == 1)
        if selected {
            let symbol = try #require(rawCalls[0].symbol)
            #expect(sema.symbols.symbol(symbol)?.fqName.map(ctx.interner.resolve) ==
                    ["kotlinx", "coroutines", "flow", "flow"])
            #expect(sema.symbols.externalLinkName(for: symbol) == bridge.name)
        } else {
            #expect(rawCalls[0].symbol == nil)
        }

        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
        let lowered = try #require(ctx.kir)
        let function = try findKIRFunction(named: "probe", in: lowered, interner: ctx.interner)
        let call = try requireLoweringRuntimeCall(bridge, in: function.body, interner: ctx.interner)
        try #require(call.arguments.count == 2)
        let continuation = call.arguments[1]
        let calls = loweringCalls(in: function.body)
        let factory = LoweringTestRuntime.callee("coroutine_continuation_new", interner: ctx.interner)
        let capture = LoweringTestRuntime.callee("coroutine_launcher_arg_set", interner: ctx.interner)
        #expect(calls.contains { $0.callee == factory && $0.result == continuation })
        let slots = calls.filter { $0.callee == capture && $0.arguments.first == continuation }
        try #require(slots.count == 1 && slots[0].arguments.count == 3)
        #expect(lowered.arena.expr(slots[0].arguments[1]) == .intLiteral(0))
    }

    @Test
    func ordinaryFlowLookalikeDoesNotUseColdFlowBridge() throws {
        let ctx = try kirContext(from: """
        fun flow(block: () -> Int): Int = block()
        fun probe(): Int = flow { 41 }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let selected = try #require(sema.symbols.lookup(fqName: ["flow"].map(ctx.interner.intern)))
        let raw = try #require(ctx.kir)
        let rawBody = try findKIRFunctionBody(named: "probe", in: raw, interner: ctx.interner)
        #expect(loweringCalls(in: rawBody).contains { $0.symbol == selected && $0.arguments.count == 1 })
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let function = try findKIRFunction(named: "probe", in: module, interner: ctx.interner)
        let calls = loweringCalls(in: function.body)
        let bridgeName = ctx.interner.intern(try loweringRuntimeABI("flow_create").name)
        #expect(!calls.contains { $0.callee == bridgeName })
    }

    @Test(arguments: [1, 2])
    func unselectedRawColdFlowCallIsNotInventedAsBuilder(argumentCount: Int) throws {
        let output = rewrite(callee: "kk_flow_create", symbol: nil,
                             argumentCount: argumentCount, hasResult: true)
        let call = try #require(output.instructions.first { isCall($0) })
        #expect(callArgumentCount(call) == argumentCount)
        #expect(output.flowExprIDs.isEmpty)
    }

    @Test
    func rawColdFlowLinkWithoutCallableContractIsNotAdmitted() throws {
        let output = rewrite(
            callee: "kk_flow_create",
            symbol: SymbolSetup(flags: [.synthetic], externalLink: "kk_flow_create"),
            argumentCount: 1, hasResult: true
        )
        let call = try #require(output.instructions.first { isCall($0) })
        #expect(callArgumentCount(call) == 1)
        #expect(output.flowExprIDs.isEmpty)
    }

    @Test
    func unresolvedFlowBuilderAddsEnvironmentAndTracksItsResult() throws {
        let output = rewrite(callee: "flow", symbol: nil, argumentCount: 1, hasResult: true)
        let call = try #require(output.instructions.first { isCall($0) })
        assertRewritten(call, output: output, bridge: "kk_flow_create", argumentCount: 2)
        let result = try #require(output.result)
        #expect(output.flowExprIDs == [result.rawValue])
    }

    @Test(arguments: [
        ("channelFlow", "kk_channel_flow_create"),
        ("callbackFlow", "kk_callback_flow_create"),
    ])
    func exactExternalLinkSelectsItsProducerBridge(callee: String, bridge: String) throws {
        let output = rewrite(
            callee: callee,
            symbol: SymbolSetup(flags: [.importedLibrary], externalLink: bridge),
            argumentCount: 1,
            hasResult: true
        )
        let call = try #require(output.instructions.first { isCall($0) })
        assertRewritten(call, output: output, bridge: bridge, argumentCount: 2)
        let result = try #require(output.result)
        #expect(output.flowExprIDs == [result.rawValue])
    }

    @Test
    func sourceShadowKeepsItsOwnSameNamedFunction() throws {
        let output = rewrite(
            callee: "channelFlow",
            symbol: SymbolSetup(flags: [], externalLink: nil),
            argumentCount: 1,
            hasResult: true
        )
        let call = try #require(output.instructions.first { isCall($0) })
        #expect(callCallee(call, interner: output.interner) == "channelFlow")
        #expect(callArgumentCount(call) == 1)
        #expect(output.flowExprIDs.isEmpty)
    }

    @Test
    func unresolvedProducerBuilderDoesNotAssumeAStdlibLink() throws {
        let output = rewrite(callee: "callbackFlow", symbol: nil, argumentCount: 1, hasResult: true)
        let call = try #require(output.instructions.first { isCall($0) })
        #expect(callCallee(call, interner: output.interner) == "callbackFlow")
        #expect(callArgumentCount(call) == 1)
        #expect(output.flowExprIDs.isEmpty)
    }

    @Test(arguments: [
        ("channelFlow", "kk_callback_flow_create"),
        ("callbackFlow", "kk_channel_flow_create"),
    ])
    func mismatchedExternalLinkDoesNotSelectAProducerBridge(callee: String, externalLink: String) throws {
        let output = rewrite(
            callee: callee,
            symbol: SymbolSetup(flags: [.importedLibrary], externalLink: externalLink),
            argumentCount: 1,
            hasResult: true
        )
        let call = try #require(output.instructions.first { isCall($0) })
        #expect(callCallee(call, interner: output.interner) == callee)
        #expect(callArgumentCount(call) == 1)
        #expect(output.flowExprIDs.isEmpty)
    }

    @Test(arguments: [0, 2])
    func flowBuilderRequiresOneArgument(argumentCount: Int) throws {
        let output = rewrite(callee: "flow", symbol: nil, argumentCount: argumentCount, hasResult: true)
        let call = try #require(output.instructions.first { isCall($0) })
        #expect(callCallee(call, interner: output.interner) == "flow")
        #expect(callArgumentCount(call) == argumentCount)
        #expect(output.flowExprIDs.isEmpty)
    }

    @Test
    func oneArgumentRuntimeBridgeGetsItsMissingEnvironmentSlot() throws {
        let output = rewrite(callee: "kk_channel_flow_create", symbol: nil, argumentCount: 1, hasResult: true)
        let call = try #require(output.instructions.first { isCall($0) })
        assertRewritten(call, output: output, bridge: "kk_channel_flow_create", argumentCount: 2)
        let result = try #require(output.result)
        #expect(output.flowExprIDs == [result.rawValue])
    }

    @Test
    func completeRuntimeBridgeCallAndWrongSourceArityRemainUnchanged() throws {
        let directBridge = rewrite(
            callee: "kk_callback_flow_create", symbol: nil, argumentCount: 2, hasResult: true
        )
        let bridgeCall = try #require(directBridge.instructions.first { isCall($0) })
        #expect(callCallee(bridgeCall, interner: directBridge.interner) == "kk_callback_flow_create")
        #expect(callArgumentCount(bridgeCall) == 2)
        #expect(directBridge.flowExprIDs.isEmpty)

        let sourceBuilder = rewrite(
            callee: "channelFlow",
            symbol: SymbolSetup(flags: [.importedLibrary], externalLink: "kk_channel_flow_create"),
            argumentCount: 2,
            hasResult: true
        )
        let sourceCall = try #require(sourceBuilder.instructions.first { isCall($0) })
        #expect(callCallee(sourceCall, interner: sourceBuilder.interner) == "channelFlow")
        #expect(callArgumentCount(sourceCall) == 2)
        #expect(sourceBuilder.flowExprIDs.isEmpty)
    }

    @Test
    func resultTrackingRequiresAResultSlot() throws {
        let output = rewrite(callee: "flow", symbol: nil, argumentCount: 1, hasResult: false)
        let call = try #require(output.instructions.first { isCall($0) })
        assertRewritten(call, output: output, bridge: "kk_flow_create", argumentCount: 2)
        #expect(output.result == nil)
        #expect(output.flowExprIDs.isEmpty)
    }

    @Test
    func sourceBackedSyntheticFlowDeclarationIsNotRewrittenAsAnIntrinsic() throws {
        let output = rewrite(
            callee: "flow",
            symbol: SymbolSetup(flags: [.synthetic, .importedLibrary], externalLink: nil),
            argumentCount: 1,
            hasResult: true
        )
        let call = try #require(output.instructions.first { isCall($0) })
        #expect(callCallee(call, interner: output.interner) == "flow")
        #expect(output.flowExprIDs.isEmpty)
    }

    @Test
    func realFlowSourceShadowKeepsItsOwnFunction() throws {
        let output = rewrite(
            callee: "flow",
            symbol: SymbolSetup(flags: [], externalLink: nil),
            argumentCount: 1,
            hasResult: true
        )
        let call = try #require(output.instructions.first { isCall($0) })
        #expect(callCallee(call, interner: output.interner) == "flow")
        #expect(output.flowExprIDs.isEmpty)
    }

    @Test
    func syntheticUnbackedFlowStubUsesTheRuntimeBuilder() throws {
        let output = rewrite(
            callee: "flow",
            symbol: SymbolSetup(flags: [.synthetic], externalLink: nil),
            argumentCount: 1,
            hasResult: true
        )
        let call = try #require(output.instructions.first { isCall($0) })
        assertRewritten(call, output: output, bridge: "kk_flow_create", argumentCount: 2)
        let result = try #require(output.result)
        #expect(output.flowExprIDs == [result.rawValue])
    }

    private struct SymbolSetup {
        var flags: SymbolFlags
        var externalLink: String?
    }

    private struct Output {
        var instructions: [KIRInstruction]
        var flowExprIDs: Set<Int32>
        var result: KIRExprID?
        var interner: StringInterner
    }

    private func rewrite(
        callee: String,
        symbol symbolSetup: SymbolSetup?,
        argumentCount: Int,
        hasResult: Bool
    ) -> Output {
        let (sema, symbols, types, interner) = makeSemaModule()
        let symbol = symbolSetup.map { setup in
            let symbol = symbols.define(
                kind: .function,
                name: interner.intern(callee),
                fqName: [interner.intern(callee)],
                declSite: nil,
                visibility: .public,
                flags: setup.flags
            )
            if let externalLink = setup.externalLink {
                symbols.setExternalLinkName(externalLink, for: symbol)
            }
            return symbol
        }

        let arena = KIRArena()
        let arguments = (0..<argumentCount).map { _ in
            arena.appendTemporary(type: types.anyType)
        }
        let result = hasResult ? arena.appendTemporary(type: types.anyType) : nil
        let body: [KIRInstruction] = [
            .call(
                symbol: symbol,
                callee: interner.intern(callee),
                arguments: arguments,
                result: result,
                canThrow: true
            ),
        ]
        let module = KIRModule(files: [], arena: arena)
        var flowExprIDs: Set<Int32> = []
        var remainingConsumes: [Int32: Int] = [:]
        let rewritten = CoroutineLoweringPass().rewriteFlowInstructions(
            originalBody: body,
            originalLocations: [],
            module: module,
            ctx: makeKIRContext(interner: interner, sema: sema),
            flowExprIDs: &flowExprIDs,
            remainingConsumes: &remainingConsumes,
            symbolByExprRaw: [:],
            names: names(interner: interner),
            isFlowScopeFunction: false
        )
        return Output(
            instructions: rewritten.instructions,
            flowExprIDs: flowExprIDs,
            result: result,
            interner: interner
        )
    }

    private func names(interner: StringInterner) -> FlowLoweringNames {
        FlowLoweringNames(
            flow: interner.intern("flow"),
            emit: interner.intern("emit"),
            collect: interner.intern("collect"),
            collectLatest: interner.intern("collectLatest"),
            map: interner.intern("map"),
            filter: interner.intern("filter"),
            take: interner.intern("take"),
            transform: interner.intern("transform"),
            single: interner.intern("single"),
            takeWhile: interner.intern("takeWhile"),
            dropWhile: interner.intern("dropWhile"),
            flatMapConcat: interner.intern("flatMapConcat"),
            flatMapMerge: interner.intern("flatMapMerge"),
            flatMapLatest: interner.intern("flatMapLatest"),
            combine: interner.intern("combine"),
            zip: interner.intern("zip"),
            merge: interner.intern("merge"),
            buffer: interner.intern("buffer"),
            conflate: interner.intern("conflate"),
            flowOn: interner.intern("flowOn"),
            debounce: interner.intern("debounce"),
            sample: interner.intern("sample"),
            catchHandler: interner.intern("catch"),
            retry: interner.intern("retry"),
            retryWhen: interner.intern("retryWhen"),
            toList: interner.intern("toList"),
            first: interner.intern("first"),
            kkFlowCreate: interner.intern("kk_flow_create"),
            kkFlowEmit: interner.intern("kk_flow_emit"),
            kkFlowCollect: interner.intern("kk_flow_collect"),
            kkFlowCollectLatest: interner.intern("__kk_flow_collectLatest"),
            kkFlowRetain: interner.intern("__kk_flow_retain"),
            kkFlowRelease: interner.intern("__kk_flow_release"),
            kkFlowToList: interner.intern("__kk_flow_to_list"),
            kkFlowFirst: interner.intern("__kk_flow_first"),
            kkFlowSingle: interner.intern("__kk_flow_single"),
            kkFlowZip: interner.intern("__kk_flow_zip"),
            kkFlowCombine: interner.intern("__kk_flow_combine"),
            kkFlowMerge: interner.intern("__kk_flow_merge"),
            kkFlowFlatMapConcat: interner.intern("__kk_flow_flat_map_concat"),
            kkFlowFlatMapMerge: interner.intern("__kk_flow_flat_map_merge"),
            kkFlowFlatMapLatest: interner.intern("__kk_flow_flat_map_latest")
        )
    }

    private func isCall(_ instruction: KIRInstruction) -> Bool {
        if case .call = instruction { return true }
        return false
    }

    private func callCallee(_ instruction: KIRInstruction, interner: StringInterner) -> String? {
        guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
        return interner.resolve(callee)
    }

    private func callArgumentCount(_ instruction: KIRInstruction) -> Int? {
        guard case let .call(_, _, arguments, _, _, _, _, _) = instruction else { return nil }
        return arguments.count
    }

    private func assertRewritten(
        _ instruction: KIRInstruction,
        output: Output,
        bridge: String,
        argumentCount: Int
    ) {
        guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction else {
            Issue.record("expected a lowered call")
            return
        }
        #expect(output.interner.resolve(callee) == bridge)
        #expect(arguments.count == argumentCount)
        #expect(!canThrow)
        guard let environment = arguments.last else {
            Issue.record("expected the appended environment argument")
            return
        }
        let hasZeroEnvironment = output.instructions.contains { instruction in
            guard case let .constValue(result, value) = instruction else { return false }
            guard result == environment, case .intLiteral(0) = value else { return false }
            return true
        }
        guard hasZeroEnvironment else {
            Issue.record("expected the appended environment argument to be zero")
            return
        }
    }
}
