#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct CollectionMemberRewritePlannerTests {
    private enum Operation {
        case size
        case count
        case isEmpty
    }

    private enum Fact: Hashable {
        case list
        case map
        case set
        case array
        case range
        case ulongRange
    }

    private struct Outcome {
        let rewritten: Bool
        let callee: String?
        let thrownResult: KIRExprID?
        let canThrow: Bool?
    }

    private func rewrite(
        _ operation: Operation,
        argumentCount: Int = 1,
        facts: Set<Fact>,
        thrownResult: KIRExprID? = nil
    ) -> Outcome {
        let interner = StringInterner()
        let lookup = CollectionLiteralLookupTables(interner: interner)
        let pass = CollectionLiteralConstructionLoweringPass(
            sourceBackedPreservation: SourceBackedCallPreservationPolicy()
        )
        let receiver = KIRExprID(rawValue: 7)
        var arguments = (0 ..< argumentCount).map { KIRExprID(rawValue: Int32($0 + 7)) }
        if !arguments.isEmpty {
            arguments[0] = receiver
        }
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        if facts.contains(.list) { state.listExprIDs.insert(receiver.rawValue) }
        if facts.contains(.map) { state.mapExprIDs.insert(receiver.rawValue) }
        if facts.contains(.set) { state.setExprIDs.insert(receiver.rawValue) }
        if facts.contains(.array) { state.arrayExprIDs.insert(receiver.rawValue) }
        if facts.contains(.range) { state.rangeExprIDs.insert(receiver.rawValue) }
        if facts.contains(.ulongRange) { state.ulongRangeExprIDs.insert(receiver.rawValue) }
        let callee: InternedString = switch operation {
        case .size: lookup.sizeName
        case .count: lookup.countName
        case .isEmpty: lookup.isEmptyName
        }
        var lowered = KIRLoweringEmitContext()
        let thrown = thrownResult ?? KIRExprID(rawValue: 99)
        let rewritten = pass.rewriteCollectionMemberCall(
            callee: callee,
            arguments: arguments,
            result: KIRExprID(rawValue: 50),
            canThrow: true,
            thrownResult: thrown,
            lookup: lookup,
            state: &state,
            loweredBody: &lowered
        )
        guard case let .call(_, loweredCallee, _, _, canThrow, loweredThrownResult, _, _)? = lowered.instructions.first else {
            return Outcome(rewritten: rewritten, callee: nil, thrownResult: nil, canThrow: nil)
        }
        return Outcome(
            rewritten: rewritten,
            callee: interner.resolve(loweredCallee),
            thrownResult: loweredThrownResult,
            canThrow: canThrow
        )
    }

    @Test
    func sizeAndCountPreferListAndRetainThrownResultWithOverlappingFacts() {
        let thrown = KIRExprID(rawValue: 99)
        let facts: Set<Fact> = [.list, .map, .set, .array, .range, .ulongRange]
        for operation in [Operation.size, .count] {
            let outcome = rewrite(operation, facts: facts, thrownResult: thrown)
            #expect(outcome.rewritten)
            #expect(outcome.callee == "__kk_list_size")
            #expect(outcome.thrownResult == thrown)
            #expect(outcome.canThrow == false)
        }
    }

    @Test
    func sizeAndCountPreserveMapSetArrayThenRangePriority() {
        let cases: [(Operation, Set<Fact>, String)] = [
            (.size, [.map, .set, .array, .range, .ulongRange], "__kk_map_size"),
            (.count, [.set, .array, .range], "__kk_set_size"),
            (.size, [.array, .range], "__kk_array_size"),
            (.count, [.range], "__kk_range_count"),
        ]
        for (operation, facts, expectedCallee) in cases {
            let outcome = rewrite(operation, facts: facts)
            #expect(outcome.rewritten)
            #expect(outcome.callee == expectedCallee)
            #expect(outcome.thrownResult == nil)
        }
    }

    @Test
    func isEmptyPreservesListSetMapThenRangePriority() {
        let thrown = KIRExprID(rawValue: 99)
        let list = rewrite(.isEmpty, facts: [.list, .set, .map, .range, .ulongRange], thrownResult: thrown)
        #expect(list.rewritten)
        #expect(list.callee == "kk_list_is_empty")
        #expect(list.thrownResult == thrown)

        let cases: [(Set<Fact>, String)] = [
            ([.set, .map, .range], "__kk_set_is_empty"),
            ([.map, .range], "__kk_map_is_empty"),
            ([.range], "__kk_range_isEmpty"),
        ]
        for (facts, expectedCallee) in cases {
            let outcome = rewrite(.isEmpty, facts: facts)
            #expect(outcome.rewritten)
            #expect(outcome.callee == expectedCallee)
            #expect(outcome.thrownResult == nil)
        }
    }

    @Test
    func unsignedRangesAndMismatchedAritiesUseSourceFallback() {
        for operation in [Operation.size, .count, .isEmpty] {
            let unsignedRange = rewrite(operation, facts: [.range, .ulongRange])
            #expect(!unsignedRange.rewritten)
            #expect(unsignedRange.callee == nil)
        }

        for operation in [Operation.size, .count, .isEmpty] {
            let missingReceiver = rewrite(operation, argumentCount: 0, facts: [.list])
            #expect(!missingReceiver.rewritten)
            #expect(missingReceiver.callee == nil)

            let wrongArity = rewrite(operation, argumentCount: 2, facts: [.list, .range])
            #expect(!wrongArity.rewritten)
            #expect(wrongArity.callee == nil)
        }
    }

    @Test
    func untrackedReceiversUseSourceFallback() {
        for operation in [Operation.size, .count, .isEmpty] {
            let outcome = rewrite(operation, facts: [])
            #expect(!outcome.rewritten)
            #expect(outcome.callee == nil)
        }
    }
}
#endif
