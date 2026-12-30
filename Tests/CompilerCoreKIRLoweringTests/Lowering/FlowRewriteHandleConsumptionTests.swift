@testable import CompilerCore
import RuntimeABI
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowHandleConsumePlanTests {
    enum OwnershipTagStorage: CaseIterable, Sendable {
        case direct, stable, repeated, conflicting, overwritten, emit, retired, retired10, retired19, onCompletion, unknown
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
        case .retired10:
            prefix.append(.constValue(result: tag, value: .intLiteral(10)))
        case .retired19:
            prefix.append(.constValue(result: tag, value: .intLiteral(19)))
        case .onCompletion:
            prefix.append(.constValue(result: tag, value: .intLiteral(20)))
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

@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowRewriteDecisionTests {

    @Test
    func scalarInputPreservesDeclarationAndTransformFields() throws {
        typealias Planner = LeanFlowRewritePlanner
        let cases: [(Bool, Bool, Bool, Bool, Planner.CalleeTag, UInt8, Bool, UInt8, Bool, Bool)] = [
            (true, false, false, false, .other, 0, false, 0, false, false),
            (true, true, true, true, .other, 3, true, 1, false, false),
            (true, true, true, false, .other, 3, true, 1, true, false),
            (false, false, false, false, .flowEmit, 3, true, 18, true, true),
            (true, false, false, false, .flowEmit, 3, true, 1, true, true),
            (true, false, false, false, .flowEmit, 2, true, 1, true, false),
            (true, false, false, false, .flowEmit, 3, false, 1, true, false),
            (true, false, false, false, .flowEmit, 3, true, 255, true, false),
            (false, false, false, false, .flowCollect, 3, true, 1, true, false),
        ]
        for (symbol, synthetic, source, link, callee, count, hasTag, tag, rewrite, transform) in cases {
            let decision = try #require(Planner.decision(.init(
                hasSymbol: symbol, symbolIsSynthetic: synthetic,
                symbolIsSourceBacked: source, linkNameIsSourceBacked: link,
                calleeTag: callee, argumentCount: count, hasIntegerRuntimeTag: hasTag, runtimeTag: tag
            )))
            #expect(decision.isRewriteCandidate == rewrite)
            #expect(decision.isTransformEmitCall == transform)
        }
    }

    @Test
    func sourceDeclaredFlowCallIsKept() throws {
        let setup = makeSemaModule()
        let interner = setup.interner
        let sourceManager = SourceManager()
        let file = sourceManager.addFile(path: "fixture/flow.kt", contents: Data("fun flow() = 1\n".utf8))
        let flowSymbol = setup.symbols.define(
            kind: .function,
            name: interner.intern("flow"),
            fqName: [interner.intern("fixture"), interner.intern("flow")],
            declSite: SourceRange(
                start: SourceLocation(file: file, offset: 4),
                end: SourceLocation(file: file, offset: 8)
            ),
            visibility: .public
        )
        let arena = KIRArena()
        let callback = arena.appendExpr(.intLiteral(0))
        let result = arena.appendTemporary()
        let body: [KIRInstruction] = [
            .call(
                symbol: flowSymbol, callee: interner.intern("flow"), arguments: [callback],
                result: result, canThrow: false
            ),
        ]

        let lowered = try lower(body, arena: arena, interner: interner, sema: setup.ctx)

        #expect(calls(named: "flow", in: lowered, interner: interner).count == 1)
        #expect(calls(named: "kk_flow_create", in: lowered, interner: interner).isEmpty)
    }

    @Test
    func knownFlowBridgeIsExpandedDespiteADeclaration() throws {
        let setup = makeSemaModule()
        let interner = setup.interner
        let sourceManager = SourceManager()
        let file = sourceManager.addFile(
            path: "fixture/flow_bridge.kt", contents: Data("fun kk_flow_emit() = 1\n".utf8)
        )
        let bridgeSymbol = setup.symbols.define(
            kind: .function,
            name: interner.intern("kk_flow_emit"),
            fqName: [interner.intern("fixture"), interner.intern("kk_flow_emit")],
            declSite: SourceRange(
                start: SourceLocation(file: file, offset: 4),
                end: SourceLocation(file: file, offset: 16)
            ),
            visibility: .public
        )
        let arena = KIRArena()
        let callback = arena.appendExpr(.intLiteral(0))
        let tag = arena.appendExpr(.intLiteral(1))
        let flow = arena.appendTemporary()
        let emitted = arena.appendTemporary()
        let mapped = arena.appendTemporary()
        let body: [KIRInstruction] = [
            .call(callee: interner.intern("flow"), arguments: [callback], result: flow, canThrow: false),
            .call(
                symbol: bridgeSymbol, callee: interner.intern("kk_flow_emit"),
                arguments: [flow, callback, tag], result: emitted, canThrow: false
            ),
            .call(
                callee: interner.intern("map"), arguments: [emitted, callback],
                result: mapped, canThrow: false
            ),
        ]

        let lowered = try lower(body, arena: arena, interner: interner, sema: setup.ctx)

        #expect(calls(named: "map", in: lowered, interner: interner).isEmpty)
        #expect(flowEmitTags(in: lowered, arena: arena, interner: interner).contains(1))
    }

    @Test
    func catchAndRetryExpandOnlyForSupportedCallShapes() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callback = arena.appendExpr(.intLiteral(0))
        let flow = arena.appendTemporary()
        let caught = arena.appendTemporary()
        let retried = arena.appendTemporary()
        let retriedWhen = arena.appendTemporary()
        let body: [KIRInstruction] = [
            .call(callee: interner.intern("flow"), arguments: [callback], result: flow, canThrow: false),
            .call(callee: interner.intern("catch"), arguments: [flow, callback], result: caught, canThrow: false),
            .call(callee: interner.intern("retry"), arguments: [caught, callback], result: retried, canThrow: false),
            .call(callee: interner.intern("retryWhen"), arguments: [retried, callback], result: retriedWhen, canThrow: false),
        ]

        let lowered = try lower(body, arena: arena, interner: interner)
        let emitTags = flowEmitTags(in: lowered, arena: arena, interner: interner)

        #expect(calls(named: "catch", in: lowered, interner: interner).isEmpty)
        #expect(calls(named: "retry", in: lowered, interner: interner).isEmpty)
        #expect(calls(named: "retryWhen", in: lowered, interner: interner).isEmpty)
        #expect(emitTags.filter { $0 == 6 || $0 == 7 || $0 == 8 }.count == 3)

        let invalidInterner = StringInterner()
        let invalidArena = KIRArena()
        let invalidCallback = invalidArena.appendExpr(.intLiteral(0))
        let invalidFlow = invalidArena.appendTemporary()
        let invalidCatch = invalidArena.appendTemporary()
        let invalidRetryWhen = invalidArena.appendTemporary()
        let invalidBody: [KIRInstruction] = [
            .call(callee: invalidInterner.intern("flow"), arguments: [invalidCallback], result: invalidFlow, canThrow: false),
            .call(callee: invalidInterner.intern("catch"), arguments: [invalidFlow], result: invalidCatch, canThrow: false),
            .call(callee: invalidInterner.intern("retry"), arguments: [invalidCatch, invalidCallback, invalidCallback], result: nil, canThrow: false),
            .call(callee: invalidInterner.intern("retryWhen"), arguments: [invalidCatch, invalidCallback, invalidCallback, invalidCallback], result: invalidRetryWhen, canThrow: false),
        ]

        let invalidLowered = try lower(invalidBody, arena: invalidArena, interner: invalidInterner)

        #expect(calls(named: "catch", in: invalidLowered, interner: invalidInterner).count == 1)
        #expect(calls(named: "retry", in: invalidLowered, interner: invalidInterner).count == 1)
        #expect(calls(named: "retryWhen", in: invalidLowered, interner: invalidInterner).count == 1)
        #expect(flowEmitTags(in: invalidLowered, arena: invalidArena, interner: invalidInterner).isEmpty)
    }

    @Test
    func runtimeTagsControlFlowResultPropagationInLowering() throws {
        for tag in [1, 2, 3, 6, 7, 8] + Array(11...18) {
            let result = try lowerFlowEmit(tag: .intLiteral(Int64(tag)), argumentCount: 3)
            #expect(result.mapCalls.isEmpty, "known runtime tag \(tag) should allow map lowering")
            #expect(result.emitTags.count == 2)
            #expect(result.emitTags.contains(1))
        }

        for tag in [0, 4, 5, 9, 10, 19, Int(UInt8.max)] {
            let result = try lowerFlowEmit(tag: .intLiteral(Int64(tag)), argumentCount: 3)
            #expect(result.mapCalls.count == 1, "unknown runtime tag \(tag) must not seed a Flow result")
            #expect(result.emitTags.count == 1)
        }

        for result in [
            try lowerFlowEmit(tag: .boolLiteral(true), argumentCount: 3),
            try lowerFlowEmit(tag: .intLiteral(1), argumentCount: 2),
            try lowerFlowEmit(tag: .intLiteral(1), argumentCount: 4),
        ] {
            #expect(result.mapCalls.count == 1)
            #expect(result.emitTags.isEmpty)
        }
    }

    private func lower(
        _ body: [KIRInstruction], arena: KIRArena, interner: StringInterner, sema: SemaModule? = nil
    ) throws -> [KIRInstruction] {
        let functionID = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("probe"), params: [],
            returnType: sema?.types.unitType ?? TypeID.invalid,
            body: body + [.returnUnit], isSuspend: false, isInline: false
        )))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [functionID])], arena: arena
        )
        CoroutineLoweringPass().lowerFlowExpressions(
            module: module, ctx: makeKIRContext(interner: interner, sema: sema)
        )
        return try #require(arena.decl(functionID)?.function?.body)
    }

    private func lowerFlowEmit(tag: KIRExprKind, argumentCount: Int) throws -> (
        mapCalls: [KIRInstruction], emitTags: [Int64]
    ) {
        let interner = StringInterner()
        let arena = KIRArena()
        let callback = arena.appendExpr(.intLiteral(0))
        let extra = arena.appendExpr(.intLiteral(0))
        let flow = arena.appendTemporary()
        let emitted = arena.appendTemporary()
        let mapped = arena.appendTemporary()
        let tagExpr = arena.appendExpr(tag)
        var emitArguments = [flow, callback]
        if argumentCount >= 3 { emitArguments.append(tagExpr) }
        if argumentCount >= 4 { emitArguments.append(extra) }
        let body: [KIRInstruction] = [
            .call(callee: interner.intern("flow"), arguments: [callback], result: flow, canThrow: false),
            .call(callee: interner.intern("kk_flow_emit"), arguments: emitArguments, result: emitted, canThrow: false),
            .call(callee: interner.intern("map"), arguments: [emitted, callback], result: mapped, canThrow: false),
        ]
        let lowered = try lower(body, arena: arena, interner: interner)
        return (
            calls(named: "map", in: lowered, interner: interner),
            flowEmitTags(in: lowered, arena: arena, interner: interner)
        )
    }

    private func calls(named name: String, in body: [KIRInstruction], interner: StringInterner) -> [KIRInstruction] {
        body.filter { instruction in
            switch instruction {
            case let .call(_, callee, _, _, _, _, _, _),
                 let .virtualCall(_, callee, _, _, _, _, _, _):
                return interner.resolve(callee) == name
            default:
                return false
            }
        }
    }

    private func flowEmitTags(
        in body: [KIRInstruction], arena: KIRArena, interner: StringInterner
    ) -> [Int64] {
        var integerConstantsByExprRaw: [Int32: Int64] = [:]
        for instruction in body {
            guard case let .constValue(result, .intLiteral(value)) = instruction else { continue }
            integerConstantsByExprRaw[result.rawValue] = value
        }
        return body.compactMap { instruction in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  interner.resolve(callee) == "kk_flow_emit",
                  arguments.count == 3
            else {
                return nil
            }
            if case let .intLiteral(tag)? = arena.expr(arguments[2]) {
                return tag
            }
            if case let .temporary(raw)? = arena.expr(arguments[2]) {
                return integerConstantsByExprRaw[raw]
            }
            return nil
        }
    }
}
