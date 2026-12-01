import Foundation
@testable import CompilerCore
import Testing

@Suite("Adapted reference routing planner")
struct AdaptedReferenceRoutingPlannerTests {
    private typealias Kind = LeanAdaptedReferenceRoutingPlanner.RouteKind

    @Test("every input is routed and parameter order is preserved")
    func exhaustiveSmallRoutingParity() {
        var checked = 0
        var state: UInt64 = 88172645463325252
        func nextRandom() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }
        for _ in 0 ..< 160 {
            let inputCount = Int(nextRandom() % 5)
            let paramCount = Int(nextRandom() % 5)
            let targetOf: [Int?] = (0 ..< inputCount).map { _ in
                let cell = Int(nextRandom() % UInt64((paramCount + 1) * 2))
                return cell <= paramCount && cell < paramCount ? cell : (cell == paramCount ? nil : nil)
            }
            let hasDefault: [Bool] = (0 ..< paramCount).map { _ in nextRandom() % 3 == 0 }
            let isVararg: [Bool] = (0 ..< paramCount).map { _ in nextRandom() % 3 == 0 }
            let lean = LeanAdaptedReferenceRoutingPlanner.routes(
                inputCount: inputCount, paramCount: paramCount,
                targetOf: targetOf, hasDefault: hasDefault, isVararg: isVararg
            )
            let legacy = LeanAdaptedReferenceRoutingPlanner.fallbackRoutes(
                inputCount: inputCount, paramCount: paramCount,
                targetOf: targetOf, hasDefault: hasDefault, isVararg: isVararg
            )
            #expect(lean == legacy)
            if lean == legacy { checked += 1 }
        }
        #expect(checked == 160)
    }

    @Test("missing argument with a default yields a mask slot")
    func missingDefaultRouting() {
        let routes = LeanAdaptedReferenceRoutingPlanner.authoritativeRoutes(
            inputCount: 1, paramCount: 2,
            targetOf: [0], hasDefault: [false, true], isVararg: [false, false]
        )
        #expect(routes == [.direct, .missingDefault])
    }

    @Test("empty vararg spreads zero elements instead of failing")
    func emptyVarargSpreads() {
        let routes = LeanAdaptedReferenceRoutingPlanner.authoritativeRoutes(
            inputCount: 0, paramCount: 1,
            targetOf: [], hasDefault: [false], isVararg: [true]
        )
        #expect(routes == [.varargSpread])
    }

    @Test("single vararg input keeps array passthrough candidacy")
    func singleVarargArray() {
        let routes = LeanAdaptedReferenceRoutingPlanner.authoritativeRoutes(
            inputCount: 1, paramCount: 1,
            targetOf: [0], hasDefault: [false], isVararg: [true]
        )
        #expect(routes == [.varargSingle])
    }

    @Test("unroutable inputs are reported as unfilled")
    func unfilledRouting() {
        let routes = LeanAdaptedReferenceRoutingPlanner.authoritativeRoutes(
            inputCount: 2, paramCount: 1,
            targetOf: [0, 0], hasDefault: [false], isVararg: [false]
        )
        #expect(routes == [.unfilled])
    }
}
