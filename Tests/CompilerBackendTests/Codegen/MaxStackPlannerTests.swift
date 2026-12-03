import Testing
@testable import CompilerCore

@Suite("Max stack requirement planner")
struct MaxStackPlannerTests {
    @Test("Authoritative requirement matches the legacy reduce over widths")
    func parityWithLegacyReduce() {
        var state: UInt64 = 0x2545F4914F6CDD1D
        func next(_ upper: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(upper))
        }
        for _ in 0 ..< 300 {
            let base = next(6)
            let count = next(8)
            let widths = (0 ..< count).map { _ in 1 + next(2) }
            let lean = LeanMaxStackPlanner.requirement(base: base, widths: widths)
            let legacy = widths.reduce(base, +)
            #expect(lean == legacy, "base \(base) widths \(widths): lean \(lean) legacy \(legacy)")
        }
    }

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
