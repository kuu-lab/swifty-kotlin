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
