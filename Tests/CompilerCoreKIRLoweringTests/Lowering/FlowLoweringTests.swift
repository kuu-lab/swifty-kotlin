@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowHandleLifetimeLoweringTests {
    @Test(arguments: [false, true])
    func doesNotReleaseLoopCarriedFlow(conditionalBackEdge: Bool) throws {
        let releases = try lowerFlowLifetime(conditionalBackEdge: conditionalBackEdge)
        #expect(releases.isEmpty)
    }

    @Test
    func releasesFlowAtFinalConsumeAfterLoop() throws {
        let releases = try lowerFlowLifetime(finalConsume: true)
        #expect(releases.count == 1)
        #expect(releases.first?.afterLoop == true)
    }

    @Test
    func releasesFlowRecreatedOnEachIteration() throws {
        let releases = try lowerFlowLifetime(createInLoop: true)
        #expect(releases.count == 1)
        #expect(releases.first?.afterLoop == false)
    }

    private func lowerFlowLifetime(
        conditionalBackEdge: Bool = false,
        finalConsume: Bool = false,
        createInLoop: Bool = false
    ) throws -> [(afterLoop: Bool, handle: KIRExprID)] {
        let interner = StringInterner()
        let arena = KIRArena()
        let handle = arena.appendTemporary()
        let callback = arena.appendExpr(.intLiteral(0))
        let condition = arena.appendExpr(.boolLiteral(false))
        let thrown = arena.appendTemporary()
        let create = KIRInstruction.call(callee: interner.intern("flow"), arguments: [callback], result: handle, canThrow: false)
        let collect = KIRInstruction.call(
            callee: interner.intern("collect"), arguments: [handle, callback],
            result: nil, canThrow: true, thrownResult: thrown
        )
        var body: [KIRInstruction] = []
        if !createInLoop { body.append(create) }
        body.append(.label(10))
        if createInLoop { body.append(create) }
        body += [
            collect,
            .jumpIfNotNull(value: thrown, target: 20),
            .jump(30),
            .label(20),
            .call(callee: interner.intern("println"), arguments: [thrown],
                  result: nil, canThrow: false),
            .label(30),
        ]
        if conditionalBackEdge {
            body.append(.jumpIfEqual(lhs: condition, rhs: condition, target: 10))
        } else {
            body.append(.jumpIfEqual(lhs: condition, rhs: condition, target: 40))
            body.append(.jump(10))
        }
        body.append(.label(40))
        if finalConsume { body.append(collect) }
        body.append(.returnUnit)
        let functionID = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("test"), params: [],
            returnType: TypeSystem().unitType, body: body, isSuspend: true, isInline: false
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [functionID])], arena: arena)
        let function = try #require(arena.decl(functionID)?.function)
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
            catchHandler: interner.intern("catch"),
            retry: interner.intern("retry"), retryWhen: interner.intern("retryWhen"),
            toList: interner.intern("toList"), first: interner.intern("first"),
            kkFlowCreate: LoweringTestRuntime.callee("flow_create", interner: interner), kkFlowEmit: LoweringTestRuntime.callee("flow_emit", interner: interner),
            kkFlowCollect: LoweringTestRuntime.callee("flow_collect", interner: interner), kkFlowCollectLatest: LoweringTestRuntime.callee("flow_collectLatest", interner: interner),
            kkFlowRetain: LoweringTestRuntime.callee("flow_retain", interner: interner), kkFlowRelease: LoweringTestRuntime.callee("flow_release", interner: interner),
            kkFlowToList: LoweringTestRuntime.callee("flow_to_list", interner: interner), kkFlowFirst: LoweringTestRuntime.callee("flow_first", interner: interner),
            kkFlowSingle: LoweringTestRuntime.callee("flow_single", interner: interner), kkFlowZip: LoweringTestRuntime.callee("flow_zip", interner: interner),
            kkFlowCombine: LoweringTestRuntime.callee("flow_combine", interner: interner), kkFlowMerge: LoweringTestRuntime.callee("flow_merge", interner: interner),
            kkFlowFlatMapConcat: LoweringTestRuntime.callee("flow_flat_map_concat", interner: interner),
            kkFlowFlatMapMerge: LoweringTestRuntime.callee("flow_flat_map_merge", interner: interner),
            kkFlowFlatMapLatest: LoweringTestRuntime.callee("flow_flat_map_latest", interner: interner)
        )
        var flowExprIDs: Set<Int32> = [handle.rawValue]
        var remainingConsumes = [handle.rawValue: finalConsume ? 2 : 1]
        // Pin lexical consume releases separately from guarded scope-exit ownership cleanup.
        let rewritten = CoroutineLoweringPass().rewriteFlowInstructions(
            originalBody: function.body, originalLocations: function.instructionLocations,
            module: module, ctx: makeKIRContext(interner: interner),
            flowExprIDs: &flowExprIDs, remainingConsumes: &remainingConsumes,
            symbolByExprRaw: [:], names: names, isFlowScopeFunction: false
        )
        #expect(rewritten.instructions.filter { instruction in
            guard case let .call(_, _, arguments, _, canThrow, thrownResult, _, _) = instruction else { return false }
            return arguments.count == 3 && arguments.prefix(2).elementsEqual([handle, callback])
                && canThrow && thrownResult == thrown
        }.count == (finalConsume ? 2 : 1))
        var afterLoop = false
        return rewritten.instructions.compactMap { instruction in
            if case .label(40) = instruction { afterLoop = true }
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  callee == names.kkFlowRelease
            else { return nil }
            return (afterLoop, arguments[0])
        }
    }
}

