#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionHOFRewriteLeanTests {

    @Test
    func directCallLoweringUsesLeanPlansForTransformsAndTrackedResults() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: symbols, types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(interner: interner, sema: sema, diagnostics: diagnostics)

        func nominalType(_ name: String, path: [String]) -> TypeID {
            let symbol = symbols.define(
                kind: .interface,
                name: interner.intern(name),
                fqName: path.map(interner.intern),
                declSite: nil,
                visibility: .public,
                flags: []
            )
            return types.make(.classType(ClassType(classSymbol: symbol)))
        }

        let listType = nominalType("List", path: ["kotlin", "collections", "List"])
        let arrayType = nominalType("Array", path: ["kotlin", "Array"])
        let arena = KIRArena()
        func temporary(_ id: Int32, type: TypeID? = nil) -> KIRExprID {
            arena.appendExpr(.temporary(id), type: type)
        }

        let list = temporary(0, type: listType)
        let otherList = temporary(1, type: listType)
        let otherArray = temporary(2, type: arrayType)
        let transform = temporary(3)
        let environment = temporary(4)
        let plainZipResult = temporary(5, type: listType)
        let zipTransformResult = temporary(6, type: listType)
        let zipCapturedResult = temporary(7, type: listType)
        let nextResult = temporary(8, type: listType)
        let nextTransformResult = temporary(9, type: listType)
        let nextCapturedResult = temporary(10, type: listType)
        let chainedResult = temporary(11, type: listType)
        let zipThrown = temporary(12, type: types.anyType)
        let zipCapturedThrown = temporary(13, type: types.anyType)
        let nextThrown = temporary(14, type: types.anyType)
        let nextCapturedThrown = temporary(15, type: types.anyType)
        let genericArrayResult = temporary(16, type: listType)
        let genericArrayTransformResult = temporary(17, type: listType)
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: [
                .call(callee: interner.intern("zip"), arguments: [list, otherList], result: plainZipResult, canThrow: false),
                .call(callee: interner.intern("zip"), arguments: [list, otherList, transform], result: zipTransformResult, canThrow: true, thrownResult: zipThrown),
                .call(callee: interner.intern("zip"), arguments: [list, otherList, transform, environment], result: zipCapturedResult, canThrow: true, thrownResult: zipCapturedThrown),
                .call(callee: interner.intern("zip"), arguments: [zipTransformResult, otherList], result: chainedResult, canThrow: false),
                .call(callee: interner.intern("zipWithNext"), arguments: [list], result: nextResult, canThrow: false),
                .call(callee: interner.intern("zipWithNext"), arguments: [list, transform], result: nextTransformResult, canThrow: true, thrownResult: nextThrown),
                .call(callee: interner.intern("zipWithNext"), arguments: [list, transform, environment], result: nextCapturedResult, canThrow: true, thrownResult: nextCapturedThrown),
                .call(callee: interner.intern("zip"), arguments: [list, otherArray], result: genericArrayResult, canThrow: false),
                .call(callee: interner.intern("zip"), arguments: [list, otherArray, transform], result: genericArrayTransformResult, canThrow: true, thrownResult: zipThrown),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)

        try CollectionLiteralLoweringPass().run(module: module, ctx: ctx)

        let lowered = try #require(module.arena.decl(declID)?.function)
        let calls = lowered.body.compactMap { instruction -> (String, [KIRExprID], Bool, KIRExprID?)? in
            guard case let .call(_, callee, arguments, _, canThrow, thrownResult, _, _) = instruction else {
                return nil
            }
            return (interner.resolve(callee), arguments, canThrow, thrownResult)
        }
        #expect(calls.filter { $0.0 == "zip" }.count == 2)
        #expect(calls.contains { $0.0 == "zip" && $0.1 == [list, otherArray] })
        #expect(calls.contains { $0.0 == "zip" && $0.1 == [list, otherArray, transform] })

        // Transformed calls must keep their environment and distinct thrown
        // results, regardless of the chosen implementation symbol.
        for thrown in [zipCapturedThrown, nextCapturedThrown] {
            #expect(calls.contains { $0.1.last == environment && $0.2 && $0.3 == thrown })
        }
        #expect(calls.contains { $0.1.first == zipTransformResult })
        for copiedResult in [plainZipResult, zipTransformResult, zipCapturedResult, nextResult, nextTransformResult, nextCapturedResult] {
            #expect(lowered.body.contains {
                if case let .copy(_, to) = $0 { return to == copiedResult }
                return false
            })
        }
    }
}
#endif

