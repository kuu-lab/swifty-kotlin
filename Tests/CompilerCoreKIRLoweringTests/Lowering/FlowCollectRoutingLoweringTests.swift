@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowCollectRoutingLoweringTests {
    @Test
    func plansDirectAndRuntimeClosureEnvironmentShapes() {
        let directCollect = LeanFlowCollectRoutingPlanner.plan(
            kind: .directCollect, argumentCount: 2, hasFlowHandle: true, hasRealDeclaration: false
        )
        #expect(directCollect == FlowCollectRoutePlan(target: .collect, argumentLayout: .appendEnvironment))

        let directCollectWithEnvironment = LeanFlowCollectRoutingPlanner.plan(
            kind: .directCollect, argumentCount: 3, hasFlowHandle: true, hasRealDeclaration: false
        )
        #expect(directCollectWithEnvironment == FlowCollectRoutePlan(target: .collect, argumentLayout: .preserveArguments))

        let directLatest = LeanFlowCollectRoutingPlanner.plan(
            kind: .directCollectLatest, argumentCount: 3, hasFlowHandle: true, hasRealDeclaration: false
        )
        #expect(directLatest == FlowCollectRoutePlan(target: .collectLatest, argumentLayout: .preserveArguments))

        let runtimeBridge = LeanFlowCollectRoutingPlanner.plan(
            kind: .runtimeCollect, argumentCount: 2, hasFlowHandle: true, hasRealDeclaration: true
        )
        #expect(runtimeBridge == FlowCollectRoutePlan(target: .collect, argumentLayout: .appendEnvironment))

        let memberLatest = LeanFlowCollectRoutingPlanner.plan(
            kind: .memberCollectLatest, argumentCount: 1, hasFlowHandle: true, hasRealDeclaration: false
        )
        #expect(memberLatest == FlowCollectRoutePlan(target: .collectLatest, argumentLayout: .receiverAndDefaultEnvironment))
    }

    @Test
    func keepsSourceShadowsUnsupportedAritiesAndUntrackedHandles() {
        for kind in [FlowCollectInvocationKind.directCollect, .directCollectLatest, .memberCollect, .memberCollectLatest] {
            let plan = LeanFlowCollectRoutingPlanner.plan(
                kind: kind, argumentCount: kind == .memberCollect || kind == .memberCollectLatest ? 1 : 2,
                hasFlowHandle: true, hasRealDeclaration: true
            )
            #expect(plan == FlowCollectRoutePlan(target: .unchanged, argumentLayout: .unchanged))
        }

        for kind in FlowCollectInvocationKind.allCasesForTests {
            let unsupportedArity = kind == .memberCollect || kind == .memberCollectLatest ? 2 : 4
            let plan = LeanFlowCollectRoutingPlanner.plan(
                kind: kind, argumentCount: unsupportedArity, hasFlowHandle: true, hasRealDeclaration: false
            )
            #expect(plan == FlowCollectRoutePlan(target: .unchanged, argumentLayout: .unchanged))
        }

        let untracked = LeanFlowCollectRoutingPlanner.plan(
            kind: .directCollect, argumentCount: 2, hasFlowHandle: false, hasRealDeclaration: false
        )
        #expect(untracked == FlowCollectRoutePlan(target: .unchanged, argumentLayout: .unchanged))
    }

    @Test
    func rewritesDirectMemberAndExplicitBridgeCallsInKIR() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let collect = interner.intern("collect")
        let collectLatest = interner.intern("collectLatest")
        let kkFlowCollect = interner.intern("kk_flow_collect")
        let kkFlowCollectLatest = interner.intern("__kk_flow_collectLatest")

        func temporary() -> KIRExprID { arena.appendTemporary() }
        let directCollectHandle = temporary()
        let directCollectClosure = temporary()
        let directLatestHandle = temporary()
        let directLatestClosure = temporary()
        let directLatestEnvironment = temporary()
        let bridgeCollectHandle = temporary()
        let bridgeCollectClosure = temporary()
        let bridgeCollectEnvironment = temporary()
        let bridgeCollectLatestHandle = temporary()
        let bridgeCollectLatestClosure = temporary()
        let bridgeCollectLatestEnvironment = temporary()
        let memberCollectHandle = temporary()
        let memberCollectClosure = temporary()
        let memberLatestHandle = temporary()
        let memberLatestClosure = temporary()
        let unsupportedHandle = temporary()
        let unsupportedClosure = temporary()
        let unsupportedEnvironment = temporary()
        let untrackedHandle = temporary()
        let untrackedClosure = temporary()

        let body: [KIRInstruction] = [
            .call(callee: collect, arguments: [directCollectHandle, directCollectClosure], result: nil, canThrow: true),
            .call(callee: collectLatest, arguments: [directLatestHandle, directLatestClosure, directLatestEnvironment], result: nil, canThrow: true),
            .call(callee: kkFlowCollect, arguments: [bridgeCollectHandle, bridgeCollectClosure], result: nil, canThrow: true),
            .call(callee: kkFlowCollect, arguments: [bridgeCollectHandle, bridgeCollectClosure, bridgeCollectEnvironment], result: nil, canThrow: true),
            .call(callee: kkFlowCollectLatest, arguments: [bridgeCollectLatestHandle, bridgeCollectLatestClosure], result: nil, canThrow: true),
            .call(callee: kkFlowCollectLatest, arguments: [bridgeCollectLatestHandle, bridgeCollectLatestClosure, bridgeCollectLatestEnvironment], result: nil, canThrow: true),
            .virtualCall(
                callee: collect, receiver: memberCollectHandle, arguments: [memberCollectClosure],
                result: nil, canThrow: true, dispatch: .vtable(slot: 0)
            ),
            .virtualCall(
                callee: collectLatest, receiver: memberLatestHandle, arguments: [memberLatestClosure],
                result: nil, canThrow: true, dispatch: .vtable(slot: 0)
            ),
            .call(
                callee: collect,
                arguments: [unsupportedHandle, unsupportedClosure, unsupportedEnvironment, temporary()],
                result: nil, canThrow: true
            ),
            .call(callee: collect, arguments: [untrackedHandle, untrackedClosure], result: nil, canThrow: true),
            .returnUnit,
        ]
        let declaration = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("test"), params: [],
            returnType: TypeSystem().unitType, body: body, isSuspend: true, isInline: false
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let function = try #require(arena.decl(declaration)?.function)
        let names = flowLoweringNames(interner: interner)
        var flowHandles: Set<Int32> = [
            directCollectHandle, directLatestHandle, bridgeCollectHandle, bridgeCollectLatestHandle,
            memberCollectHandle, memberLatestHandle, unsupportedHandle,
        ].reduce(into: []) { $0.insert($1.rawValue) }
        var remainingConsumes: [Int32: Int] = [:]
        let rewritten = CoroutineLoweringPass().rewriteFlowInstructions(
            originalBody: function.body, originalLocations: function.instructionLocations,
            module: module, ctx: makeKIRContext(interner: interner),
            flowExprIDs: &flowHandles, remainingConsumes: &remainingConsumes,
            symbolByExprRaw: [:], names: names, isFlowScopeFunction: false
        )

        let calls = rewritten.instructions.compactMap { instruction -> (InternedString, [KIRExprID])? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction else { return nil }
            return (callee, arguments)
        }
        func call(with callee: InternedString, firstArgument: KIRExprID) throws -> [KIRExprID] {
            try #require(calls.first { $0.0 == callee && $0.1.first == firstArgument }?.1)
        }

        let directCollectArguments = try call(with: names.kkFlowCollect, firstArgument: directCollectHandle)
        #expect(directCollectArguments.count == 3)
        #expect(directCollectArguments[1] == directCollectClosure)

        let directLatestArguments = try call(with: names.kkFlowCollectLatest, firstArgument: directLatestHandle)
        #expect(directLatestArguments == [directLatestHandle, directLatestClosure, directLatestEnvironment])

        let bridgeCollectArguments = try call(with: names.kkFlowCollect, firstArgument: bridgeCollectHandle)
        #expect(bridgeCollectArguments.count == 3)
        #expect(bridgeCollectArguments[1] == bridgeCollectClosure)
        let bridgeCollectWithEnvironment = try #require(calls.first {
            $0.0 == names.kkFlowCollect && $0.1 == [bridgeCollectHandle, bridgeCollectClosure, bridgeCollectEnvironment]
        }?.1)
        #expect(bridgeCollectWithEnvironment == [bridgeCollectHandle, bridgeCollectClosure, bridgeCollectEnvironment])

        let bridgeLatestArguments = try call(with: names.kkFlowCollectLatest, firstArgument: bridgeCollectLatestHandle)
        #expect(bridgeLatestArguments.count == 3)
        #expect(bridgeLatestArguments[1] == bridgeCollectLatestClosure)
        let bridgeLatestWithEnvironment = try #require(calls.first {
            $0.0 == names.kkFlowCollectLatest && $0.1 == [bridgeCollectLatestHandle, bridgeCollectLatestClosure, bridgeCollectLatestEnvironment]
        }?.1)
        #expect(bridgeLatestWithEnvironment == [bridgeCollectLatestHandle, bridgeCollectLatestClosure, bridgeCollectLatestEnvironment])

        let memberCollectArguments = try call(with: names.kkFlowCollect, firstArgument: memberCollectHandle)
        #expect(memberCollectArguments.count == 3)
        #expect(memberCollectArguments[1] == memberCollectClosure)

        let memberLatestArguments = try call(with: names.kkFlowCollectLatest, firstArgument: memberLatestHandle)
        #expect(memberLatestArguments.count == 3)
        #expect(memberLatestArguments[1] == memberLatestClosure)

        let zeroConstants = Set(rewritten.instructions.compactMap { instruction -> KIRExprID? in
            guard case let .constValue(result, .intLiteral(value)) = instruction, value == 0 else { return nil }
            return result
        })
        for arguments in [directCollectArguments, bridgeCollectArguments, bridgeLatestArguments, memberCollectArguments, memberLatestArguments] {
            #expect(arguments.last.map(zeroConstants.contains) == true)
        }

        #expect(calls.contains { $0.0 == collect && $0.1.first == unsupportedHandle && $0.1.count == 4 })
        #expect(calls.contains { $0.0 == collect && $0.1.first == untrackedHandle && $0.1.count == 2 })
    }

    @Test
    func preservesSourceDeclaredCollectCallInNormalKIR() throws {
        let ctx = try loweringContext(from: """
        package kotlinx.coroutines.flow

        suspend fun Flow<Int>.collect(action: suspend (Int) -> Unit) {
            action(91)
        }

        suspend fun sourceShadow(source: Flow<Int>, prefix: String) {
            source.collect { value -> prefix.length + value }
        }
        """, includeStdlib: false)
        let module: KIRModule = try #require(ctx.kir)
        #expect(findAllKIRFunctions(in: module).contains {
            ctx.interner.resolve($0.name).contains("sourceShadow")
        })
        let calls = findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> (SymbolID?, String)? in
                switch instruction {
                case let .call(symbol, callee, _, _, _, _, _, _),
                     let .virtualCall(symbol, callee, _, _, _, _, _, _):
                    return (symbol, ctx.interner.resolve(callee))
                default:
                    return nil
                }
            }
        }
        #expect(calls.contains { $0.0 != nil && $0.1 == "kk_suspend_collect" })
        #expect(!calls.contains { $0.1 == "kk_flow_collect" })
    }

    private func flowLoweringNames(interner: StringInterner) -> FlowLoweringNames {
        FlowLoweringNames(
            flow: interner.intern("flow"), emit: interner.intern("emit"),
            collect: interner.intern("collect"), collectLatest: interner.intern("collectLatest"),
            map: interner.intern("map"), filter: interner.intern("filter"),
            take: interner.intern("take"), transform: interner.intern("transform"),
            single: interner.intern("single"), takeWhile: interner.intern("takeWhile"),
            dropWhile: interner.intern("dropWhile"), flatMapConcat: interner.intern("flatMapConcat"),
            flatMapMerge: interner.intern("flatMapMerge"), flatMapLatest: interner.intern("flatMapLatest"),
            combine: interner.intern("combine"), zip: interner.intern("zip"), merge: interner.intern("merge"),
            buffer: interner.intern("buffer"), conflate: interner.intern("conflate"), flowOn: interner.intern("flowOn"),
            debounce: interner.intern("debounce"), sample: interner.intern("sample"),
            catchHandler: interner.intern("catch"), retry: interner.intern("retry"), retryWhen: interner.intern("retryWhen"),
            toList: interner.intern("toList"), first: interner.intern("first"),
            kkFlowCreate: interner.intern("kk_flow_create"), kkFlowEmit: interner.intern("kk_flow_emit"),
            kkFlowCollect: interner.intern("kk_flow_collect"), kkFlowCollectLatest: interner.intern("__kk_flow_collectLatest"),
            kkFlowRetain: interner.intern("__kk_flow_retain"), kkFlowRelease: interner.intern("__kk_flow_release"),
            kkFlowToList: interner.intern("__kk_flow_to_list"), kkFlowFirst: interner.intern("__kk_flow_first"),
            kkFlowSingle: interner.intern("__kk_flow_single"), kkFlowZip: interner.intern("__kk_flow_zip"),
            kkFlowCombine: interner.intern("__kk_flow_combine"), kkFlowMerge: interner.intern("__kk_flow_merge"),
            kkFlowFlatMapConcat: interner.intern("__kk_flow_flat_map_concat"),
            kkFlowFlatMapMerge: interner.intern("__kk_flow_flat_map_merge"),
            kkFlowFlatMapLatest: interner.intern("__kk_flow_flat_map_latest")
        )
    }
}

private extension FlowCollectInvocationKind {
    static var allCasesForTests: [FlowCollectInvocationKind] {
        [.directCollect, .directCollectLatest, .runtimeCollect, .runtimeCollectLatest, .memberCollect, .memberCollectLatest]
    }
}
