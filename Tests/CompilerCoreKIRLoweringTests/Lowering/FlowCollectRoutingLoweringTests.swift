@testable import CompilerCore
import RuntimeABI
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowCollectRoutingLoweringTests {

    @Test(arguments: ["map", "filter", "take", "catch", "retry", "retryWhen"], [(false, false), (false, true), (true, false), (true, true)])
    func flowAnalysisTracksOnlySupportedLambdaOperatorArities(
        operation: String, mode: (Bool, Bool)
    ) throws {
        let (isVirtual, extraArgument) = mode
        let interner = StringInterner()
        let names = FlowLoweringNames(interner: interner)
        let arena = KIRArena()
        let handle = arena.appendTemporary()
        let output = arena.appendTemporary()
        let payload = arena.appendExpr(.intLiteral(0))
        let environment = arena.appendExpr(.intLiteral(0))
        let args = extraArgument ? [payload, environment] : [payload]
        let callee = interner.intern(operation)
        let operatorCall: KIRInstruction = isVirtual
            ? .virtualCall(callee: callee, receiver: handle, arguments: args, result: output,
                           canThrow: false, dispatch: .vtable(slot: 0))
            : .call(callee: callee, arguments: [handle] + args, result: output, canThrow: false)
        let body: [KIRInstruction] = [
            .call(callee: names.flow, arguments: [payload], result: handle, canThrow: false),
            operatorCall,
            .call(callee: names.toList, arguments: [output], result: nil, canThrow: false),
            .returnUnit,
        ]
        let functionID = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("test"), params: [],
            returnType: TypeSystem().unitType, body: body, isSuspend: true, isInline: false
        )))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [functionID])], arena: arena)
        CoroutineLoweringPass().lowerFlowExpressions(module: module, ctx: makeKIRContext(interner: interner))
        let function = try #require(arena.decl(functionID)?.function)
        let callees = function.body.compactMap { instruction -> InternedString? in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
            return callee
        }
        // The direct three-argument analysis subset is intentionally narrower
        // than the two-argument subset, and virtual operators need one argument.
        let tracked = !extraArgument || (!isVirtual && operation != "take" && operation != "retry")
        #expect(callees.contains(names.kkFlowToList) == tracked)
        #expect(callees.contains(names.toList) == !tracked)
        #expect(function.body.count == function.instructionLocations.count)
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

    @Test(arguments: [
        ("toList", "direct"), ("first", "direct"), ("single", "direct"),
        ("toList", "member"), ("first", "member"), ("single", "member"),
        ("toList", "bridge"), ("first", "bridge"),
    ], [false, true])
    func terminalRoutesPreserveDeclarationAndConsumeContracts(route: (String, String), borrowed: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let arena = fixture.kirArena
        let names = flowLoweringNames(interner: interner)
        let source = interner.intern(route.0)
        let runtime = route.0 == "toList" ? names.kkFlowToList
            : route.0 == "first" ? names.kkFlowFirst : names.kkFlowSingle
        let declared = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["fixture", route.0])
        let handle = borrowed ? arena.appendExpr(.symbolRef(declared)) : arena.appendTemporary()
        let extra = arena.appendExpr(.intLiteral(99))
        let result = arena.appendTemporary(), thrown = arena.appendTemporary()
        let bridge = route.1 == "bridge", member = route.1 == "member"
        func instruction(symbol: SymbolID?) -> KIRInstruction {
            if member {
                return .virtualCall(symbol: symbol, callee: source, receiver: handle, arguments: [],
                                    result: result, canThrow: true, thrownResult: thrown, dispatch: .vtable(slot: 0))
            }
            return .call(symbol: symbol, callee: bridge ? runtime : source,
                         arguments: bridge ? [handle, extra] : [handle], result: result, canThrow: true,
                         thrownResult: thrown, isSuperCall: true, qualifiedSuperType: declared)
        }
        func rewrite(_ instruction: KIRInstruction) -> ([KIRInstruction], Set<Int32>, [Int32: Int]) {
            var flows: Set<Int32> = [handle.rawValue]
            var counts = [handle.rawValue: 1]
            let output = CoroutineLoweringPass().rewriteFlowInstructions(
                originalBody: [instruction], originalLocations: [], module: KIRModule(files: [], arena: arena),
                ctx: makeKIRContext(interner: interner, sema: fixture.sema),
                flowExprIDs: &flows, remainingConsumes: &counts, symbolByExprRaw: [:],
                names: names, isFlowScopeFunction: false
            )
            return (output.instructions, flows, counts)
        }
        let (body, flows, counts) = rewrite(instruction(symbol: bridge ? declared : nil))
        let calls = kirCalls(in: body)
        let terminal = try #require(calls.first { $0.callee == runtime })
        let release = try #require(calls.first { $0.callee == names.kkFlowRelease })
        try #require(terminal.arguments.count == 2)
        #expect(terminal.symbol == (bridge ? declared : nil))
        #expect(terminal.result == result && terminal.canThrow == (route.0 == "single") && terminal.thrownResult == nil)
        guard case let .call(_, _, _, _, _, _, isSuperCall, qualifiedSuper) = body[terminal.index] else {
            Issue.record("expected terminal call")
            return
        }
        #expect(isSuperCall == !member && qualifiedSuper == nil)
        #expect(body[..<terminal.index].contains(.constValue(result: terminal.arguments[1], value: .intLiteral(0))))
        #expect(terminal.index < release.index && release.arguments == [terminal.arguments[0]])
        if borrowed {
            let retain = try #require(calls.first { $0.callee == names.kkFlowRetain })
            #expect(retain.index < terminal.index && retain.arguments == [handle] && retain.result == terminal.arguments[0])
        } else {
            #expect(terminal.arguments[0] == handle)
            #expect(!calls.contains { $0.callee == names.kkFlowRetain })
        }
        #expect(counts[handle.rawValue] == (borrowed ? 1 : 0))
        #expect(!flows.contains(result.rawValue))
        if !bridge {
            let original = instruction(symbol: declared)
            let preserved = rewrite(original)
            #expect(preserved.0 == [original] && preserved.2[handle.rawValue] == 1)
        }
        if route.0 == "single" && !member {
            let rawSingle = KIRInstruction.call(callee: names.kkFlowSingle, arguments: [handle, extra], result: result, canThrow: true)
            #expect(rewrite(rawSingle).0 == [rawSingle])
        }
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

    @Test(arguments: [false, true])
    func directAndMemberOperatorsRetainTheirGuardAndOperandContracts(member: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner, arena = fixture.kirArena
        let names = flowLoweringNames(interner: interner)
        let declared = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["fixture", "operator"])
        let handle = arena.appendExpr(.symbolRef(declared)), result = arena.appendTemporary()
        let operands = [arena.appendExpr(.intLiteral(41)), arena.appendExpr(.intLiteral(82))]
        let ctx = makeKIRContext(interner: interner, sema: fixture.sema)
        let cases: [(InternedString, RuntimeFlowTag?, InternedString, Int)] = [
            (names.map, .map, names.kkFlowEmit, 1), (names.filter, .filter, names.kkFlowEmit, 1),
            (names.take, .take, names.kkFlowEmit, 1), (names.transform, .transform, names.kkFlowEmit, 1),
            (names.takeWhile, .takeWhile, names.kkFlowEmit, 1), (names.dropWhile, .dropWhile, names.kkFlowEmit, 1),
            (names.buffer, .buffer, names.kkFlowEmit, 1), (names.flowOn, .flowOn, names.kkFlowEmit, 1),
            (names.debounce, .debounce, names.kkFlowEmit, 1), (names.sample, .sample, names.kkFlowEmit, 1),
            (names.conflate, .conflate, names.kkFlowEmit, 0),
            (names.flatMapConcat, nil, names.kkFlowFlatMapConcat, 1), (names.flatMapMerge, nil, names.kkFlowFlatMapMerge, 1),
            (names.flatMapLatest, nil, names.kkFlowFlatMapLatest, 1), (names.zip, nil, names.kkFlowZip, 2),
            (names.combine, nil, names.kkFlowCombine, 2), (names.merge, nil, names.kkFlowMerge, 1),
            (names.catchHandler, .catchHandler, names.kkFlowEmit, 1), (names.retry, .retry, names.kkFlowEmit, 1),
            (names.retryWhen, .retryWhen, names.kkFlowEmit, 1),
        ]
        func rewrite(_ instruction: KIRInstruction, tracked: Bool = true) -> ([KIRInstruction], Set<Int32>) {
            var flows: Set<Int32> = tracked ? [handle.rawValue] : []
            var counts = [handle.rawValue: 1]
            let output = CoroutineLoweringPass().rewriteFlowInstructions(
                originalBody: [instruction], originalLocations: [], module: KIRModule(files: [], arena: arena),
                ctx: ctx, flowExprIDs: &flows, remainingConsumes: &counts,
                symbolByExprRaw: [:], names: names, isFlowScopeFunction: false
            )
            return (output.instructions, flows)
        }
        for (name, tag, runtime, count) in cases {
            let args = Array(operands.prefix(count))
            func source(symbol: SymbolID? = nil, operands: [KIRExprID]) -> KIRInstruction {
                if member {
                    return .virtualCall(symbol: symbol, callee: name, receiver: handle, arguments: operands,
                                        result: result, canThrow: true, dispatch: .vtable(slot: 0))
                }
                return .call(symbol: symbol, callee: name, arguments: [handle] + operands,
                             result: result, canThrow: true, isSuperCall: true)
            }
            let original = source(operands: args)
            let (body, flows) = rewrite(original)
            let calls = kirCalls(in: body)
            let launch = try #require(calls.first { $0.callee == runtime })
            let retain = try #require(calls.first { $0.callee == names.kkFlowRetain })
            let release = try #require(calls.first { $0.callee == names.kkFlowRelease })
            let retained = try #require(retain.result)
            #expect(retain.index < launch.index && launch.index < release.index)
            #expect(retain.arguments == [handle] && release.arguments == [retained])
            #expect(launch.arguments.first == retained && launch.result == result && !launch.canThrow)
            #expect(flows.contains(result.rawValue))
            guard case let .call(_, _, _, _, _, _, superCall, _) = body[launch.index] else {
                Issue.record("expected operator runtime call")
                return
            }
            #expect(superCall == (!member && tag != nil))
            if let tag {
                try #require(launch.arguments.count == 3)
                #expect(body[..<launch.index].contains(.constValue(result: launch.arguments[2], value: .intLiteral(tag.rawValue))))
                if count == 0 {
                    #expect(body[..<retain.index].contains(.constValue(result: launch.arguments[1], value: .intLiteral(0))))
                } else {
                    #expect(launch.arguments[1] == args.first)
                }
            } else {
                #expect(launch.arguments == [retained] + args)
            }
            let selected = source(symbol: declared, operands: args)
            let malformed = source(operands: args + [operands[0]])
            #expect(rewrite(selected).0 == [selected])
            #expect(rewrite(malformed).0 == [malformed])
            #expect(rewrite(original, tracked: false).0 == [original])
        }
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

    @Test(arguments: [false, true])
    func scopeWorklistFollowsSelectedAndNamedCallsAndSymbolReferences(virtual: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let unitType = TypeSystem().unitType
        let emissionBridge = interner.intern("kk_flow_emit")
        let names = ["owner", "seed", "selected", "sharedName", "sharedName", "referenced", "outside"]
            .map(interner.intern)
        let symbols = names.indices.map { SymbolID(rawValue: Int32($0 + 1)) }
        let seed = arena.appendTemporary()
        let referenced = arena.appendTemporary()
        let emitted = arena.appendExpr(.intLiteral(7))
        let body: [KIRInstruction] = [
            .call(callee: interner.intern("emit"), arguments: [emitted], result: nil, canThrow: false),
            .returnUnit,
        ]
        let call: KIRInstruction = virtual
            ? .virtualCall(symbol: symbols[2], callee: names[3], receiver: referenced,
                           arguments: [referenced, referenced], result: nil, canThrow: false,
                           dispatch: .vtable(slot: 0))
            : .call(symbol: symbols[2], callee: names[3], arguments: [referenced, referenced],
                    result: nil, canThrow: false)
        let ownerBody: [KIRInstruction] = [
            .constValue(result: seed, value: .symbolRef(symbols[1])),
            .call(callee: interner.intern("flow"), arguments: [seed], result: nil, canThrow: false),
            .returnUnit,
        ]
        let seedBody: [KIRInstruction] = [
            .constValue(result: referenced, value: .symbolRef(symbols[5])),
            call,
            .call(symbol: SymbolID(rawValue: 99), callee: interner.intern("missing"),
                  arguments: [], result: nil, canThrow: false),
            .returnUnit,
        ]
        let recursiveBody = [
            KIRInstruction.call(symbol: symbols[1], callee: names[1], arguments: [],
                                result: nil, canThrow: false),
        ] + body
        let bodies = [ownerBody, seedBody, recursiveBody, body, body, body, body]
        let declarations = names.indices.map { index in
            arena.appendDecl(.function(KIRFunction(
                symbol: symbols[index], name: names[index], params: [],
                returnType: unitType, body: bodies[index], isSuspend: true, isInline: false
            )))
        }
        let unrelatedAlias = arena.appendTemporary()
        let unrelatedBody: [KIRInstruction] = [
            .constValue(result: referenced, value: .symbolRef(symbols[6])),
            .copy(from: referenced, to: unrelatedAlias),
            .returnUnit,
        ]
        let unrelatedFunction = KIRFunction(
            symbol: SymbolID(rawValue: 100), name: interner.intern("unrelated"),
            params: [], returnType: unitType, body: unrelatedBody, isSuspend: false, isInline: false
        )
        let unrelatedID = arena.appendDecl(.function(unrelatedFunction))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0),
            decls: declarations + [unrelatedID])], arena: arena)

        CoroutineLoweringPass().lowerFlowExpressions(module: module, ctx: makeKIRContext(interner: interner))
        let untouched = try #require(arena.decl(unrelatedID)?.function)
        #expect(untouched.body == unrelatedFunction.body)
        #expect(untouched.instructionLocations == unrelatedFunction.instructionLocations)

        for index in 2...6 {
            guard case let .function(function)? = arena.decl(declarations[index]) else {
                Issue.record("Expected a scope worklist function")
                return
            }
            let rewritten = function.body.contains { instruction in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                return callee == emissionBridge
            }
            #expect(rewritten == (index != 6))
        }
    }

    @Test
    func preservesCompiledVirtualCollectReferenceThunk() throws {
        let ctx = try loweringContext(from: """
        package kotlinx.coroutines.flow
        public interface Flow<out T> {
            suspend fun collect(collector: FlowCollector<T>)
        }
        public fun interface FlowCollector<in T> {
            suspend fun emit(value: T)
        }
        public suspend fun <T> Flow<T>.collect(collector: suspend (T) -> Unit) {}
        fun <T> reference(source: Flow<T>): suspend (suspend (T) -> Unit) -> Unit = source::collect
        fun <T> memberReference(source: Flow<T>): suspend (FlowCollector<T>) -> Unit = source::collect
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let member = try #require(sema.symbols.lookup(fqName: ["kotlinx", "coroutines", "flow", "Flow", "collect"].map(ctx.interner.intern)))
        let bodies = findAllKIRFunctions(in: module).flatMap(\.body)
        #expect(bodies.contains {
            guard case let .virtualCall(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == member
        })
        #expect(!bodies.contains {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "kk_flow_collect"
        })
    }

    @Test func emptyCompiledBodyDoesNotEstablishFlowCallAuthority() {
        let arena = KIRArena()
        let symbol = SymbolID(rawValue: 500)
        _ = arena.appendDecl(.function(KIRFunction(symbol: symbol, name: StringInterner().intern("collect"),
            params: [], returnType: TypeSystem().unitType, body: [], isSuspend: true, isInline: false)))
        let module = KIRModule(files: [], arena: arena)
        #expect(!FlowDeclarationAuthority.hasCompiledDefinition(symbol, in: module))
        #expect(!FlowDeclarationAuthority.hasCompiledDefinition(nil, in: module))
    }

}

private extension FlowCollectInvocationKind {
    static var allCasesForTests: [FlowCollectInvocationKind] {
        [.directCollect, .directCollectLatest, .runtimeCollect, .runtimeCollectLatest, .memberCollect, .memberCollectLatest]
    }

}