#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct CollectionMemberRewritePlannerTests {
    private enum Operation {
        case size
        case count
        case isEmpty
    }

    private enum Fact: Hashable {
        case list
        case map
        case set
        case array
        case range
        case ulongRange
    }

    private struct Outcome {
        let rewritten: Bool
        let callee: String?
        let thrownResult: KIRExprID?
        let canThrow: Bool?
    }

    private func rewrite(
        _ operation: Operation,
        argumentCount: Int = 1,
        facts: Set<Fact>,
        thrownResult: KIRExprID? = nil
    ) -> Outcome {
        let interner = StringInterner()
        let lookup = CollectionLiteralLookupTables(interner: interner)
        let pass = CollectionLiteralConstructionLoweringPass(
            sourceBackedPreservation: SourceBackedCallPreservationPolicy()
        )
        let receiver = KIRExprID(rawValue: 7)
        var arguments = (0 ..< argumentCount).map { KIRExprID(rawValue: Int32($0 + 7)) }
        if !arguments.isEmpty {
            arguments[0] = receiver
        }
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        if facts.contains(.list) { state.listExprIDs.insert(receiver.rawValue) }
        if facts.contains(.map) { state.mapExprIDs.insert(receiver.rawValue) }
        if facts.contains(.set) { state.setExprIDs.insert(receiver.rawValue) }
        if facts.contains(.array) { state.arrayExprIDs.insert(receiver.rawValue) }
        if facts.contains(.range) { state.rangeExprIDs.insert(receiver.rawValue) }
        if facts.contains(.ulongRange) { state.ulongRangeExprIDs.insert(receiver.rawValue) }
        let callee: InternedString = switch operation {
        case .size: lookup.sizeName
        case .count: lookup.countName
        case .isEmpty: lookup.isEmptyName
        }
        var lowered = KIRLoweringEmitContext()
        let thrown = thrownResult ?? KIRExprID(rawValue: 99)
        let rewritten = pass.rewriteCollectionMemberCall(
            callee: callee,
            arguments: arguments,
            result: KIRExprID(rawValue: 50),
            canThrow: true,
            thrownResult: thrown,
            lookup: lookup,
            state: &state,
            loweredBody: &lowered
        )
        guard case let .call(_, loweredCallee, _, _, canThrow, loweredThrownResult, _, _)? = lowered.instructions.first else {
            return Outcome(rewritten: rewritten, callee: nil, thrownResult: nil, canThrow: nil)
        }
        return Outcome(
            rewritten: rewritten,
            callee: interner.resolve(loweredCallee),
            thrownResult: loweredThrownResult,
            canThrow: canThrow
        )
    }

    @Test
    func sizeAndCountPreferListAndRetainThrownResultWithOverlappingFacts() {
        let thrown = KIRExprID(rawValue: 99)
        let facts: Set<Fact> = [.list, .map, .set, .array, .range, .ulongRange]
        for operation in [Operation.size, .count] {
            let outcome = rewrite(operation, facts: facts, thrownResult: thrown)
            #expect(outcome.rewritten)
            #expect(outcome.callee == "__kk_list_size")
            #expect(outcome.thrownResult == thrown)
            #expect(outcome.canThrow == false)
        }
    }

    @Test
    func sizeAndCountPreserveMapSetArrayThenRangePriority() {
        let cases: [(Operation, Set<Fact>, String)] = [
            (.size, [.map, .set, .array, .range, .ulongRange], "__kk_map_size"),
            (.count, [.set, .array, .range], "__kk_set_size"),
            (.size, [.array, .range], "__kk_array_size"),
        ]
        for (operation, facts, expectedCallee) in cases {
            let outcome = rewrite(operation, facts: facts)
            #expect(outcome.rewritten)
            #expect(outcome.callee == expectedCallee)
            #expect(outcome.thrownResult == nil)
        }
        let rangeCount = rewrite(.count, facts: [.range])
        #expect(!rangeCount.rewritten)
        #expect(rangeCount.callee == nil)
    }

    @Test
    func isEmptyPreservesListSetMapThenRangePriority() {
        let thrown = KIRExprID(rawValue: 99)
        let list = rewrite(.isEmpty, facts: [.list, .set, .map, .range, .ulongRange], thrownResult: thrown)
        #expect(list.rewritten)
        #expect(list.callee == "kk_list_is_empty")
        #expect(list.thrownResult == thrown)

        let cases: [(Set<Fact>, String)] = [
            ([.set, .map, .range], "__kk_set_is_empty"),
            ([.map, .range], "__kk_map_is_empty"),
            ([.range], "__kk_range_isEmpty"),
        ]
        for (facts, expectedCallee) in cases {
            let outcome = rewrite(.isEmpty, facts: facts)
            #expect(outcome.rewritten)
            #expect(outcome.callee == expectedCallee)
            #expect(outcome.thrownResult == nil)
        }
    }

    @Test
    func unsignedRangesAndMismatchedAritiesUseSourceFallback() {
        for operation in [Operation.size, .count, .isEmpty] {
            let unsignedRange = rewrite(operation, facts: [.range, .ulongRange])
            #expect(!unsignedRange.rewritten)
            #expect(unsignedRange.callee == nil)
        }

        for operation in [Operation.size, .count, .isEmpty] {
            let missingReceiver = rewrite(operation, argumentCount: 0, facts: [.list])
            #expect(!missingReceiver.rewritten)
            #expect(missingReceiver.callee == nil)

            let wrongArity = rewrite(operation, argumentCount: 2, facts: [.list, .range])
            #expect(!wrongArity.rewritten)
            #expect(wrongArity.callee == nil)
        }
    }

    @Test
    func untrackedReceiversUseSourceFallback() {
        for operation in [Operation.size, .count, .isEmpty] {
            let outcome = rewrite(operation, facts: [])
            #expect(!outcome.rewritten)
            #expect(outcome.callee == nil)
        }
    }
}
#endif

