import Foundation
@testable import CompilerCore
import Testing

@Suite("Default mask layout planner")
struct DefaultMaskLayoutPlannerTests {
    @Test("indices 31 and 32 sit on either side of the first word boundary")
    func firstWordBoundaryPositions() {
        let layout = LeanDefaultMaskLayoutPlanner.authoritativeLayout(paramCount: 96, indices: 96)
        #expect(layout.wordCount == 3)
        #expect(layout.positions[31].word == 0)
        #expect(layout.positions[31].bit == 31)
        #expect(layout.positions[32].word == 1)
        #expect(layout.positions[32].bit == 0)
    }

    @Test("word count covers exactly the parameter indices")
    func wordCountShape() {
        #expect(LeanDefaultMaskLayoutPlanner.wordCount(paramCount: 31) == 1)
        #expect(LeanDefaultMaskLayoutPlanner.wordCount(paramCount: 32) == 1)
        #expect(LeanDefaultMaskLayoutPlanner.wordCount(paramCount: 33) == 2)
        #expect(LeanDefaultMaskLayoutPlanner.wordCount(paramCount: 0) == 0)
    }
}
