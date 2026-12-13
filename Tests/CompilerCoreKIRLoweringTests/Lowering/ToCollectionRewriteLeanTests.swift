#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ToCollectionRewriteLeanTests {
    @Test
    func testLeanPlanDecodesEveryRuntimeAliasAndResultKind() {
        let listSource = plan(receiverList: true, destinationList: true)
        #expect(listSource.runtime == .collection)
        #expect(listSource.aliasesDestination)
        #expect(listSource.resultKind == .list)

        let sequenceSource = plan(receiverSequence: true, destinationSet: true)
        #expect(sequenceSource.runtime == .sequence)
        #expect(sequenceSource.aliasesDestination)
        #expect(sequenceSource.resultKind == .set)

        let unknownSource = plan(destinationList: true)
        #expect(unknownSource.runtime == .none)
        #expect(!unknownSource.aliasesDestination)
        #expect(unknownSource.resultKind == .untracked)
    }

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

        let callees = extractCallees(from: loweredBody.instructions, interner: interner)
        #expect(callees.filter { $0 == "__kk_collection_toCollection" }.count == 5)
        #expect(callees.filter { $0 == "kk_sequence_toCollection" }.count == 1)
    }

    private func plan(
        receiverList: Bool = false,
        receiverSequence: Bool = false,
        destinationList: Bool = false,
        destinationSet: Bool = false
    ) -> LeanToCollectionRewritePlanner.Plan {
        LeanToCollectionRewritePlanner.plan(.init(
            receiverIsList: receiverList,
            receiverIsSet: false,
            receiverIsArray: false,
            receiverIsSequence: receiverSequence,
            destinationIsList: destinationList,
            destinationIsSet: destinationSet
        ))
    }
}
#endif
