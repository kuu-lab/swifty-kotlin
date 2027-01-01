#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct CollectionCallPropagationTests {
    private typealias State = CollectionLiteralLoweringSupport.CollectionRewriteState

    private struct Fixture {
        let interner = StringInterner()
        let arena = KIRArena()

        func temporary() -> KIRExprID {
            arena.appendTemporary(type: nil)
        }

        func call(_ name: String, _ arguments: [KIRExprID] = [], result: KIRExprID?) -> KIRInstruction {
            .call(callee: interner.intern(name), arguments: arguments, result: result, canThrow: false)
        }

        func scan(_ body: [KIRInstruction]) -> State {
            let function = KIRFunction(
                symbol: SymbolID(rawValue: 1000), name: interner.intern("probe"), params: [],
                returnType: TypeSystem().unitType, body: body + [.returnUnit],
                isSuspend: false, isInline: false
            )
            var state = State()
            CollectionLiteralLoweringSupport().collectInitialCollectionExprIDs(
                function: function, lookup: CollectionLiteralLookupTables(interner: interner),
                arena: arena, sema: nil, interner: interner, state: &state
            )
            return state
        }
    }

    @Test(arguments: 0 ..< 8)
    func directOperationResultFacts(receiverFacts: Int) {
        let fixture = Fixture()
        let receiver = fixture.temporary()
        let receiverIsList = receiverFacts & 1 != 0
        let receiverIsMap = receiverFacts & 2 != 0
        let receiverIsRange = receiverFacts & 4 != 0
        let listToMap: Set<String> = [
            "groupBy", "associateBy", "associateWith", "associate", "associateByTo",
            "associateWithTo", "groupByTo",
        ]
        let mapToList: Set<String> = ["map", "toList"]
        let mapToMap: Set<String> = ["filter", "mapValues", "mapKeys", "filterKeys", "filterValues"]
        let listToList: Set<String> = [
            "take", "drop", "reversed", "asReversed", "sorted", "distinct", "shuffled", "scan", "runningFold",
        ]
        let rangeToList: Set<String> = [
            "toList", "map", "mapIndexed", "mapNotNull", "filter", "filterIndexed", "filterNot",
            "chunked", "windowed", "take", "drop", "sorted",
        ]
        let allNames = listToMap.union(mapToList).union(mapToMap).union(listToList).union(rangeToList)
            .union(["userOperation", "associateTo", "toSet"])
        let results = allNames.sorted().map { (name: $0, id: fixture.temporary()) }

        var calls: [KIRInstruction] = []
        if receiverIsList { calls.append(fixture.call("listOf", result: receiver)) }
        if receiverIsMap { calls.append(fixture.call("mapOf", result: receiver)) }
        if receiverIsRange { calls.append(fixture.call("__kk_op_rangeTo", result: receiver)) }
        calls += results.map { fixture.call($0.name, [receiver], result: $0.id) }
        let state = fixture.scan(calls)

        for (name, id) in results {
            let expectedList = (receiverIsMap && mapToList.contains(name))
                || (receiverIsList && listToList.contains(name))
                || (receiverIsRange && rangeToList.contains(name))
            let expectedMap = (receiverIsList && listToMap.contains(name))
                || (receiverIsMap && mapToMap.contains(name))
            #expect(state.listExprIDs.contains(id.rawValue) == expectedList, "List fact for \(name)")
            #expect(state.mapExprIDs.contains(id.rawValue) == expectedMap, "Map fact for \(name)")
        }
    }

    @Test
    func directCallsPropagateThroughCopiesAndUseOnlyTheFirstArgument() {
        let fixture = Fixture()
        let list = fixture.temporary()
        let grouped = fixture.temporary()
        let copied = fixture.temporary()
        let mapped = fixture.temporary()
        let taken = fixture.temporary()
        let unknown = fixture.temporary()
        let missingReceiver = fixture.temporary()
        let laterReceiver = fixture.temporary()
        let state = fixture.scan([
            fixture.call("listOf", result: list),
            fixture.call("groupBy", [list], result: grouped),
            .copy(from: grouped, to: copied),
            fixture.call("mapOf", result: mapped),
            fixture.call("map", [copied], result: mapped),
            fixture.call("take", [mapped], result: taken),
            fixture.call("groupBy", result: missingReceiver),
            fixture.call("groupBy", [unknown, list], result: laterReceiver),
            fixture.call("groupBy", [list], result: nil),
        ])

        #expect(state.mapExprIDs == Set([grouped.rawValue, copied.rawValue, mapped.rawValue]))
        #expect(state.listExprIDs == Set([list.rawValue, mapped.rawValue, taken.rawValue]))
    }
}
#endif

