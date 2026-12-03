import Testing

@testable import CompilerCore

@Suite("Closure capture planner")
struct ClosureCapturePlannerTests {
    @Test(arguments: [65_533, 65_534, 65_535, 65_536, 100_000])
    func captureLayoutUsesFullWidthCounts(_ count: Int) {
        let decision = LeanClosureCapturePlanner.authoritativeDecision(captureCount: count, captureIndex: count - 1)
        #expect(decision.slotCount == Int64(count + 2))
        #expect(decision.fieldOffset == Int64(count + 1))
        #expect(decision.isValid)
    }

    @Test("Lean decision matches legacy fallback across capture counts and indices")
    func leanDecisionMatchesLegacyFallback() {
        for captureCount in 0 ..< 24 {
            for captureIndex in 0 ..< (captureCount + 2) {
                let input = (captureCount, captureIndex)
                let lean = LeanClosureCapturePlanner.decision(
                    captureCount: input.0,
                    captureIndex: input.1
                )
                let fallback = LeanClosureCapturePlanner.fallbackDecision(
                    captureCount: input.0,
                    captureIndex: input.1
                )
                #expect(lean == fallback)
            }
        }
    }

    @Test("capture field offsets are distinct and inside the allocated slots")
    func captureFieldOffsetsAreDistinctAndInBounds() {
        for captureCount in 1 ..< 16 {
            var offsets: Set<Int64> = []
            for captureIndex in 0 ..< captureCount {
                let decision = LeanClosureCapturePlanner.authoritativeDecision(
                    captureCount: captureCount,
                    captureIndex: captureIndex
                )
                #expect(decision.isValid)
                #expect(decision.fieldOffset >= 2)
                #expect(decision.fieldOffset < decision.slotCount)
                #expect(offsets.insert(decision.fieldOffset).inserted)
            }
        }
    }

    @Test("slot count reserves two header slots beyond the captures")
    func slotCountReservesHeaderSlots() {
        for captureCount in 0 ..< 16 {
            let decision = LeanClosureCapturePlanner.authoritativeDecision(
                captureCount: captureCount,
                captureIndex: 0
            )
            #expect(decision.slotCount == Int64(captureCount + 2))
        }
    }

    @Test("store and reload derive the same offset for every capture")
    func storeAndReloadShareTheSameOffset() {
        for captureCount in 1 ..< 12 {
            for captureIndex in 0 ..< captureCount {
                let storeSide = LeanClosureCapturePlanner.authoritativeDecision(
                    captureCount: captureCount,
                    captureIndex: captureIndex
                )
                let reloadSide = LeanClosureCapturePlanner.authoritativeDecision(
                    captureCount: captureCount,
                    captureIndex: captureIndex
                )
                #expect(storeSide.fieldOffset == reloadSide.fieldOffset)
                #expect(storeSide.fieldOffset == Int64(captureIndex + 2))
            }
        }
    }
    @Test("Generated word batch resolves directly")
    func directGeneratedWordBatch() {
        let rows = [ClosureCapturePlanInput(captureCount: 3, captureIndex: 1)]
        let results = LeanParser.runWordBatch(rows)
        #expect(results?.count == 1)
        if let encoded = results?.first?.encoded {
            #expect(encoded % 65536 == 5)
            #expect((encoded / 65536) % 65536 == 3)
            #expect(encoded / 4_294_967_296 == 1)
        } else {
            Issue.record("word batch returned no row")
        }
        let invalid = LeanParser.runWordBatch([ClosureCapturePlanInput(captureCount: 2, captureIndex: 2)])
        if let encoded = invalid?.first?.encoded {
            #expect(encoded / 4_294_967_296 == 0)
        } else {
            Issue.record("word batch returned no row")
        }
    }

}

private extension LeanClosureCapturePlanner {
    static func fallbackDecision(captureCount: Int, captureIndex: Int) -> Decision {
        Decision(
            slotCount: Int64(captureCount + 2),
            fieldOffset: Int64(captureIndex + 2),
            isValid: captureIndex < captureCount
        )
    }
}