@testable import CompilerCore
import Testing

@Suite
struct CollectionDestinationVirtualCallTests {
    @Test(arguments: [false, true])
    func destinationNameDoesNotRewriteVirtualDispatch(sequenceReceiver: Bool) {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let lookup = CollectionLiteralLookupTables(interner: interner)
        let pass = CollectionVirtualCallRewriteLoweringPass(
            sourceBackedPreservation: SourceBackedCallPreservationPolicy()
        )
        let context = CollectionVirtualCallRewriteLoweringPass.VirtualCallRewriteContext(
            module: module, lookup: lookup, sema: nil, interner: interner
        )
        let receiver = arena.appendTemporary(type: nil)
        let destination = arena.appendTemporary(type: nil)
        let result = arena.appendTemporary(type: nil)
        let thrown = arena.appendTemporary(type: nil)
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        if sequenceReceiver {
            state.sequenceExprIDs.insert(receiver.rawValue)
        } else {
            state.listExprIDs.insert(receiver.rawValue)
        }
        state.listExprIDs.insert(destination.rawValue)
        var emitted = KIRLoweringEmitContext()

        #expect(!pass.rewriteVirtualCallInstruction(
            symbol: nil, callee: lookup.toCollectionName, receiver: receiver,
            arguments: [destination], result: result, origCanThrow: true, origThrownResult: thrown,
            context: context, state: &state, loweredBody: &emitted
        ))
        #expect(!state.listExprIDs.contains(result.rawValue))
    }
}

