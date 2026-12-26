@testable import CompilerCore
@testable import CompilerTestSupport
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
        case zip, zipTransform, zipExpandedTransform
        case mapIndexed, mapIndexedNotNull, onEachIndexed, listFlatMapIndexed
        case plus, plusCollection, plusElement, minus, minusElement

        var name: String {
            switch self {
            case .listFlatMapIndexed: "flatMapIndexed"
            case .zipTransform, .zipExpandedTransform: "zip"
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
                 .groupBy, .associate, .associateBy, .associateWith, .zipWithNextTransform, .zip,
                 .mapIndexed, .mapIndexedNotNull, .onEachIndexed, .listFlatMapIndexed: 1
            case .zipTransform: 2
            case .zipExpandedTransform: 3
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
             .groupBy, .associate, .associateBy, .associateWith, .zipWithNext, .zipWithNextTransform,
             .zip, .zipTransform, .zipExpandedTransform,
             .mapIndexed, .mapIndexedNotNull, .onEachIndexed, .listFlatMapIndexed:
            state.listExprIDs.insert(receiver.rawValue)
        case .requireNoNullsWithoutTracking: break
        default:
            state.sequenceExprIDs.insert(receiver.rawValue)
        }
        switch shape {
        case .mapIndexed, .mapIndexedNotNull, .onEachIndexed, .listFlatMapIndexed:
            let callee = interner.intern(shape.name)
            #expect(lookup.collectionHOFRuntimeName(ownerKind: .list, callee: callee, arity: 1) == nil)
            // Both List and Sequence now resolve these operations through ordinary declarations.
            #expect(lookup.collectionHOFRuntimeName(ownerKind: .sequence, callee: callee, arity: 1) == nil)
        default:
            break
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

    @Test(arguments: [false, true])
    func listZipStillLegalizesKnownDirectCalls(hasTransform: Bool) {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let context = makeKIRContext(interner: interner)
        let lookup = CollectionLiteralLookupTables(interner: interner)
        let pass = CollectionLiteralConstructionLoweringPass(
            sourceBackedPreservation: SourceBackedCallPreservationPolicy()
        )
        let receiver = arena.appendTemporary(type: nil)
        let other = arena.appendTemporary(type: nil)
        let result = arena.appendTemporary(type: nil)
        let thrown = arena.appendTemporary(type: nil)
        let arguments = [receiver, other]
            + (hasTransform ? [arena.appendTemporary(type: nil), arena.appendTemporary(type: nil)] : [])
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        state.listExprIDs.insert(receiver.rawValue)
        var emitted = KIRLoweringEmitContext()

        #expect(pass.rewriteTransformHigherOrderCollectionCall(
            callee: interner.intern("zip"), arguments: arguments, result: result,
            canThrow: hasTransform, thrownResult: hasTransform ? thrown : nil,
            module: module, ctx: context, lookup: lookup, state: &state, loweredBody: &emitted
        ))
        let target = hasTransform ? lookup.kkListZipTransformBridgeName : lookup.kkListZipBridgeName
        #expect(emitted.contains { instruction in
            guard case let .call(_, callee, args, _, canThrow, thrownResult, _, _) = instruction else { return false }
            return callee == target && args == arguments && canThrow == hasTransform
                && thrownResult == (hasTransform ? thrown : nil)
        })
    }

    @Test(arguments: ["map", "mapNotNull", "onEach", "flatMap", "flatMapIndexed",
                      "any", "none", "all", "takeWhile", "dropWhile", "takeLastWhile",
                      "dropLastWhile", "mapTo", "flatMapTo", "mapNotNullTo", "mapIndexedTo",
                      "mapIndexedNotNullTo", "flatMapIndexedTo", "associateTo"])
    func missingListRegistryRowsDoNotEmitVirtualInstructions(name: String) {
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
        let callee = interner.intern(name)
        let arity = name.hasSuffix("To") ? 2 : 1
        #expect(lookup.collectionHOFRuntimeName(ownerKind: .list, callee: callee, arity: arity) == nil)
        for argumentCount in arity ... (arity == 2 ? 3 : arity) {
            let receiver = arena.appendTemporary(type: nil)
            let result = arena.appendTemporary(type: nil)
            let args = (0 ..< argumentCount).map { _ in arena.appendTemporary(type: nil) }
            var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
            state.listExprIDs.insert(receiver.rawValue)
            var emitted = KIRLoweringEmitContext()
            #expect(!pass.rewriteVirtualCallInstruction(
                symbol: nil, callee: callee, receiver: receiver, arguments: args, result: result,
                origCanThrow: false, origThrownResult: nil, context: context,
                state: &state, loweredBody: &emitted
            ))
            #expect(emitted.isEmpty)
            #expect(!state.listExprIDs.contains(result.rawValue))
            #expect(!state.mapExprIDs.contains(result.rawValue))
        }
    }

    @Test(arguments: ["forEach", "toCollection"])
    func liveListVirtualRewritesRetainTheirABI(name: String) {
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
        let callee = interner.intern(name)
        let isForEach = name == "forEach"
        let receiver = arena.appendTemporary(type: nil)
        let arg = arena.appendTemporary(type: nil)
        let result = arena.appendTemporary(type: nil)
        let thrown = arena.appendTemporary(type: nil)
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        state.listExprIDs.insert(receiver.rawValue)
        if !isForEach {
            state.listExprIDs.insert(arg.rawValue)
            var emitted = KIRLoweringEmitContext()
            #expect(!pass.rewriteVirtualCallInstruction(
                symbol: nil, callee: callee, receiver: receiver, arguments: [arg], result: result,
                origCanThrow: false, origThrownResult: nil,
                context: context, state: &state, loweredBody: &emitted
            ))
            #expect(emitted.isEmpty)
            #expect(!state.listExprIDs.contains(result.rawValue))
            return
        }
        let expected = lookup.collectionHOFRuntimeName(ownerKind: .list, callee: callee, arity: 1)
        #expect(expected != nil)
        var emitted = KIRLoweringEmitContext()
        #expect(pass.rewriteVirtualCallInstruction(
            symbol: nil, callee: callee, receiver: receiver, arguments: [arg], result: result,
            origCanThrow: isForEach, origThrownResult: isForEach ? thrown : nil,
            context: context, state: &state, loweredBody: &emitted
        ))
        #expect(emitted.contains { instruction in
            guard case let .call(_, target, args, _, canThrow, thrownResult, _, _) = instruction else {
                return false
            }
            return target == expected && args.count == (isForEach ? 3 : 2)
                && Array(args.prefix(2)) == [receiver, arg] && canThrow == isForEach
                && thrownResult == (isForEach ? thrown : nil)
        })
        #expect(state.listExprIDs.contains(result.rawValue) == !isForEach)
    }
}
