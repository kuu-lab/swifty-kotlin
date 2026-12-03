import Testing
@testable import CompilerCore

@Suite("Loop exit initialization planner")
struct LoopExitInitializationPlannerTests {
    @Test("Authoritative decision matches fallback across exit combinations")
    func parityWithFallback() {
        var cases: [[Bool]] = [[]]
        for a in [false, true] {
            for b in [false, true] {
                for c in [false, true] {
                    cases.append([a, b, c])
                }
            }
        }
        cases.append([true])
        cases.append([false])
        for evidence in cases {
            let lean = LeanLoopExitInitializationPlanner.confirmed(exitEvidence: evidence)
            let legacy = LeanLoopExitInitializationPlanner.fallback(exitEvidence: evidence)
            #expect(lean == legacy, "\(evidence)")
        }
    }

    @Test("A single uninitialized or absent exit defeats confirmation")
    func structuralProperties() {
        #expect(LeanLoopExitInitializationPlanner.confirmed(exitEvidence: [true, true, true]))
        #expect(!LeanLoopExitInitializationPlanner.confirmed(exitEvidence: [true, false, true]))
        #expect(!LeanLoopExitInitializationPlanner.confirmed(exitEvidence: [false]))
        #expect(LeanLoopExitInitializationPlanner.confirmed(exitEvidence: [true]))
    }
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        let allInit = LoopExitInitializationInput(words: [2, 1, 1])
        #expect(LeanParser.runScan(allInit)?.confirmed == 1)
        let oneMissing = LoopExitInitializationInput(words: [2, 1, 0])
        #expect(LeanParser.runScan(oneMissing)?.confirmed == 0)
    }

}

private extension LeanLoopExitInitializationPlanner {
    static func fallback(exitEvidence: [Bool]) -> Bool {
        exitEvidence.allSatisfy { $0 }
    }
}