@Suite
struct FlowScopeOwnershipTests {
    @Test(arguments: [0, 1, 3])
    func cleansUpLoopCarriedOwnership(iterations: Int) throws {
        let execution = try execute(iterations: iterations)
        #expect(execution.collections == iterations)
        #expect(execution.owners.isEmpty)
        #expect(execution.releases == 1)
    }

    @Test(arguments: [false, true])
    func cleansUpAliasesAndBorrowedConsumes(symbolBacked: Bool) throws {
        let execution = try execute(iterations: 3, alias: true, symbolBacked: symbolBacked)
        #expect(execution.collections == 3)
        #expect(execution.owners.isEmpty)
        #expect(execution.releases == (symbolBacked ? 4 : 1))
    }

    @Test(arguments: [0, 1, 2, 12])
    func cleansUpAliasCopiesAcrossLoopBranches(branchCopyDepth: Int) throws {
        let execution = try execute(iterations: 3, alias: true, branchCopyDepth: branchCopyDepth)
        #expect(execution.collections == 3)
        #expect(execution.owners.isEmpty)
        #expect(execution.releases == 1)
    }

    @Test(arguments: [false, true])
    func cleansUpOnlyInitializedBranchLocalHandles(define: Bool) throws {
        let execution = try execute(iterations: 0, branchDefinition: define)
        #expect(execution.owners.isEmpty)
        #expect(execution.releases == (define ? 1 : 0))
    }

    @Test(arguments: [false, true])
    func preservesFinalConsumeAfterLoop(finalConsume: Bool) throws {
        let execution = try execute(iterations: 3, finalConsume: finalConsume)
        #expect(execution.collections == (finalConsume ? 4 : 3))
        #expect(execution.owners.isEmpty)
        #expect(execution.releases == 1)
    }

    @Test(arguments: [0, 3])
    func cleansUpPerIterationHandlesWithoutDoubleRelease(iterations: Int) throws {
        let execution = try execute(iterations: iterations, createInLoop: true)
        #expect(execution.collections == iterations)
        #expect(execution.owners.isEmpty)
        #expect(execution.releases == iterations)
    }

