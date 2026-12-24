@testable import CompilerCore
import Testing

@Suite
struct SequenceConversionVirtualCallTests {
    @Test(arguments: ["toList", "toSet", "toMap", "max", "maxOrNull", "minOrNull"])
    func terminalNameDoesNotRewriteVirtualDispatch(name: String) {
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
        let result = arena.appendTemporary(type: nil)
        let thrown = arena.appendTemporary(type: nil)
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        state.sequenceExprIDs.insert(receiver.rawValue)
        var emitted = KIRLoweringEmitContext()

        #expect(!pass.rewriteVirtualCallInstruction(
            symbol: nil, callee: interner.intern(name), receiver: receiver,
            arguments: [], result: result, origCanThrow: true, origThrownResult: thrown,
            context: context, state: &state, loweredBody: &emitted
        ))
        #expect(emitted.isEmpty)
        #expect(!state.listExprIDs.contains(result.rawValue))
        #expect(!state.setExprIDs.contains(result.rawValue))
        #expect(!state.mapExprIDs.contains(result.rawValue))
    }
}
