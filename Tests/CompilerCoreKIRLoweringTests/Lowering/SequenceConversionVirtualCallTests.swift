@testable import CompilerCore
import Testing

@Suite
struct SequenceConversionVirtualCallTests {
    enum CallShape: String, CaseIterable {
        case toList, toSet, toMap, max, maxOrNull, minOrNull
        case constrainOnce, flatten, shuffled, shuffledWithRandom
        case map, filter, flatMap, flatMapIndexed
        case requireNoNulls, requireNoNullsWithoutTracking, asSequence

        case chunked, chunkedExpandedTransform, unzip, partition
        case groupBy, associate, associateBy, associateWith
        case zipWithNext, zipWithNextTransform
        case plus, plusCollection, plusElement, minus, minusElement

        var name: String {
            switch self {
            case .zipWithNextTransform: "zipWithNext"
            case .plusCollection: "plus"
            case .chunkedExpandedTransform: "chunked"
            case .shuffledWithRandom: "shuffled"
            case .requireNoNullsWithoutTracking: "requireNoNulls"
            default: rawValue
            }
        }

        var argumentCount: Int {
            switch self {
            case .shuffledWithRandom, .map, .filter, .flatMap, .flatMapIndexed, .chunked,
                 .plus, .plusCollection, .plusElement, .minus, .minusElement, .partition,
                 .groupBy, .associate, .associateBy, .associateWith, .zipWithNextTransform: 1
            case .chunkedExpandedTransform: 3
            default: 0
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
        switch shape {
        case .asSequence, .chunked, .chunkedExpandedTransform, .unzip, .partition,
             .groupBy, .associate, .associateBy, .associateWith, .zipWithNext, .zipWithNextTransform:
            state.listExprIDs.insert(receiver.rawValue)
        case .requireNoNullsWithoutTracking: break
        default:
            state.sequenceExprIDs.insert(receiver.rawValue)
        }
        let arguments = (0 ..< shape.argumentCount).map { _ in arena.appendTemporary(type: nil) }
        if shape == .plusCollection, let argument = arguments.first {
            state.listExprIDs.insert(argument.rawValue)
        }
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
    enum WindowedShape: CaseIterable {
        case size, sizeAndStep, sizeStepAndPartial, expandedTransform, setTransform, arrayTransform

        var argumentCount: Int {
            switch self {
            case .size: 1
            case .sizeAndStep: 2
            case .sizeStepAndPartial, .expandedTransform, .setTransform, .arrayTransform: 3
            }
        }

        var hasExpandedTransform: Bool {
            self == .expandedTransform || self == .setTransform || self == .arrayTransform
        }
    }

    @Test(arguments: WindowedShape.allCases)
    func windowedDoesNotRewriteTrackedVirtualDispatch(shape: WindowedShape) {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let lookup = CollectionLiteralLookupTables(interner: interner)
        let sema = SemaModule(
            symbols: SymbolTable(), types: TypeSystem(),
            bindings: BindingTable(), diagnostics: DiagnosticEngine()
        )
        let context = CollectionVirtualCallRewriteLoweringPass.VirtualCallRewriteContext(
            module: module, lookup: lookup, sema: sema, interner: interner
        )
        let pass = CollectionVirtualCallRewriteLoweringPass(
            sourceBackedPreservation: SourceBackedCallPreservationPolicy()
        )
        let receiver = arena.appendTemporary(type: nil)
        let result = arena.appendTemporary(type: nil)
        let thrown = arena.appendTemporary(type: nil)
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        switch shape {
        case .setTransform: state.setExprIDs.insert(receiver.rawValue)
        case .arrayTransform: state.arrayExprIDs.insert(receiver.rawValue)
        default: state.listExprIDs.insert(receiver.rawValue)
        }
        let arguments = (0 ..< shape.argumentCount).map { index in
            if index == 1, shape.hasExpandedTransform {
                return arena.appendExpr(.externSymbolAddress(interner.intern("transform")), type: nil)
            }
            let type = index == 2 && shape == .sizeStepAndPartial ? sema.types.booleanType : nil
            return arena.appendTemporary(type: type)
        }
        var emitted = KIRLoweringEmitContext()

        #expect(!pass.rewriteVirtualCallInstruction(
            symbol: nil, callee: interner.intern("windowed"), receiver: receiver,
            arguments: arguments, result: result, origCanThrow: true, origThrownResult: thrown,
            context: context, state: &state, loweredBody: &emitted
        ))
        #expect(emitted.isEmpty)
        #expect(!state.listExprIDs.contains(result.rawValue))
    }

}