#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ToCollectionRewriteLeanTests {

    @Test
    func testToCollectionRewriteUsesLeanRoutesAndTracksAliasedResultKinds() {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let ctx = makeKIRContext(interner: interner)
        let lookup = CollectionLiteralLookupTables(interner: interner)
        let pass = CollectionLiteralConstructionLoweringPass(
            sourceBackedPreservation: SourceBackedCallPreservationPolicy()
        )
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        var loweredBody = KIRLoweringEmitContext()

        let listSource = arena.appendTemporary(type: nil)
        let setSource = arena.appendTemporary(type: nil)
        let arraySource = arena.appendTemporary(type: nil)
        let sequenceSource = arena.appendTemporary(type: nil)
        let listDestination = arena.appendTemporary(type: nil)
        let setDestination = arena.appendTemporary(type: nil)
        let listResult = arena.appendTemporary(type: nil)
        let setResult = arena.appendTemporary(type: nil)
        let returnedList = arena.appendTemporary(type: nil)
        let setSourceResult = arena.appendTemporary(type: nil)
        let arrayResult = arena.appendTemporary(type: nil)
        let sequenceResult = arena.appendTemporary(type: nil)

        state.listExprIDs.formUnion([listSource.rawValue, listDestination.rawValue])
        state.setExprIDs.formUnion([setSource.rawValue, setDestination.rawValue])
        state.arrayExprIDs.insert(arraySource.rawValue)
        state.sequenceExprIDs.insert(sequenceSource.rawValue)

        func rewrite(receiver: KIRExprID, destination: KIRExprID, result: KIRExprID) -> Bool {
            pass.rewriteTransformHigherOrderCollectionCall(
                callee: lookup.toCollectionName,
                arguments: [receiver, destination],
                result: result,
                canThrow: false,
                thrownResult: nil,
                module: module,
                ctx: ctx,
                lookup: lookup,
                state: &state,
                loweredBody: &loweredBody
            )
        }

        #expect(rewrite(receiver: listSource, destination: listDestination, result: listResult))
        #expect(state.listExprIDs.contains(listResult.rawValue))
        #expect(rewrite(receiver: listResult, destination: setDestination, result: setResult))
        #expect(state.setExprIDs.contains(setResult.rawValue))
        #expect(rewrite(receiver: setResult, destination: listDestination, result: returnedList))
        #expect(state.listExprIDs.contains(returnedList.rawValue))
        #expect(rewrite(receiver: setSource, destination: setDestination, result: setSourceResult))
        #expect(rewrite(receiver: arraySource, destination: listDestination, result: arrayResult))
        #expect(rewrite(receiver: sequenceSource, destination: setDestination, result: sequenceResult))
    }

}