#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SequenceProvenanceFactsTests {
    @Test
    func staticUnsignedSeedStaysAfterLiteralCopyPropagation() {
        let interner = StringInterner()
        let (ctx, types, _) = makeKIRContextWithSema(interner: interner)
        let arena = KIRArena()
        let lookup = CollectionLiteralLookupTables(interner: interner)
        let nullable = arena.appendTemporary(type: types.makeNullable(types.ulongType))
        let intersection = arena.appendTemporary(type: types.make(.intersection([types.nullableNothingType, types.ulongType])))
        let alias = arena.appendTemporary(type: nil)
        let results = (0..<3).map { _ in arena.appendTemporary(type: nil) }
        let calls = zip([nullable, intersection, alias], results).map { value, result in
            KIRInstruction.call(callee: lookup.kkOpRangeToName, arguments: [value, value], result: result, canThrow: false)
        }
        let function = KIRFunction(symbol: SymbolID(rawValue: 1000), name: interner.intern("probe"),
            params: [], returnType: types.unitType, body: [.copy(from: nullable, to: alias)] + calls + [.returnUnit],
            isSuspend: false, isInline: false)
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        CollectionLiteralLoweringSupport().collectInitialCollectionExprIDs(function: function, lookup: lookup,
            arena: arena, sema: ctx.sema, interner: interner, state: &state)
        #expect(state.rangeExprIDs == Set(results.map(\.rawValue)))
        #expect(state.ulongRangeExprIDs == Set(results.prefix(2).map(\.rawValue)))
    }

    @Test
    func accumulationPlanPreservesTrackingAndArgumentCount() throws {
        typealias Planner = LeanSequenceAccumulationRewritePlanner
        for operation in Planner.Operation.allCases {
            for tracked in [false, true] {
                for count in [-1, 0, 1, 2, 3, 4, 255, 256, Int.max] {
                    let result = Planner.decision(.init(
                        operation: operation, isTrackedRuntimeSequence: tracked, argumentCount: count
                    ))
                    if count < 0 || count > 255 {
                        #expect(result == nil)
                        continue
                    }
                    let decision = try #require(result)
                    let applies = tracked && operation != .unsupported && (count == 2 || count == 3)
                    let action: Planner.Action = applies
                        ? (operation == .reduceIndexed ? .reduceIndexed : .reduceIndexedOrNull)
                        : .notApplicable
                    #expect(decision.action == action)
                    #expect(decision.closureEnvironment == (applies && count == 3 ? .forwardArgument : .synthesizeZero))
                }
            }
        }
    }

    private typealias State = CollectionLiteralLoweringSupport.CollectionRewriteState
    private typealias Facts = CollectionLiteralLoweringSupport.ClassificationFacts

    @Test
    func seedCopyUnionStillFeedsResolutionWhilePropagateCopyOverwrites() {
        let box = KIRExprID(rawValue: 1)
        let source = KIRExprID(rawValue: 2)
        let merged = KIRExprID(rawValue: 3)
        var state = State()
        state.insert(.sequence, box)
        state.insert(.sequenceSourceObject, source)

        state.seedCopy(from: box, to: merged)
        state.seedCopy(from: source, to: merged)
        state.resolveSequenceProvenanceConflicts(at: merged)
        // The union claimed both provenances at once; resolution drops both.
        #expect(state[merged].isEmpty)

        // A propagating copy is a reassignment, so the overwritten slot keeps
        // exactly the source facts and never becomes contradictory.
        state.propagateCopy(from: box, to: merged)
        #expect(state[merged] == Facts(.sequence))
        #expect(state.sequenceRuntimeRepresentation(of: merged) == .runtimeBox)
    }

    @Test
    func seedUnionAndConflictResolutionPreserveEveryClassification() throws {
        typealias Classification = CollectionLiteralLoweringSupport.Classification
        let source = KIRExprID(rawValue: 10)
        let destination = KIRExprID(rawValue: 11)
        let box = Facts(.sequence)
        let object = Facts(.sequenceSourceObject)
        let all = Facts(rawValue: Classification.allCases.reduce(UInt32(0)) {
            $0 | Facts($1).rawValue
        })
        let masks = [Facts(), box, object, box.union(object), all,
                     all.subtracting(box), all.subtracting(object)]
            + Classification.allCases.map { Facts($0) }
        for sourceFacts in masks {
            for destinationFacts in masks {
                var state = State()
                state[source] = sourceFacts
                state[destination] = destinationFacts
                let union = sourceFacts.union(destinationFacts)

                state.seedCopy(from: source, to: destination)
                #expect(state[destination] == union)
                #expect(state[source] == sourceFacts)
                state.seedCopy(from: destination, to: destination)
                #expect(state[destination] == union)

                let resolved = try #require(LeanParser.resolveSequenceProvenanceFacts(
                    union.rawValue
                ))
                state.resolveSequenceProvenanceConflicts(at: destination)
                #expect(state[destination] == Facts(rawValue: resolved))
                #expect(state[source] == sourceFacts)
            }
        }
    }

    // MARK: - Real-KIR branch-merge parity

    /// Two branches seeding the same slot with a `RuntimeSequenceBox` and a
    /// source object respectively: the pre-scan union is contradictory, so
    /// the merged slot must lose both provenances while the producers keep
    /// their own confirmed facts. Runs the pass pre-scan over real KIR in
    /// both copy orders; the union is order-independent.
    @Test(arguments: [true, false])
    func branchMergedProvenanceConflictDropsBothFactsAtScanTime(boxCopiedFirst: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let sema = makeSemaModule().ctx
        let types = sema.types
        let symbols = sema.symbols
        let fnType = types.make(.functionType(FunctionType(
            params: [types.anyType],
            returnType: types.anyType
        )))
        let genSymbol = symbols.define(
            kind: .function,
            name: interner.intern("generateSequence"),
            fqName: [interner.intern("kotlin"), interner.intern("sequences"), interner.intern("generateSequence")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: nil,
            parameterTypes: [fnType, fnType],
            returnType: types.anyType
        ), for: genSymbol)

        let seed = arena.appendExpr(.temporary(0))
        let fn = arena.appendExpr(.temporary(1))
        let box = arena.appendExpr(.temporary(2))
        let seedFn = arena.appendExpr(.temporary(3))
        let nextFn = arena.appendExpr(.temporary(4))
        let sourceObject = arena.appendExpr(.temporary(5))
        let merged = arena.appendExpr(.temporary(6))
        let boxCopy = KIRInstruction.copy(from: box, to: merged)
        let sourceCopy = KIRInstruction.copy(from: sourceObject, to: merged)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1000),
            name: interner.intern("probe"),
            params: [],
            returnType: types.unitType,
            body: [
                .call(
                    callee: interner.intern("__kk_sequence_generate"),
                    arguments: [seed, fn],
                    result: box,
                    canThrow: false
                ),
                .call(
                    symbol: genSymbol,
                    callee: interner.intern("kk_fn_generateSequence_25247__13x4B53776966744B5374646c6962_6x6b6f746c696e_9x73657175656e636573_16x67656e657261746553657175656e6365"),
                    arguments: [seedFn, nextFn],
                    result: sourceObject,
                    canThrow: true
                ),
                boxCopiedFirst ? boxCopy : sourceCopy,
                boxCopiedFirst ? sourceCopy : boxCopy,
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        var state = State()
        CollectionLiteralLoweringSupport().collectInitialCollectionExprIDs(
            function: function,
            lookup: CollectionLiteralLookupTables(interner: interner),
            arena: arena,
            sema: sema,
            interner: interner,
            state: &state
        )

        // The union claimed both mutually exclusive provenances at once, so
        // the slot's provenance is dropped entirely; the producers keep
        // their own confirmed facts.
        #expect(!state.sequenceExprIDs.contains(merged.rawValue))
        #expect(!state.sequenceSourceObjectExprIDs.contains(merged.rawValue))
        #expect(state.sequenceRuntimeRepresentation(of: merged) == .unknown)
        #expect(state.sequenceExprIDs.contains(box.rawValue))
        #expect(state.sequenceRuntimeRepresentation(of: box) == .runtimeBox)
        #expect(state.sequenceSourceObjectExprIDs.contains(sourceObject.rawValue))
        #expect(state.sequenceRuntimeRepresentation(of: sourceObject) == .sourceObject)
    }

    /// End-to-end pin for the rewrite-phase interaction: the rewrite pass
    /// re-propagates copies with reassignment (`propagateCopy`) semantics, so
    /// after a linearized branch merge the textually last copy decides the
    /// merged slot's provenance at rewrite time. This is the migration-era
    /// end-to-end behavior and must not change silently.
    @Test(arguments: [true, false])
    func branchMergeEndToEndFollowsTheLastCopyAtRewriteTime(boxCopiedFirst: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let fnType = types.make(.functionType(FunctionType(
            params: [types.anyType],
            returnType: types.anyType
        )))
        let genSymbol = symbols.define(
            kind: .function,
            name: interner.intern("generateSequence"),
            fqName: [interner.intern("kotlin"), interner.intern("sequences"), interner.intern("generateSequence")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: nil,
            parameterTypes: [fnType, fnType],
            returnType: types.anyType
        ), for: genSymbol)

        let seed = arena.appendExpr(.temporary(0))
        let fn = arena.appendExpr(.temporary(1))
        let box = arena.appendExpr(.temporary(2))
        let seedFn = arena.appendExpr(.temporary(3))
        let nextFn = arena.appendExpr(.temporary(4))
        let sourceObject = arena.appendExpr(.temporary(5))
        let merged = arena.appendExpr(.temporary(6))
        let n = arena.appendExpr(.temporary(7))
        let taken = arena.appendExpr(.temporary(8))
        let boxCopy = KIRInstruction.copy(from: box, to: merged)
        let sourceCopy = KIRInstruction.copy(from: sourceObject, to: merged)
        let (module, declID) = makeModule(body: [
            .call(
                callee: interner.intern("__kk_sequence_generate"),
                arguments: [seed, fn],
                result: box,
                canThrow: false
            ),
            .call(
                symbol: genSymbol,
                callee: interner.intern("kk_fn_generateSequence_25247__13x4B53776966744B5374646c6962_6x6b6f746c696e_9x73657175656e636573_16x67656e657261746553657175656e6365"),
                arguments: [seedFn, nextFn],
                result: sourceObject,
                canThrow: true
            ),
            boxCopiedFirst ? boxCopy : sourceCopy,
            boxCopiedFirst ? sourceCopy : boxCopy,
            .call(callee: interner.intern("take"), arguments: [merged, n], result: taken, canThrow: true),
            .returnUnit,
        ], interner: interner, arena: arena)
        try CollectionLiteralLoweringPass().run(module: module, ctx: ctx)
        let callees = calleesInDecl(declID, module: module, interner: interner)
        // boxCopiedFirst means the source-object copy is textually last, so
        // the merged slot ends the rewrite phase with source-object facts and
        // `take` is not rewritten; the reverse order ends with runtime-box
        // facts and rewrites.
        if boxCopiedFirst {
            #expect(
                !callees.contains("kk_sequence_take"),
                "last-copy source-object provenance must not rewrite take, got: \(callees)"
            )
            #expect(callees.contains("take"), "bundled take call should survive, got: \(callees)")
        } else {
            #expect(
                callees.contains("kk_sequence_take"),
                "last-copy runtime-box provenance should rewrite take, got: \(callees)"
            )
        }
    }

    /// Control for the merge scenario: a slot seeded only from the
    /// runtime-box branch keeps its provenance, so `take` rewrites.
    @Test
    func singleBranchRuntimeBoxCopyStillRewritesTake() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let seed = arena.appendExpr(.temporary(0))
        let fn = arena.appendExpr(.temporary(1))
        let box = arena.appendExpr(.temporary(2))
        let merged = arena.appendExpr(.temporary(3))
        let n = arena.appendExpr(.temporary(4))
        let taken = arena.appendExpr(.temporary(5))
        let (module, declID) = makeModule(body: [
            .call(
                callee: interner.intern("__kk_sequence_generate"),
                arguments: [seed, fn],
                result: box,
                canThrow: false
            ),
            .copy(from: box, to: merged),
            .call(callee: interner.intern("take"), arguments: [merged, n], result: taken, canThrow: true),
            .returnUnit,
        ], interner: interner, arena: arena)
        try CollectionLiteralLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner))
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(
            callees.contains("kk_sequence_take"),
            "unmerged runtime-box provenance should still rewrite take, got: \(callees)"
        )
    }

    /// Control for the merge scenario: a slot seeded only from the
    /// source-object branch keeps source-backed provenance, so `take` does
    /// not rewrite even without any contradiction.
    @Test
    func singleBranchSourceObjectCopyKeepsBundledTake() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let (ctx, types, symbols) = makeKIRContextWithSema(interner: interner)
        let fnType = types.make(.functionType(FunctionType(
            params: [types.anyType],
            returnType: types.anyType
        )))
        let genSymbol = symbols.define(
            kind: .function,
            name: interner.intern("generateSequence"),
            fqName: [interner.intern("kotlin"), interner.intern("sequences"), interner.intern("generateSequence")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: nil,
            parameterTypes: [fnType, fnType],
            returnType: types.anyType
        ), for: genSymbol)
        let seedFn = arena.appendExpr(.temporary(0))
        let nextFn = arena.appendExpr(.temporary(1))
        let sourceObject = arena.appendExpr(.temporary(2))
        let merged = arena.appendExpr(.temporary(3))
        let n = arena.appendExpr(.temporary(4))
        let taken = arena.appendExpr(.temporary(5))
        let (module, declID) = makeModule(body: [
            .call(
                symbol: genSymbol,
                callee: interner.intern("kk_fn_generateSequence_25247__13x4B53776966744B5374646c6962_6x6b6f746c696e_9x73657175656e636573_16x67656e657261746553657175656e6365"),
                arguments: [seedFn, nextFn],
                result: sourceObject,
                canThrow: true
            ),
            .copy(from: sourceObject, to: merged),
            .call(callee: interner.intern("take"), arguments: [merged, n], result: taken, canThrow: true),
            .returnUnit,
        ], interner: interner, arena: arena)
        try CollectionLiteralLoweringPass().run(module: module, ctx: ctx)
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(
            !callees.contains("kk_sequence_take"),
            "unmerged source-object provenance must not rewrite take, got: \(callees)"
        )
        #expect(callees.contains("take"), "bundled take call should survive, got: \(callees)")
    }

    // MARK: - Helpers

    private func makeKIRContextWithSema(
        interner: StringInterner
    ) -> (KIRContext, TypeSystem, SymbolTable) {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diag = DiagnosticEngine()
        let sema = makeSemaModule(symbols: symbols, types: types, diagnostics: diag).ctx
        let ctx = makeKIRContext(
            moduleName: "SequenceProvenanceFactsParity",
            interner: interner,
            sema: sema,
            diagnostics: diag
        )
        return (ctx, types, symbols)
    }
}
#endif
