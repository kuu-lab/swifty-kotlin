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

@Suite
struct ListDestinationCallRewriteTests {
    @Test(arguments: ["associateByTo", "associateWithTo", "groupByTo"], [false, true])
    func invalidListDestinationBridgeDoesNotReplaceCall(name: String, hasEnvironment: Bool) {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let ctx = makeKIRContext(interner: interner)
        let lookup = CollectionLiteralLookupTables(interner: interner)
        let direct = CollectionLiteralConstructionLoweringPass(
            sourceBackedPreservation: SourceBackedCallPreservationPolicy()
        )
        let virtual = CollectionVirtualCallRewriteLoweringPass(
            sourceBackedPreservation: SourceBackedCallPreservationPolicy()
        )
        let virtualContext = CollectionVirtualCallRewriteLoweringPass.VirtualCallRewriteContext(
            module: module, lookup: lookup, sema: nil, interner: interner
        )
        let receiver = arena.appendTemporary(type: nil)
        let destination = arena.appendTemporary(type: nil)
        let result = arena.appendTemporary(type: nil)
        let thrown = arena.appendTemporary(type: nil)
        let arguments = [destination, arena.appendTemporary(type: nil)]
            + (hasEnvironment ? [arena.appendTemporary(type: nil)] : [])
        let callee = interner.intern(name)
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        state.listExprIDs.insert(receiver.rawValue)
        state.mapExprIDs.insert(destination.rawValue)
        var directState = state
        var directBody = KIRLoweringEmitContext()
        var virtualBody = KIRLoweringEmitContext()

        #expect(!direct.rewriteTransformHigherOrderCollectionCall(
            callee: callee, arguments: [receiver] + arguments, result: result,
            canThrow: true, thrownResult: thrown, module: module, ctx: ctx,
            lookup: lookup, state: &directState, loweredBody: &directBody
        ))
        #expect(directBody.isEmpty)
        #expect(!directState.mapExprIDs.contains(result.rawValue))
        #expect(!virtual.rewriteVirtualCallInstruction(
            symbol: nil, callee: callee, receiver: receiver, arguments: arguments,
            result: result, origCanThrow: true, origThrownResult: thrown,
            context: virtualContext, state: &state, loweredBody: &virtualBody
        ))
        #expect(virtualBody.isEmpty)
        #expect(!state.mapExprIDs.contains(result.rawValue))
    }
}
