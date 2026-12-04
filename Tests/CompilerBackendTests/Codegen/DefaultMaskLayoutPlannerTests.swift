import Foundation
@testable import CompilerCore
import Testing

@Suite("Default mask layout planner")
struct DefaultMaskLayoutPlannerTests {
    @Test("lean and legacy layouts agree across the input space")
    func exhaustiveLayoutParity() {
        var checked = 0
        for paramCount in [0, 1, 2, 30, 31, 32, 33, 62, 63, 64, 65, 96, 100] {
            let lean = LeanDefaultMaskLayoutPlanner.layout(paramCount: paramCount, indices: paramCount)
            let legacy = LeanDefaultMaskLayoutPlanner.fallbackLayout(paramCount: paramCount, indices: paramCount)
            #expect(lean?.wordCount == legacy.wordCount)
            if lean?.wordCount == legacy.wordCount { checked += 1 }
            if let lean {
                for index in 0 ..< paramCount {
                    #expect(lean.positions[index].word == legacy.positions[index].word)
                    #expect(lean.positions[index].bit == legacy.positions[index].bit)
                }
            }
        }
        #expect(checked == 13)
    }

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

private extension LeanDefaultMaskLayoutPlanner {
    static func fallbackLayout(paramCount: Int, indices: Int) -> (wordCount: Int, positions: [(word: Int, bit: Int)]) {
        (wordCount: (paramCount + 31) / 32, positions: (0 ..< indices).map { (word: $0 / 32, bit: $0 % 32) })
    }
}
