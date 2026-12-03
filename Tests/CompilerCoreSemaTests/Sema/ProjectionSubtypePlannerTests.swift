import Testing
@testable import CompilerCore

@Suite("Projection subtype planner")
struct ProjectionSubtypePlannerTests {
    private typealias Kind = LeanProjectionSubtypePlanner.Kind

    @Test("Authoritative decision matches fallback on the full product")
    func parityWithFallback() {
        let kinds: [Kind] = [.invariant, .out, .in, .star, .invalid]
        for lhs in kinds {
            for rhs in kinds {
                for forward in [false, true] {
                    for backward in [false, true] {
                        let lean = LeanProjectionSubtypePlanner.accepted(lhs: lhs, rhs: rhs, forward: forward, backward: backward)
                        let legacy = LeanProjectionSubtypePlanner.fallback(lhs: lhs, rhs: rhs, forward: forward, backward: backward)
                        #expect(lean == legacy, "\(lhs) \(rhs) \(forward) \(backward)")
                    }
                }
            }
        }
    }

    @Test("Star and invalid settle structurally; polarity mismatch is rejected")
    func structuralProperties() {
        #expect(LeanProjectionSubtypePlanner.accepted(lhs: .invariant, rhs: .star, forward: false, backward: false))
        #expect(!LeanProjectionSubtypePlanner.accepted(lhs: .invalid, rhs: .star, forward: true, backward: true))
        #expect(!LeanProjectionSubtypePlanner.accepted(lhs: .star, rhs: .invariant, forward: true, backward: true))
        #expect(!LeanProjectionSubtypePlanner.accepted(lhs: .out, rhs: .in, forward: true, backward: true))
        #expect(LeanProjectionSubtypePlanner.accepted(lhs: .out, rhs: .out, forward: true, backward: false))
        #expect(!LeanProjectionSubtypePlanner.accepted(lhs: .out, rhs: .out, forward: false, backward: true))
        #expect(LeanProjectionSubtypePlanner.accepted(lhs: .in, rhs: .in, forward: false, backward: true))
        #expect(!LeanProjectionSubtypePlanner.accepted(lhs: .invariant, rhs: .invariant, forward: true, backward: false))
        #expect(LeanProjectionSubtypePlanner.accepted(lhs: .invariant, rhs: .invariant, forward: true, backward: true))
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = ProjectionSubtypeScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(ProjectionSubtypeScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = ProjectionSubtypeScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(ProjectionSubtypeInput(lhs: 0, rhs: 0, oracleForward: 1, oracleBackward: 1))?.tag == 1)
        #expect(scalar?.call(ProjectionSubtypeInput(lhs: 0, rhs: 0, oracleForward: 0, oracleBackward: 1))?.tag == 0)
    }

}

private extension LeanProjectionSubtypePlanner {
    static func fallback(lhs: Kind, rhs: Kind, forward: Bool, backward: Bool) -> Bool {
        if rhs == .star { return lhs != .invalid }
        if rhs == .invalid { return false }
        if lhs == .star || lhs == .invalid { return false }
        switch (lhs, rhs) {
        case (.invariant, .invariant): return forward && backward
        case (.invariant, .out): return forward
        case (.invariant, .in): return backward
        case (.out, .out): return forward
        case (.in, .in): return backward
        default: return false
        }
    }
}
