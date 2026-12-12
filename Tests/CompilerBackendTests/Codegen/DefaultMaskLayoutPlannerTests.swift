import Foundation
@testable import CompilerCore
import Testing

@Suite("Default mask layout planner")
struct DefaultMaskLayoutPlannerTests {
    @Test("word boundaries 31/32/63/64 never duplicate a bit position")
    func boundaryUniqueness() {
        let layout = LeanDefaultMaskLayoutPlanner.authoritativeLayout(paramCount: 96, indices: 96)
        var seen: Set<Int> = []
        for index in 0 ..< 96 {
            let position = layout.positions[index]
            #expect(position.bit < 32)
            #expect(position.word < layout.wordCount)
            #expect(seen.insert(position.word * 32 + position.bit).inserted)
        }
    }

    @Test("word count covers exactly the parameter indices")
    func wordCountShape() {
        #expect(LeanDefaultMaskLayoutPlanner.wordCount(paramCount: 31) == 1)
        #expect(LeanDefaultMaskLayoutPlanner.wordCount(paramCount: 32) == 1)
        #expect(LeanDefaultMaskLayoutPlanner.wordCount(paramCount: 33) == 2)
        #expect(LeanDefaultMaskLayoutPlanner.wordCount(paramCount: 0) == 0)
    }
}
