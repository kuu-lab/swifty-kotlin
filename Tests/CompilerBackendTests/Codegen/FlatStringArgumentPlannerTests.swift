import Testing
@testable import CompilerCore

@Suite("Flat string argument expansion planner")
struct FlatStringArgumentPlannerTests {
    @Test("String fields are consecutive in ABI order and singles keep order")
    func structuralProperties() {
        let plan = LeanFlatStringArgumentPlanner.expansionPlan(isString: [true, false, true]) ?? []
        #expect(plan == [
            .field(0, 0), .field(0, 1), .field(0, 2), .field(0, 3),
            .single(1),
            .field(2, 0), .field(2, 1), .field(2, 2), .field(2, 3),
        ])
        let singles = plan.compactMap { slot -> Int? in
            if case let .single(argument) = slot { return argument }
            return nil
        }
        #expect(singles == [1])
        #expect((LeanFlatStringArgumentPlanner.expansionPlan(isString: []) ?? []).isEmpty)
    }
    @Test("Generated scan resolves variable-length output through the typed dispatch")
    func directGeneratedScan() {
        let result = LeanParser.runScan(FlatStringArgumentInput(words: [1, 1]))
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.output.isEmpty == false)
    }

}
