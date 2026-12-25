@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowHandleConsumePlanTests {
    enum OwnershipTagStorage: CaseIterable, Sendable {
        case direct, stable, repeated, conflicting, overwritten, emit, retired, unknown
    }

    @Test(arguments: OwnershipTagStorage.allCases)
    func ownedFlowInferenceUsesTheSameIntegerTagEvidence(storage: OwnershipTagStorage) {
        let interner = StringInterner()
        let arena = KIRArena()
        let zero = arena.appendExpr(.intLiteral(0))
        let root = arena.appendTemporary()
        let mapTag = RuntimeFlowTag.map.rawValue
        let tag = storage == .direct ? arena.appendExpr(.intLiteral(mapTag)) : arena.appendTemporary()
        var prefix: [KIRInstruction] = []
        switch storage {
        case .direct, .unknown:
            break
        case .stable:
            prefix.append(.constValue(result: tag, value: .intLiteral(mapTag)))
        case .repeated:
            prefix.append(.constValue(result: tag, value: .intLiteral(mapTag)))
            prefix.append(.constValue(result: tag, value: .intLiteral(mapTag)))
        case .conflicting:
            prefix.append(.constValue(result: tag, value: .intLiteral(mapTag)))
            prefix.append(.constValue(result: tag, value: .intLiteral(RuntimeFlowTag.filter.rawValue)))
        case .overwritten:
            prefix.append(.constValue(result: tag, value: .intLiteral(mapTag)))
            prefix.append(.copy(from: zero, to: tag))
        case .emit:
            prefix.append(.constValue(result: tag, value: .intLiteral(RuntimeFlowTag.emit.rawValue)))
        case .retired:
            prefix.append(.constValue(result: tag, value: .intLiteral(9)))
        }
        let expectedFresh = storage == .direct || storage == .stable || storage == .repeated
        let call = KIRInstruction.call(
            callee: interner.intern("kk_flow_emit"), arguments: [zero, zero, tag],
            result: root, canThrow: false
        )
        let symbol = SymbolID(rawValue: 211)
        let decl = arena.appendDecl(.function(KIRFunction(
            symbol: symbol, name: interner.intern("taggedFactory"), params: [],
            returnType: .invalid, body: prefix + [call, .returnValue(root)],
            isSuspend: false, isInline: false
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let pass = CoroutineLoweringPass()
        let ctx = makeKIRContext(interner: interner)
        #expect(pass.freshFlowFunctions(module: module, ctx: ctx).contains(symbol) == expectedFresh)

        var ownedBody = KIRLoweringEmitContext()
        for instruction in prefix { ownedBody.append(instruction) }
        ownedBody.append(call)
        ownedBody.append(.call(callee: interner.intern("collect"), arguments: [root], result: nil, canThrow: false))
        ownedBody.append(.returnUnit)
        let cleaned = pass.cleanUpOwnedFlows(ownedBody, module: module, ctx: ctx, freshFunctions: [])
        let hasRelease = cleaned.instructions.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return interner.resolve(callee) == "__kk_flow_release"
        }
        #expect(hasRelease == expectedFresh)
    }

    @Test
    func releasesOwnedHandleOnlyAfterItsFinalConsume() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let handle = arena.appendTemporary()
        let collector = arena.appendExpr(.intLiteral(0))
        let collect = KIRInstruction.call(
            callee: interner.intern("collect"), arguments: [handle, collector],
            result: nil, canThrow: true
        )

        let result = rewrite(
            body: [collect, collect], handle: handle, consumeCount: 2,
            symbolByExprRaw: [:], arena: arena, interner: interner
        )
        let collectIndices = result.output.instructions.enumerated().compactMap { index, instruction -> Int? in
            guard case .call(_, result.names.kkFlowCollect, _, _, _, _, _, _) = instruction else { return nil }
            return index
        }
        let releaseIndices = result.output.instructions.enumerated().compactMap { index, instruction -> Int? in
            guard case .call(_, result.names.kkFlowRelease, _, _, _, _, _, _) = instruction else { return nil }
            return index
        }

        #expect(collectIndices.count == 2)
        #expect(releaseIndices.count == 1)
        #expect(releaseIndices[0] > collectIndices[1])
        #expect(result.remainingConsumes[handle.rawValue] == 0)
    }

    @Test
    func keepsFinalOwnedHandleWhenItIsLiveAfterConsume() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let handle = arena.appendTemporary()
        let collector = arena.appendExpr(.intLiteral(0))
        let body: [KIRInstruction] = [
            .call(callee: interner.intern("collect"), arguments: [handle, collector], result: nil, canThrow: true),
            .storeGlobal(value: handle, symbol: SymbolID(rawValue: 2)),
        ]

        let result = rewrite(
            body: body, handle: handle, consumeCount: 1,
            symbolByExprRaw: [:], arena: arena, interner: interner
        )

        #expect(result.remainingConsumes[handle.rawValue] == 0)
        #expect(!result.output.instructions.contains { instruction in
            if case .call(_, result.names.kkFlowRelease, _, _, _, _, _, _) = instruction { return true }
            return false
        })
    }

    @Test
    func retainsBorrowedHandleForEveryThrowingConsume() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let handle = arena.appendExpr(.symbolRef(SymbolID(rawValue: 99)))
        let collector = arena.appendExpr(.intLiteral(0))
        let thrown = arena.appendTemporary()
        let collect = KIRInstruction.call(
            callee: interner.intern("collect"), arguments: [handle, collector],
            result: nil, canThrow: true, thrownResult: thrown
        )

        let result = rewrite(
            body: [collect, collect], handle: handle, consumeCount: 2,
            symbolByExprRaw: [:], arena: arena, interner: interner
        )
        var retainIndices: [Int] = []
        var collectIndices: [Int] = []
        var releaseIndices: [Int] = []
        var retainedHandles: [KIRExprID] = []
        var releasedHandles: [KIRExprID] = []
        for (index, instruction) in result.output.instructions.enumerated() {
            guard case let .call(_, callee, arguments, callResult, canThrow, thrownResult, _, _) = instruction else { continue }
            if callee == result.names.kkFlowRetain {
                retainIndices.append(index)
                if let callResult { retainedHandles.append(callResult) }
            } else if callee == result.names.kkFlowCollect {
                collectIndices.append(index)
                #expect(canThrow)
                #expect(thrownResult == thrown)
            } else if callee == result.names.kkFlowRelease {
                releaseIndices.append(index)
                if let released = arguments.first { releasedHandles.append(released) }
                #expect(arguments.first != handle)
            }
        }

        #expect(retainIndices.count == 2)
        #expect(collectIndices.count == 2)
        #expect(releaseIndices.count == 2)
        #expect(retainedHandles.count == 2)
        #expect(retainedHandles[0] != retainedHandles[1])
        #expect(releasedHandles == retainedHandles)
        for index in 0..<2 {
            #expect(retainIndices[index] < collectIndices[index])
            #expect(collectIndices[index] < releaseIndices[index])
        }
        #expect(result.remainingConsumes[handle.rawValue] == 2)
    }

    private func rewrite(
        body: [KIRInstruction],
        handle: KIRExprID,
        consumeCount: Int,
        symbolByExprRaw: [Int32: SymbolID],
        arena: KIRArena,
        interner: StringInterner
    ) -> (output: KIRLoweringEmitContext, remainingConsumes: [Int32: Int], names: FlowLoweringNames) {
        let names = FlowLoweringNames(
            flow: interner.intern("flow"), emit: interner.intern("emit"),
            collect: interner.intern("collect"), collectLatest: interner.intern("collectLatest"),
            map: interner.intern("map"), filter: interner.intern("filter"),
            take: interner.intern("take"), transform: interner.intern("transform"),
            single: interner.intern("single"), takeWhile: interner.intern("takeWhile"),
            dropWhile: interner.intern("dropWhile"), flatMapConcat: interner.intern("flatMapConcat"),
            flatMapMerge: interner.intern("flatMapMerge"), flatMapLatest: interner.intern("flatMapLatest"),
            combine: interner.intern("combine"), zip: interner.intern("zip"),
            merge: interner.intern("merge"), buffer: interner.intern("buffer"),
            conflate: interner.intern("conflate"), flowOn: interner.intern("flowOn"),
            debounce: interner.intern("debounce"), sample: interner.intern("sample"),
            catchHandler: interner.intern("catch"), retry: interner.intern("retry"),
            retryWhen: interner.intern("retryWhen"), toList: interner.intern("toList"),
            first: interner.intern("first"),
            kkFlowCreate: LoweringTestRuntime.callee("flow_create", interner: interner),
            kkFlowEmit: LoweringTestRuntime.callee("flow_emit", interner: interner),
            kkFlowCollect: LoweringTestRuntime.callee("flow_collect", interner: interner),
            kkFlowCollectLatest: LoweringTestRuntime.callee("flow_collectLatest", interner: interner),
            kkFlowRetain: LoweringTestRuntime.callee("flow_retain", interner: interner),
            kkFlowRelease: LoweringTestRuntime.callee("flow_release", interner: interner),
            kkFlowToList: LoweringTestRuntime.callee("flow_to_list", interner: interner),
            kkFlowFirst: LoweringTestRuntime.callee("flow_first", interner: interner),
            kkFlowSingle: LoweringTestRuntime.callee("flow_single", interner: interner),
            kkFlowZip: LoweringTestRuntime.callee("flow_zip", interner: interner),
            kkFlowCombine: LoweringTestRuntime.callee("flow_combine", interner: interner),
            kkFlowMerge: LoweringTestRuntime.callee("flow_merge", interner: interner),
            kkFlowFlatMapConcat: LoweringTestRuntime.callee("flow_flat_map_concat", interner: interner),
            kkFlowFlatMapMerge: LoweringTestRuntime.callee("flow_flat_map_merge", interner: interner),
            kkFlowFlatMapLatest: LoweringTestRuntime.callee("flow_flat_map_latest", interner: interner)
        )
        var flowExprIDs: Set<Int32> = [handle.rawValue]
        var remainingConsumes = [handle.rawValue: consumeCount]
        let output = CoroutineLoweringPass().rewriteFlowInstructions(
            originalBody: body,
            originalLocations: Array(repeating: nil, count: body.count),
            module: KIRModule(files: [], arena: arena),
            ctx: makeKIRContext(interner: interner),
            flowExprIDs: &flowExprIDs,
            remainingConsumes: &remainingConsumes,
            symbolByExprRaw: symbolByExprRaw,
            names: names,
            isFlowScopeFunction: false
        )
        return (output, remainingConsumes, names)
    }
}
