import Testing
@testable import CompilerCore

@Suite("Flat string return restore planner")
struct FlatStringReturnPlannerTests {
    private func fallback(resultIsAggregate: Bool, bridgeable: Bool) -> LeanFlatStringReturnPlanner.Decision {
        if resultIsAggregate { return .aggregate }
        if bridgeable { return .bridged }
        return .failure
    }

    @Test("Authoritative decision matches fallback on every input combination")
    func parityWithFallback() {
        for resultIsAggregate in [false, true] {
            for bridgeable in [false, true] {
                let lean = LeanFlatStringReturnPlanner.decide(resultIsAggregate: resultIsAggregate, bridgeable: bridgeable)
                let legacy = fallback(resultIsAggregate: resultIsAggregate, bridgeable: bridgeable)
                #expect(lean == legacy, "aggregate \(resultIsAggregate) bridgeable \(bridgeable)")
            }
        }
    }

    @Test("Aggregate results are stored directly and unbridgeable non-aggregates fail")
    func decisionProperties() {
        #expect(LeanFlatStringReturnPlanner.decide(resultIsAggregate: true, bridgeable: false) == .aggregate)
        #expect(LeanFlatStringReturnPlanner.decide(resultIsAggregate: true, bridgeable: true) == .aggregate)
        #expect(LeanFlatStringReturnPlanner.decide(resultIsAggregate: false, bridgeable: true) == .bridged)
        #expect(LeanFlatStringReturnPlanner.decide(resultIsAggregate: false, bridgeable: false) == .failure)
    }
}
