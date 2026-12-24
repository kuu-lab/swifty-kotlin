@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListGroupingDirectCallTests {
    @Test(arguments: ["groupBy", "associateBy", "associate", "associateWith"], [1, 2, 3, 4])
    func invalidGroupingBridgeDoesNotReplaceCall(name: String, argumentCount: Int) {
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
        let thrown = arena.appendTemporary(type: nil)
        let arguments = (0 ..< argumentCount).map { _ in arena.appendTemporary(type: nil) }
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        state.listExprIDs.insert(receiver.rawValue)
        var emitted = KIRLoweringEmitContext()

        #expect(!pass.rewriteTransformHigherOrderCollectionCall(
            callee: interner.intern(name), arguments: [receiver] + arguments,
            result: result, canThrow: true, thrownResult: thrown, module: module,
            ctx: ctx, lookup: lookup, state: &state, loweredBody: &emitted
        ))
        #expect(emitted.isEmpty)
        #expect(!state.mapExprIDs.contains(result.rawValue))
    }
}