    @Test(arguments: [false, true])
    func cleansUpOnEarlyAndExceptionalExits(exceptional: Bool) throws {
        let execution = try execute(iterations: 3, earlyExit: exceptional ? .exceptional : .normal)
        #expect(execution.collections == 1)
        #expect(execution.owners.isEmpty)
        #expect(execution.releases == 1)
    }

    @Test
    func cleansUpImplicitExceptionalReturns() throws {
        let execution = try execute(iterations: 3, implicitFailure: true)
        #expect(execution.collections == 1)
        #expect(execution.owners.isEmpty)
        #expect(execution.releases == 1)
    }

    @Test
    func balancesBorrowedConsumesOnImplicitCollectorFailure() throws {
        let execution = try execute(iterations: 3, alias: true, symbolBacked: true, collectorFailure: true)
        #expect(execution.collections == 1)
        #expect(execution.owners.isEmpty)
        #expect(execution.releases == 2)
    }

    @Test(arguments: [Escape.returned, .nonLocalReturned, .global, .captured, .unknownCall])
    func preservesEscapedHandles(escape: Escape) throws {
        let execution = try execute(iterations: 2, escape: escape)
        #expect(execution.collections == 2)
        #expect(execution.owners.count == 1)
        #expect(execution.releases == 0)
    }

