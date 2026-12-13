import Testing
@testable import CompilerCore

@Suite("Flat string return restore planner")
struct FlatStringReturnPlannerTests {
    @Test("Aggregate results are stored directly and unbridgeable non-aggregates fail")
    func decisionProperties() {
        #expect(LeanFlatStringReturnPlanner.decide(resultIsAggregate: true, bridgeable: false) == .aggregate)
        #expect(LeanFlatStringReturnPlanner.decide(resultIsAggregate: true, bridgeable: true) == .aggregate)
        #expect(LeanFlatStringReturnPlanner.decide(resultIsAggregate: false, bridgeable: true) == .bridged)
        #expect(LeanFlatStringReturnPlanner.decide(resultIsAggregate: false, bridgeable: false) == .failure)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = FlatStringReturnScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(FlatStringReturnScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = FlatStringReturnScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(FlatStringReturnInput(resultIsAggregate: 1, bridgeable: 0))?.mode == 0)
    }

}
