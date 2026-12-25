@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListUnzipDirectCallTests {
    @Test func trackedListDoesNotEmitRemovedUnzipBridge() {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let ctx = makeKIRContext(interner: interner)
        let lookup = CollectionLiteralLookupTables(interner: interner)
        let pass = CollectionLiteralConstructionLoweringPass(
            sourceBackedPreservation: SourceBackedCallPreservationPolicy()
        )
        let receiver = arena.appendTemporary(type: nil)
        let result = arena.appendTemporary(type: nil)
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        state.listExprIDs.insert(receiver.rawValue)
        var emitted = KIRLoweringEmitContext()

        #expect(!pass.rewriteTransformHigherOrderCollectionCall(
            callee: interner.intern("unzip"), arguments: [receiver],
            result: result, canThrow: true, thrownResult: nil, module: module,
            ctx: ctx, lookup: lookup, state: &state, loweredBody: &emitted
        ))
        #expect(emitted.isEmpty)
        #expect(!state.listExprIDs.contains(result.rawValue))
    }
}
