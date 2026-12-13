@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct FlowBuilderRewriteLoweringTests {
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
