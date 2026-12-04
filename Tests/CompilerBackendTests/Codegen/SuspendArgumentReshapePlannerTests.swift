import Foundation
@testable import CompilerCore
import Testing

@Suite("Suspend argument reshape planner")
struct SuspendArgumentReshapePlannerTests {
    @Test("lean and legacy reshapes agree across the small input space")
    func exhaustiveReshapeParity() {
        var checked = 0
        for argCount in 0 ... 8 {
            for masks in 0 ... 8 where masks == 0 || masks + 1 <= argCount {
                let lean = LeanSuspendArgumentReshapePlanner.reshape(argCount: argCount, masks: masks)
                let legacy = LeanSuspendArgumentReshapePlanner.fallbackReshape(argCount: argCount, masks: masks)
                #expect(lean == legacy)
                if lean == legacy { checked += 1 }
            }
        }
        #expect(checked > 30)
    }

    @Test("maskless suspend appends the continuation after all arguments")
    func masklessAppendsFrame() {
        #expect(LeanSuspendArgumentReshapePlanner.authoritativeReshape(argCount: 3, masks: 0) == [0, 1, 2, 3])
    }

    @Test("default-masked suspend inserts the continuation before the mask tail")
    func maskedInsertsFrameBeforeTail() {
        #expect(LeanSuspendArgumentReshapePlanner.authoritativeReshape(argCount: 5, masks: 1) == [0, 1, 2, 5, 3, 4])
    }

    @Test("reshaped order is a permutation plus exactly one continuation slot")
    func permutationPlusFrame() {
        for argCount in 0 ... 6 {
            for masks in 0 ... 6 where masks == 0 || masks + 1 <= argCount {
                let order = LeanSuspendArgumentReshapePlanner.authoritativeReshape(argCount: argCount, masks: masks)
                #expect(order.count == argCount + 1)
                #expect(order.filter { $0 == argCount }.count == 1)
                #expect(Set(order.filter { $0 != argCount }) == Set(0 ..< argCount))
            }
        }
    }
}

private extension LeanSuspendArgumentReshapePlanner {
    static func fallbackReshape(argCount: Int, masks: Int) -> [Int] {
        let dropCount = masks == 0 ? 0 : masks + 1
        let keepCount = max(argCount - dropCount, 0)
        return Array(0 ..< keepCount) + [argCount] + (0 ..< dropCount).map { keepCount + $0 }
    }
}
