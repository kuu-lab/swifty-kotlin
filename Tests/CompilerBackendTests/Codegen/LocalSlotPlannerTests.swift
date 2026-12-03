import Testing
@testable import CompilerCore

@Suite("Local slot allocation planner")
struct LocalSlotPlannerTests {
    private func fallback(nextSlot: Int, width: Int) -> LeanLocalSlotPlanner.Decision {
        guard width > 0, nextSlot + width <= 65_535 else { return .rejected }
        return .allocated(nextSlot + width)
    }

    @Test("Authoritative decision matches fallback across width sequences")
    func parityWithFallback() {
        for width in [1, 2] {
            for nextSlot in [0, 1, 2, 100, 65_533, 65_534, 65_535, 65_536] {
                let lean = LeanLocalSlotPlanner.decide(nextSlot: nextSlot, width: width)
                let legacy = fallback(nextSlot: nextSlot, width: width)
                #expect(lean == legacy, "nextSlot \(nextSlot) width \(width): lean \(lean) legacy \(legacy)")
            }
        }
    }

    @Test("Sequences of mixed widths stay non-overlapping within the limit")
    func sequencesNonOverlapping() {
        var next = 0
        var allocated: [(Int, Int)] = []
        let widths = [2, 1, 2, 2, 1, 1, 2, 1]
        for width in widths {
            guard case let .allocated(newNext) = LeanLocalSlotPlanner.decide(nextSlot: next, width: width) else {
                Issue.record("allocation unexpectedly rejected")
                return
            }
            allocated.append((next, width))
            next = newNext
        }
        for (index, pair) in allocated.enumerated() {
            if index + 1 < allocated.count {
                #expect(pair.0 + pair.1 <= allocated[index + 1].0)
            }
        }
        #expect(next == widths.reduce(0, +))
    }

    @Test("Boundary at the JVM limit is exact")
    func boundaryCases() {
        #expect(LeanLocalSlotPlanner.decide(nextSlot: 65_534, width: 1) == .allocated(65_535))
        #expect(LeanLocalSlotPlanner.decide(nextSlot: 65_533, width: 2) == .allocated(65_535))
        #expect(LeanLocalSlotPlanner.decide(nextSlot: 65_534, width: 2) == .rejected)
        #expect(LeanLocalSlotPlanner.decide(nextSlot: 65_535, width: 1) == .rejected)
    }
    @Test("Generated word batch resolves directly through the typed dispatch")
    func directGeneratedWordBatch() {
        let rows = LeanParser.runWordBatch([LocalSlotAllocationInput(nextSlot: 3, width: 2)])
        #expect(rows?.first?.next == 5)
        // zero width -> rejection sentinel
        let rejected = LeanParser.runWordBatch([LocalSlotAllocationInput(nextSlot: 3, width: 0)])
        #expect(rejected?.first?.next == UInt64.max)
        // overflow of the JVM local limit -> rejection sentinel
        let overflow = LeanParser.runWordBatch([LocalSlotAllocationInput(nextSlot: 65_535, width: 1)])
        #expect(overflow?.first?.next == UInt64.max)
    }

}