@Suite
struct RangeCallbackVirtualRewriteTests {
    @Test
    func preservesCallbackArityEffectsAndResultTracking() throws {
        let (sema, _, types, interner) = makeSemaModule()
        let lookup = CollectionLiteralLookupTables(interner: interner)
        let pass = CollectionVirtualCallRewriteLoweringPass(
            sourceBackedPreservation: SourceBackedCallPreservationPolicy()
        )
        // Rows exercise list and scalar callbacks, unsigned and character
        // runtime selection, and both rejected and zero-argument routes.
        let cases: [(callee: InternedString, arity: Int, receiverType: TypeID, charRange: Bool,
                     expected: InternedString?, tagsList: Bool, callback: Bool)] = [
            (lookup.mapName, 1, types.intType, false, lookup.kkRangeMapName, true, true),
            (lookup.filterNotName, 1, types.intType, false, lookup.kkRangeFilterNotName, true, true),
            (lookup.mapIndexedName, 1, types.intType, false, lookup.kkRangeMapIndexedName, true, true),
            (lookup.mapNotNullName, 1, types.intType, false, lookup.kkRangeMapNotNullName, true, true),
            (lookup.filterName, 1, types.intType, false, lookup.kkRangeFilterName, true, true),
            (lookup.filterIndexedName, 1, types.intType, false, lookup.kkRangeFilterIndexedName, true, true),
            (lookup.reduceIndexedName, 1, types.intType, false, lookup.kkRangeReduceIndexedName, false, true),
            (lookup.foldIndexedName, 2, types.intType, false, lookup.kkRangeFoldIndexedName, false, true),
            (lookup.findName, 1, types.intType, false, lookup.kkRangeFindName, false, true),
            (lookup.findLastName, 1, types.intType, false, lookup.kkRangeFindLastName, false, true),
            (lookup.firstName, 1, types.intType, false, lookup.kkRangeFirstPredicateName, false, true),
            (lookup.firstOrNullName, 1, types.intType, false, lookup.kkRangeFirstOrNullPredicateName, false, true),
            (lookup.lastName, 1, types.intType, false, lookup.kkRangeLastPredicateName, false, true),
            (lookup.lastOrNullName, 1, types.intType, false, lookup.kkRangeLastOrNullPredicateName, false, true),
            (lookup.allName, 1, types.intType, false, lookup.kkRangeAllName, false, true),
            (lookup.noneName, 1, types.intType, false, lookup.kkRangeNoneName, false, true),
            (lookup.reduceName, 1, types.intType, false, lookup.kkRangeReduceName, false, true),
            (lookup.foldName, 2, types.uintType, false, interner.intern("__kk_uint_range_fold"), false, true),
            (lookup.forEachName, 1, types.charType, true, lookup.kkCharRangeForEachName, false, true),
            (lookup.anyName, 1, types.uintType, false, interner.intern("__kk_uint_range_any"), false, true),
            (lookup.mapName, 1, types.uintType, false, nil, false, true),
            (lookup.foldName, 1, types.intType, false, nil, false, true),
            (lookup.firstOrNullName, 0, types.intType, false, interner.intern("__kk_range_firstOrNull"), false, false),
            (lookup.mapName, 1, types.ulongType, false, nil, false, true),
            (lookup.firstOrNullName, 1, types.ulongType, false, nil, false, true),
            (lookup.reversedName, 0, types.ulongType, false, nil, false, false),
            (lookup.reversedName, 0, types.intType, false, lookup.kkRangeReversedName, false, false),
            (lookup.reversedName, 0, types.charType, true, lookup.kkRangeReversedName, false, false),
        ]
        for row in cases {
            for hasResult in [false, true] {
                let arena = KIRArena()
                let module = KIRModule(files: [], arena: arena)
                let receiver = arena.appendTemporary(type: row.receiverType)
                let args = (0..<row.arity).map { _ in arena.appendTemporary(type: nil) }
                let result = hasResult ? arena.appendTemporary(type: nil) : nil
                let thrown = arena.appendTemporary(type: nil)
                var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
                state.insert(.range, receiver)
                if row.charRange { state.insert(.charRange, receiver) }
                if row.receiverType == types.ulongType { state.insert(.ulongRange, receiver) }
                var body = KIRLoweringEmitContext()
                let initialCount = arena.expressions.count
                let rewritten = pass.rewriteRangeVirtualCall(
                    callee: row.callee, receiver: receiver, arguments: args, result: result,
                    origCanThrow: true, origThrownResult: thrown, module: module, lookup: lookup,
                    sema: sema, interner: interner, state: &state, loweredBody: &body
                )
                guard let expected = row.expected else {
                    #expect(!rewritten)
                    #expect(body.isEmpty)
                    #expect(arena.expressions.count == initialCount)
                    #expect(state.listExprIDs.isEmpty)
                    continue
                }
                #expect(rewritten)
                if row.callback {
                    let calls = kirCalls(in: body.instructions)
                    try #require(calls.count == 1)
                    let call = try #require(calls.first)
                    let environment = try #require(call.arguments.last)
                    let temporary = try #require(call.result)
                    #expect(call.callee == expected)
                    #expect(call.arguments == [receiver] + args + [environment])
                    #expect(call.canThrow)
                    #expect(call.thrownResult == thrown)
                    #expect(body.instructions.first == .constValue(result: environment, value: .intLiteral(0)))
                    #expect(body.instructions.count == (hasResult ? 3 : 2))
                    #expect(call.index == 1)
                    #expect(arena.expressions.count == initialCount + 2)
                    if let result {
                        #expect(body.instructions.last == .copy(from: temporary, to: result))
                        #expect(state.contains(.list, result) == row.tagsList)
                    }
                    #expect(state.contains(.list, temporary) == row.tagsList)
                } else {
                    #expect(body.instructions == [.call(callee: expected, arguments: [receiver], result: result, canThrow: false)])
                    #expect(arena.expressions.count == initialCount)
                    #expect(state.listExprIDs.isEmpty)
                    if row.callee == lookup.reversedName, let result {
                        #expect(state.contains(.range, result))
                        #expect(state.contains(.charRange, result) == row.charRange)
                        #expect(!state.contains(.ulongRange, result))
                    }
                }
            }
        }
    }
}
#endif
