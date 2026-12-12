import Foundation
@testable import CompilerCore
import Testing

@Suite("Adapted reference routing planner")
struct AdaptedReferenceRoutingPlannerTests {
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
