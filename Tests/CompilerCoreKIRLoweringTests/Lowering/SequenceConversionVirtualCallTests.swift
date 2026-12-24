@testable import CompilerCore
import Testing

@Suite
struct SequenceConversionVirtualCallTests {
    enum CallShape: String, CaseIterable {
        case toList, toSet, toMap, max, maxOrNull, minOrNull
        case constrainOnce, flatten, shuffled, shuffledWithRandom
        case map, filter, flatMap, flatMapIndexed
        case requireNoNulls, requireNoNullsWithoutTracking, asSequence

        var name: String {
            switch self {
            case .shuffledWithRandom: "shuffled"
            case .requireNoNullsWithoutTracking: "requireNoNulls"
            default: rawValue
            }
        }

        var takesArgument: Bool {
            switch self {
            case .shuffledWithRandom, .map, .filter, .flatMap, .flatMapIndexed: true
            default: false
            }
        }
    }

    @Test(arguments: CallShape.allCases)
    func extensionNameDoesNotRewriteVirtualDispatch(shape: CallShape) {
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
        if shape == .asSequence {
            state.listExprIDs.insert(receiver.rawValue)
        } else if shape != .requireNoNullsWithoutTracking {
            state.sequenceExprIDs.insert(receiver.rawValue)
        }
        let arguments = shape.takesArgument ? [arena.appendTemporary(type: nil)] : []
        var emitted = KIRLoweringEmitContext()

        #expect(!pass.rewriteVirtualCallInstruction(
            symbol: nil, callee: interner.intern(shape.name), receiver: receiver,
            arguments: arguments, result: result, origCanThrow: true, origThrownResult: thrown,
            context: context, state: &state, loweredBody: &emitted
        ))
        #expect(emitted.isEmpty)
        #expect(!state.listExprIDs.contains(result.rawValue))
        #expect(!state.setExprIDs.contains(result.rawValue))
        #expect(!state.mapExprIDs.contains(result.rawValue))
        #expect(!state.sequenceExprIDs.contains(result.rawValue))
    }
}
