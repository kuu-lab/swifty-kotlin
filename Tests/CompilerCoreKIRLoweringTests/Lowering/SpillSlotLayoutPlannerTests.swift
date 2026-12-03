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
}

private extension LeanSpillSlotLayoutPlanner {
    static func fallback(count: Int) -> [Int64] {
        (0..<count).map { Int64($0) }
    }
}
