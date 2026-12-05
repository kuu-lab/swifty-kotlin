#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite("Sequence accumulation rewrite planner")
struct SequenceAccumulationRewritePlannerTests {
    @Test
    func leanSelectionMatchesTrackedSequenceAndCallShape() throws {
        for operation in LeanSequenceAccumulationRewritePlanner.Operation.allCases {
            for isTracked in [false, true] {
                for argumentCount in 0 ... 4 {
                    let decision = try #require(LeanSequenceAccumulationRewritePlanner.decision(.init(
                        operation: operation,
                        isTrackedRuntimeSequence: isTracked,
                        argumentCount: argumentCount
                    )))
                    let expectedAction: LeanSequenceAccumulationRewritePlanner.Action
                    if !isTracked || !(argumentCount == 2 || argumentCount == 3) {
                        expectedAction = .notApplicable
                    } else {
                        switch operation {
                        case .unsupported:
                            expectedAction = .notApplicable
                        case .reduceIndexed:
                            expectedAction = .reduceIndexed
                        case .reduceIndexedOrNull:
                            expectedAction = .reduceIndexedOrNull
                        }
                    }
                    #expect(decision.action == expectedAction)
                    if expectedAction != .notApplicable {
                        #expect(decision.closureEnvironment == (argumentCount == 2 ? .synthesizeZero : .forwardArgument))
                    }
                }
            }
        }
    }

    @Test
    func generatedScalarBindingResolvesForSupportedAndUnsupportedShapes() {
        let binding = SequenceAccumulationRewritePlanScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(binding != nil)
        #expect(binding?.call(.init(operationCode: 1, isTrackedRuntimeSequence: 1, argumentCount: 2))?.action == 1)
        #expect(binding?.call(.init(operationCode: 2, isTrackedRuntimeSequence: 1, argumentCount: 3))?.action == 2)
        #expect(binding?.call(.init(operationCode: 1, isTrackedRuntimeSequence: 0, argumentCount: 2))?.action == 0)
        #expect(binding?.call(.init(operationCode: 1, isTrackedRuntimeSequence: 1, argumentCount: 4))?.action == 0)
    }

    @Test
    func productionRewriteForwardsClosureAndThrowChannels() throws {
        for operation in [
            LeanSequenceAccumulationRewritePlanner.Operation.reduceIndexed,
            .reduceIndexedOrNull,
        ] {
            for argumentCount in [2, 3] {
                for canThrow in [false, true] {
                    for hasThrownResult in [false, true] {
                        let interner = StringInterner()
                        let arena = KIRArena()
                        let module = KIRModule(files: [], arena: arena)
                        let lookup = CollectionLiteralLoweringRegistry(interner: interner).lookupRegistry.tables
                        let receiver = arena.appendTemporary(type: nil)
                        let lambda = arena.appendTemporary(type: nil)
                        let closure = arena.appendTemporary(type: nil)
                        let result = arena.appendTemporary(type: nil)
                        let thrown = arena.appendTemporary(type: nil)
                        var arguments = [receiver, lambda]
                        if argumentCount == 3 { arguments.append(closure) }
                        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
                        state.sequenceExprIDs.insert(receiver.rawValue)
                        var loweredBody = KIRLoweringEmitContext()
                        let originalThrownResult = hasThrownResult ? thrown : nil
                        let callee = operation == .reduceIndexed
                            ? lookup.kkSequenceReduceIndexedName
                            : lookup.kkSequenceReduceIndexedOrNullName

                        let handled = CollectionLiteralLoweringRegistry(interner: interner)
                            .constructionPass
                            .rewriteAccumulationHigherOrderCollectionCall(
                                callee: callee,
                                arguments: arguments,
                                result: result,
                                canThrow: canThrow,
                                thrownResult: originalThrownResult,
                                module: module,
                                lookup: lookup,
                                state: &state,
                                loweredBody: &loweredBody
                            )

                        #expect(handled)
                        let calls = loweredBody.instructions.compactMap { instruction -> (InternedString, [KIRExprID], KIRExprID?, Bool, KIRExprID?)? in
                            guard case let .call(_, name, callArguments, callResult, callCanThrow, thrownResult, _, _) = instruction else { return nil }
                            return (name, callArguments, callResult, callCanThrow, thrownResult)
                        }
                        let call = try #require(calls.first)
                        let expectedRuntimeName = operation == .reduceIndexed
                            ? lookup.kkSequenceReduceIndexedName
                            : lookup.kkSequenceReduceIndexedOrNullName
                        #expect(call.0 == expectedRuntimeName)
                        #expect(call.1.count == 3)
                        #expect(call.1[0] == receiver)
                        #expect(call.1[1] == lambda)
                        #expect(call.2 == result)
                        #expect(call.3 == canThrow)
                        #expect(call.4 == originalThrownResult)

                        if argumentCount == 2 {
                            guard case let .constValue(environment, .intLiteral(0)) = loweredBody.instructions.first else {
                                Issue.record("A missing closure environment must be materialized as the zero environment")
                                continue
                            }
                            #expect(call.1[2] == environment)
                        } else {
                            #expect(call.1[2] == closure)
                        }
                    }
                }
            }
        }
    }

    @Test
    func productionRewriteRequiresTrackedSequenceAndSupportedArity() {
        for operation in [
            LeanSequenceAccumulationRewritePlanner.Operation.reduceIndexed,
            .reduceIndexedOrNull,
        ] {
            for argumentCount in [0, 1, 4] {
                #expect(!rewrite(operation: operation, argumentCount: argumentCount, isTrackedSequence: true).handled)
            }
            #expect(!rewrite(operation: operation, argumentCount: 2, isTrackedSequence: false).handled)
        }
        #expect(!rewrite(operation: .unsupported, argumentCount: 2, isTrackedSequence: true).handled)
    }

    private func rewrite(
        operation: LeanSequenceAccumulationRewritePlanner.Operation,
        argumentCount: Int,
        isTrackedSequence: Bool
    ) -> (handled: Bool, instructions: [KIRInstruction]) {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let registry = CollectionLiteralLoweringRegistry(interner: interner)
        let lookup = registry.lookupRegistry.tables
        let receiver = arena.appendTemporary(type: nil)
        let lambda = arena.appendTemporary(type: nil)
        var arguments: [KIRExprID] = []
        for index in 0 ..< argumentCount {
            switch index {
            case 0: arguments.append(receiver)
            case 1: arguments.append(lambda)
            default: arguments.append(arena.appendTemporary(type: nil))
            }
        }
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        if isTrackedSequence { state.sequenceExprIDs.insert(receiver.rawValue) }
        var loweredBody = KIRLoweringEmitContext()
        let callee = switch operation {
        case .unsupported: interner.intern("unrelated")
        case .reduceIndexed: lookup.kkSequenceReduceIndexedName
        case .reduceIndexedOrNull: lookup.kkSequenceReduceIndexedOrNullName
        }
        let handled = registry.constructionPass.rewriteAccumulationHigherOrderCollectionCall(
            callee: callee,
            arguments: arguments,
            result: nil,
            canThrow: true,
            thrownResult: nil,
            module: module,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        )
        return (handled, loweredBody.instructions)
    }
}
#endif