    @Test(arguments: [false, true])
    func infersOwnedReturnsOnlyWithoutOtherEscapes(escapes: Bool) {
        let interner = StringInterner()
        let arena = KIRArena()
        let root = arena.appendTemporary()
        let alias = arena.appendTemporary()
        let callback = arena.appendExpr(.intLiteral(0))
        let symbol = SymbolID(rawValue: 1)
        var body: [KIRInstruction] = [
            .call(callee: LoweringTestRuntime.callee("flow_create", interner: interner), arguments: [callback],
                  result: root, canThrow: false),
            .copy(from: root, to: alias),
        ]
        if escapes { body.append(.storeGlobal(value: alias, symbol: SymbolID(rawValue: 2))) }
        body.append(.returnValue(alias))
        let declaration = arena.appendDecl(.function(KIRFunction(
            symbol: symbol, name: interner.intern("factory"), params: [],
            returnType: .invalid, body: body, isSuspend: false, isInline: false
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let inferred = CoroutineLoweringPass().freshFlowFunctions(module: module, ctx: makeKIRContext(interner: interner))
        #expect(inferred.contains(symbol) == !escapes)
    }

    @Test
    func doesNotInferFreshReturnWhenBorrowedCallReusesResultID() {
        let interner = StringInterner()
        let arena = KIRArena()
        let result = arena.appendTemporary()
        let callback = arena.appendExpr(.intLiteral(0))
        let symbol = SymbolID(rawValue: 1)
        let body: [KIRInstruction] = [
            .call(callee: interner.intern("flow"), arguments: [callback], result: result, canThrow: false),
            .call(callee: interner.intern("__kk_flow_retain"), arguments: [result], result: result, canThrow: false),
            .returnValue(result),
        ]
        let declaration = arena.appendDecl(.function(KIRFunction(
            symbol: symbol, name: interner.intern("factory"), params: [],
            returnType: .invalid, body: body, isSuspend: false, isInline: false
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let inferred = CoroutineLoweringPass().freshFlowFunctions(module: module, ctx: makeKIRContext(interner: interner))
        #expect(!inferred.contains(symbol))
    }

    @Test(arguments: [false, true])
    func emissionResultsAreNotOwnedAndEmittedHandlesEscape(emitOwnedFlow: Bool) {
        let interner = StringInterner()
        let arena = KIRArena()
        let root = arena.appendTemporary()
        let emitted = arena.appendTemporary()
        let zero = arena.appendExpr(.intLiteral(0))
        let value = arena.appendExpr(.intLiteral(7))
        var body = KIRLoweringEmitContext()
        if emitOwnedFlow {
            body.append(.call(callee: LoweringTestRuntime.callee("flow_create", interner: interner), arguments: [zero, zero],
                              result: root, canThrow: false))
        }
        body.append(.call(callee: LoweringTestRuntime.callee("flow_emit", interner: interner), arguments: [zero, emitOwnedFlow ? root : value, zero],
                          result: emitted, canThrow: false))
        body.append(.returnUnit)
        let module = KIRModule(files: [], arena: arena)
        let cleaned = CoroutineLoweringPass().cleanUpOwnedFlows(
            body, module: module, ctx: makeKIRContext(interner: interner), freshFunctions: []
        )
        #expect(cleaned.instructions.count == body.instructions.count)
    }

    @Test
    func asyncCallableCaptureKeepsFlowOwnershipOutOfCleanup() {
        let interner = StringInterner()
        let arena = KIRArena()
        let root = arena.appendTemporary()
        let firstAlias = arena.appendTemporary()
        let capturedAlias = arena.appendTemporary()
        let closure = arena.appendTemporary()
        let result = arena.appendTemporary()
        let zero = arena.appendExpr(.intLiteral(0))
        let closureSymbol = SymbolID(rawValue: 900)
        arena.callableValueInfoByExprID[closure] = KIRCallableValueInfo(
            symbol: closureSymbol,
            callee: interner.intern("asyncBlock"),
            captureArguments: [capturedAlias],
            hasClosureParam: false
        )
        var body = KIRLoweringEmitContext()
        body.append(.call(callee: interner.intern("kk_flow_create"), arguments: [zero], result: root, canThrow: false))
        body.append(.copy(from: root, to: firstAlias))
        body.append(.copy(from: firstAlias, to: capturedAlias))
        body.append(.constValue(result: closure, value: .null))
        body.append(.call(callee: interner.intern("async"), arguments: [closure], result: result, canThrow: false))
        body.append(.returnUnit)
        let module = KIRModule(files: [], arena: arena)

        let cleaned = CoroutineLoweringPass().cleanUpOwnedFlows(
            body, module: module, ctx: makeKIRContext(interner: interner), freshFunctions: []
        )

        #expect(cleaned.instructions.count == body.instructions.count)
        #expect(!cleaned.instructions.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return interner.resolve(callee) == "__kk_flow_release"
        })
    }

    @Test
    func liveCopyAliasPreventsCleanupAtFreshCallSite() {
        let interner = StringInterner()
        let arena = KIRArena()
        let root = arena.appendTemporary()
        let alias = arena.appendTemporary()
        let callback = arena.appendExpr(.intLiteral(0))
        var body = KIRLoweringEmitContext()
        body.append(.call(callee: interner.intern("kk_flow_create"), arguments: [callback], result: root, canThrow: false))
        body.append(.copy(from: root, to: alias))
        body.append(.call(callee: interner.intern("kk_flow_create"), arguments: [callback], result: root, canThrow: false))
        body.append(.call(callee: interner.intern("collect"), arguments: [alias], result: nil, canThrow: false))
        body.append(.returnUnit)
        let module = KIRModule(files: [], arena: arena)

        let cleaned = CoroutineLoweringPass().cleanUpOwnedFlows(
            body, module: module, ctx: makeKIRContext(interner: interner), freshFunctions: []
        )

        #expect(!cleaned.instructions.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return interner.resolve(callee) == "__kk_flow_release"
        })
    }

    @Test(arguments: [0, 7])
    func releaseFollowsLastAliasConsumeAndClearsItsGuardSlot(extraRootCount: Int) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let root = arena.appendTemporary()
        let alias = arena.appendTemporary()
        let lastAlias = arena.appendTemporary()
        let callback = arena.appendExpr(.intLiteral(0))
        var body = KIRLoweringEmitContext()
        body.append(.call(callee: interner.intern("kk_flow_create"), arguments: [callback], result: root, canThrow: false))
        body.append(.copy(from: root, to: alias))
        body.append(.copy(from: alias, to: lastAlias))
        for _ in 0..<extraRootCount {
            let other = arena.appendTemporary()
            body.append(.call(callee: interner.intern("kk_flow_create"), arguments: [callback], result: other, canThrow: false))
            body.append(.call(callee: interner.intern("collect"), arguments: [other], result: nil, canThrow: false))
        }
        body.append(.call(callee: interner.intern("collect"), arguments: [lastAlias], result: nil, canThrow: false))
        body.append(.returnUnit)
        let module = KIRModule(files: [], arena: arena)
        let cleaned = CoroutineLoweringPass().cleanUpOwnedFlows(
            body, module: module, ctx: makeKIRContext(interner: interner), freshFunctions: []
        )
        let instructions = cleaned.instructions
        let collectIndices = instructions.indices.filter { index in
            guard case let .call(_, callee, _, _, _, _, _, _) = instructions[index] else { return false }
            return interner.resolve(callee) == "collect"
        }
        let returnIndex = try #require(instructions.firstIndex(of: .returnUnit))
        let null = try #require(instructions.compactMap { instruction -> KIRExprID? in
            guard case let .constValue(result, .null) = instruction else { return nil }
            return result
        }.first)
        let releaseIndices = instructions.enumerated().compactMap { index, instruction -> Int? in
            guard index > 0, instructions.indices.contains(index + 1),
                  case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                  let slot = arguments.first,
                  instructions[index + 1] == .copy(from: null, to: slot)
            else { return nil }
            return index
        }
        #expect(collectIndices.last.map { $0 + 2 < returnIndex } == true)
        #expect(collectIndices.count == extraRootCount + 1)
        let releaseSlots = Set(releaseIndices.compactMap { index -> KIRExprID? in
            guard case let .call(_, _, arguments, _, _, _, _, _) = instructions[index] else { return nil }
            return arguments.first
        })
        for collectIndex in collectIndices {
            guard case let .call(_, _, arguments, _, _, thrown?, _, _) = instructions[collectIndex],
                  let handle = arguments.first else {
                Issue.record("Collector must have an explicit exception route")
                continue
            }
            let consumedRoot = handle == lastAlias ? root : handle
            let matchingSlots = releaseSlots.filter { instructions.contains(.copy(from: consumedRoot, to: $0)) }
            try #require(matchingSlots.count == 1)
            let slot = try #require(matchingSlots.first)

            var success = instructions.enumerated().dropFirst(collectIndex + 1).makeIterator()
            guard let (_, failureBranch) = success.next(),
                  case let .jumpIfNotNull(value, exceptionalTarget) = failureBranch, value == thrown,
                  let (_, releaseGuard) = success.next(),
                  case let .jumpIfEqual(lhs, rhs, skip) = releaseGuard, lhs == slot, rhs == null,
                  let (releaseIndex, releaseCall) = success.next(),
                  releaseIndices.contains(releaseIndex),
                  case let .call(_, _, releaseArguments, _, _, _, _, _) = releaseCall, releaseArguments == [slot],
                  success.next()?.element == .copy(from: null, to: slot),
                  success.next()?.element == .label(skip) else {
                Issue.record("Last consume must branch on failure before releasing and clearing its own guard slot")
                continue
            }
            let exceptionalIndex = try #require(instructions.firstIndex(of: .label(exceptionalTarget)))
            #expect(exceptionalIndex > returnIndex)
            let rethrowIndex = try #require(instructions[exceptionalIndex...].firstIndex(of: .rethrow(value: thrown)))
            #expect(releaseIndices.contains { index in
                guard exceptionalIndex < index, index < rethrowIndex,
                      case let .call(_, _, releaseArguments, _, _, _, _, _) = instructions[index] else { return false }
                return releaseArguments == [slot]
            }, "The exceptional path must also release the consumed root before rethrowing")
        }
        for index in releaseIndices {
            guard index > 0, instructions.indices.contains(index + 2),
                  case let .call(_, _, arguments, _, _, _, _, _) = instructions[index],
                  let slot = arguments.first,
                  case let .jumpIfEqual(lhs, rhs, skip) = instructions[index - 1],
                  lhs == slot, rhs == null,
                  instructions[index + 1] == .copy(from: null, to: slot),
                  instructions[index + 2] == .label(skip) else {
                Issue.record("Flow release must be guarded and clear its slot")
                continue
            }
        }
    }

    enum Escape: CaseIterable { case returned, nonLocalReturned, global, captured, unknownCall }
    private enum Exit { case normal, exceptional }
    private struct Execution {
        var collections = 0
        var releases = 0
        var owners: [Int: Int] = [:]
    }

    private func execute(
        iterations: Int,
        alias: Bool = false,
        symbolBacked: Bool = false,
        branchDefinition: Bool? = nil,
        createInLoop: Bool = false,
        branchCopyDepth: Int = 0,
        finalConsume: Bool = false,
        earlyExit: Exit? = nil,
        implicitFailure: Bool = false,
        collectorFailure: Bool = false,
        escape: Escape? = nil
    ) throws -> Execution {
        let interner = StringInterner()
        let arena = KIRArena()
        let handle = arena.appendTemporary()
        let callback = arena.appendExpr(.intLiteral(0))
        let zero = arena.appendExpr(.intLiteral(0))
        let one = arena.appendExpr(.intLiteral(1))
        let limit = arena.appendExpr(.intLiteral(Int64(iterations)))
        let counter = arena.appendTemporary()
        let thrown = arena.appendTemporary()
        let use = alias ? arena.appendTemporary() : handle
        let branchCopies = (0 ..< branchCopyDepth).map { _ in arena.appendTemporary() }
        let collectionExpr = branchCopies.last ?? use
        var body: [KIRInstruction] = [.copy(from: zero, to: counter)]
        if symbolBacked {
            body.append(.constValue(result: use, value: .symbolRef(SymbolID(rawValue: 99))))
        }
        let create = KIRInstruction.call(callee: interner.intern("flow"), arguments: [callback], result: handle, canThrow: false)
        let collect = KIRInstruction.call(callee: interner.intern("collect"), arguments: [collectionExpr, callback], result: nil, canThrow: true, thrownResult: collectorFailure ? nil : thrown)
        func appendCreate() {
            body.append(create)
            if alias { body.append(.copy(from: handle, to: use)) }
        }
        if let define = branchDefinition {
            let flag = arena.appendExpr(.intLiteral(define ? 1 : 0))
            body.append(.jumpIfEqual(lhs: flag, rhs: zero, target: 40))
        }
        if !createInLoop { appendCreate() }
        body += [.label(10), .jumpIfEqual(lhs: counter, rhs: limit, target: 40)]
        if createInLoop { appendCreate() }
        if let firstCopy = branchCopies.first {
            body.append(.jumpIfEqual(lhs: counter, rhs: zero, target: 20))
            body.append(.copy(from: use, to: firstCopy))
            body.append(.jump(30))
            body.append(.label(20))
            body.append(.copy(from: use, to: firstCopy))
            body.append(.label(30))
            if branchCopies.count > 1 {
                for index in 1 ..< branchCopies.count {
                    body.append(.copy(from: branchCopies[index - 1], to: branchCopies[index]))
                }
            }
        }
        body.append(collect)
        if implicitFailure {
            body.append(.call(callee: interner.intern("fail"), arguments: [], result: nil, canThrow: true))
        }
        if let earlyExit {
            body.append(earlyExit == .normal ? .returnUnit : .rethrow(value: thrown))
        }
        body += [.binary(op: .add, lhs: counter, rhs: one, result: counter), .jump(10), .label(40)]
        if finalConsume { body.append(collect) }
        switch escape {
        case .returned: body.append(.returnValue(use))
        case .nonLocalReturned: body.append(.nonLocalReturn(use, target: .function(SymbolID(rawValue: 1))))
        case .global: body.append(.storeGlobal(value: use, symbol: SymbolID(rawValue: 100)))
        case .captured:
            body.append(.call(callee: LoweringTestRuntime.callee("coroutine_launcher_arg_set", interner: interner), arguments: [callback, zero, use], result: nil, canThrow: false))
        case .unknownCall:
            body.append(.call(callee: interner.intern("save"), arguments: [use], result: nil, canThrow: false))
        case nil: break
        }
        body.append(.returnUnit)
        let functionID = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("test"), params: [],
            returnType: TypeSystem().unitType, body: body, isSuspend: true, isInline: false
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [functionID])], arena: arena)
        CoroutineLoweringPass().lowerFlowExpressions(module: module, ctx: makeKIRContext(interner: interner))
        let declaration = try #require(arena.decl(functionID))
        guard case let .function(function) = declaration else {
            Issue.record("Expected function declaration")
            return Execution()
        }
        #expect(function.body.count == function.instructionLocations.count)
        if escape == .nonLocalReturned {
            #expect(function.body.contains(.nonLocalReturn(use, target: .function(SymbolID(rawValue: 1)))))
        }
        let labels = Dictionary(uniqueKeysWithValues: function.body.enumerated().compactMap { index, instruction -> (Int32, Int)? in
            if case let .label(label) = instruction { return (label, index) }
            return nil
        })
        var values: [KIRExprID: Int] = [:]
        func value(_ expr: KIRExprID) throws -> Int {
            if let value = values[expr] { return value }
            if case let .intLiteral(number)? = arena.expr(expr) { return Int(number) }
            Issue.record("Read uninitialized expression \(expr.rawValue)")
            return try #require(values[expr])
        }
        var execution = Execution()
        var nextHandle = 1000
        var pc = 0
        var steps = 0
        while function.body.indices.contains(pc) {
            steps += 1
            #expect(steps < 1000)
            if steps >= 1000 { break }
            switch function.body[pc] {
            case let .constValue(result, kind):
                switch kind {
                case .null: values[result] = 0
                case let .intLiteral(number): values[result] = Int(number)
                case .symbolRef: values[result] = -1
                default: Issue.record("Unsupported constant")
                }
            case let .copy(from, to): values[to] = try value(from)
            case let .binary(.add, lhs, rhs, result): values[result] = try value(lhs) + value(rhs)
            case let .jump(target): pc = try #require(labels[target]); continue
            case let .jumpIfEqual(lhs, rhs, target):
                if try value(lhs) == value(rhs) { pc = try #require(labels[target]); continue }
            case let .jumpIfNotNull(expr, target):
                if try value(expr) != 0 { pc = try #require(labels[target]); continue }
            case let .call(_, callee, args, result, _, thrown, _, _):
                switch callee {
                case LoweringTestRuntime.callee("flow_create", interner: interner):
                    nextHandle += 1
                    values[try #require(result)] = nextHandle
                    execution.owners[nextHandle] = 1
                case LoweringTestRuntime.callee("flow_retain", interner: interner):
                    let handle = try value(args[0])
                    #expect(execution.owners[handle] != nil)
                    execution.owners[handle, default: 0] += 1
                    values[try #require(result)] = handle
                case LoweringTestRuntime.callee("flow_release", interner: interner):
                    let handle = try value(args[0])
                    let count = try #require(execution.owners[handle], "Release must target initialized, live ownership")
                    execution.releases += 1
                    if count == 1 { execution.owners.removeValue(forKey: handle) }
                    else { execution.owners[handle] = count - 1 }
                case LoweringTestRuntime.callee("flow_collect", interner: interner):
                    #expect(execution.owners[try value(args[0])] != nil, "Collection must not use a released handle")
                    execution.collections += 1
                default: break
                }
                if let thrown {
                    values[thrown] = callee == interner.intern("fail")
                        || (collectorFailure && callee == LoweringTestRuntime.callee("flow_collect", interner: interner)) ? 1 : 0
                }
            case .returnUnit, .returnValue, .rethrow, .nonLocalReturn: return execution
            default: break
            }
            pc += 1
        }
        return execution
    }
}

extension FlowScopeOwnershipTests {
    @Test
    func infersFreshReturnsAcrossRequeuedCallersAndCopyCycles() {
        let interner = StringInterner()
        let arena = KIRArena()
        let root = arena.appendTemporary()
        let firstCopy = arena.appendTemporary()
        let secondCopy = arena.appendTemporary()
        let unrelated = arena.appendTemporary()
        let callback = arena.appendExpr(.intLiteral(0))
        let factory = SymbolID(rawValue: 1)
        let middle = SymbolID(rawValue: 2)
        let caller = SymbolID(rawValue: 3)
        let cycleA = SymbolID(rawValue: 4)
        let cycleB = SymbolID(rawValue: 5)

        func forward(to callee: SymbolID) -> [KIRInstruction] {
            [
                .call(symbol: callee, callee: interner.intern("forward"), arguments: [], result: root, canThrow: false),
                .returnValue(root),
            ]
        }
        let factoryBody: [KIRInstruction] = [
            .copy(from: firstCopy, to: secondCopy),
            .copy(from: secondCopy, to: firstCopy),
            .copy(from: root, to: firstCopy),
            .call(callee: LoweringTestRuntime.callee("flow_create", interner: interner), arguments: [callback],
                  result: root, canThrow: false),
            .loadGlobal(result: unrelated, symbol: factory),
            .storeGlobal(value: unrelated, symbol: factory),
            .returnValue(secondCopy),
        ]

        let module = freshFlowModule(arena: arena, interner: interner, bodies: [
            (factory, factoryBody), (middle, forward(to: factory)), (caller, forward(to: middle)),
            (cycleA, forward(to: cycleB)), (cycleB, forward(to: cycleA)),
        ])
        let inferred = CoroutineLoweringPass().freshFlowFunctions(module: module, ctx: makeKIRContext(interner: interner))
        #expect(inferred == [factory, middle, caller])
    }

    enum FreshReturnBlocker: CaseIterable {
        case borrowedCopy, conditionalReturn, unitReturn, nonLocalReturn, uncoveredReturn
    }

    @Test(arguments: FreshReturnBlocker.allCases)
    func excludesFreshReturnsWithBorrowedWritesOrSpecialReturns(blocker: FreshReturnBlocker) {
        let interner = StringInterner()
        let arena = KIRArena()
        let root = arena.appendTemporary()
        let borrowed = arena.appendTemporary()
        let callback = arena.appendExpr(.intLiteral(0))
        let factory = SymbolID(rawValue: 1)
        let blockingInstruction: KIRInstruction = switch blocker {
        case .borrowedCopy: .copy(from: borrowed, to: root)
        case .conditionalReturn: .returnIfEqual(lhs: borrowed, rhs: callback)
        case .unitReturn: .returnUnit
        case .nonLocalReturn: .nonLocalReturn(root, target: .function(factory))
        case .uncoveredReturn: .returnValue(borrowed)
        }
        let body: [KIRInstruction] = [
            .call(callee: LoweringTestRuntime.callee("flow_create", interner: interner), arguments: [callback],
                  result: root, canThrow: false),
            blockingInstruction,
            .returnValue(root),
        ]

        let module = freshFlowModule(arena: arena, interner: interner, bodies: [(factory, body)])
        let inferred = CoroutineLoweringPass().freshFlowFunctions(module: module, ctx: makeKIRContext(interner: interner))
        #expect(inferred.isEmpty)
    }

    private func freshFlowModule(
        arena: KIRArena, interner: StringInterner, bodies: [(SymbolID, [KIRInstruction])]
    ) -> KIRModule {
        let declarations = bodies.map { symbol, body in
            arena.appendDecl(.function(KIRFunction(
                symbol: symbol, name: interner.intern("function"), params: [],
                returnType: .invalid, body: body, isSuspend: false, isInline: false
            )))
        }
        return KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
    }
}
