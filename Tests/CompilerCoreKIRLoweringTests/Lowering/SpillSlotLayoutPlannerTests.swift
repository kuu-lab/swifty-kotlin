import Testing
@testable import CompilerCore

@Suite("Spill slot layout planner")
struct SpillSlotLayoutPlannerTests {
    @Test("Authoritative layout matches position indexing for a range of spill counts")
    func parityWithPositions() {
        for count in [0, 1, 2, 3, 5, 8, 13] {
            let lean = LeanSpillSlotLayoutPlanner.slots(count: count)
            let legacy = LeanSpillSlotLayoutPlanner.fallback(count: count)
            #expect(lean == legacy, "count \(count)")
        }
    }

    @Test("Slots cover every position exactly once")
    func coverageAndDistinctness() {
        let slots = LeanSpillSlotLayoutPlanner.slots(count: 7) ?? []
        #expect(slots.count == 7)
        #expect(Set(slots).count == 7)
        #expect(slots == (0..<7).map { Int64($0) })
    }
    @Test("Generated scan resolves variable-length output through the typed dispatch")
    func directGeneratedScan() {
        let result = LeanParser.runScan(SpillSlotLayoutInput(words: [3, 1, 2, 3]))
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.slots == [0, 1, 2])
        // malformed word count -> invalid
        let malformed = LeanParser.runScan(SpillSlotLayoutInput(words: [4, 1, 2]))
        #expect(malformed?.valid == 0)
    }

}

private extension LeanSpillSlotLayoutPlanner {
    static func fallback(count: Int) -> [Int64] {
        (0..<count).map { Int64($0) }
    }
}
