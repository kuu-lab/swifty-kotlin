import Testing
@testable import CompilerCore

@Suite("Max stack requirement planner")
struct MaxStackPlannerTests {
    @Test("Requirement covers the base and every argument width")
    func coverageProperties() {
        let requirement = LeanMaxStackPlanner.requirement(base: 3, widths: [2, 1, 2])
        #expect(requirement == 8)
        #expect(requirement >= 3)
        for width in [2, 1, 2] {
            #expect(requirement >= width)
        }
        #expect(LeanMaxStackPlanner.requirement(base: 0, widths: []) == 0)
        #expect(LeanMaxStackPlanner.requirement(base: 4, widths: []) == 4)
    }
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        let input = MaxStackBoundInput(words: [3, 2, 1, 2])
        let result = LeanParser.runScan(input)
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.requirement == 6)
    }

}
