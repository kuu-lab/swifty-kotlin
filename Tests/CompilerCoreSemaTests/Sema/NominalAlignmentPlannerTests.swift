import Testing
@testable import CompilerCore

@Suite("Nominal alignment planner")
struct NominalAlignmentPlannerTests {
    private typealias Decision = LeanNominalAlignmentPlanner.Decision

    private func fallback(nullabilityOk: Bool, sameSymbol: Bool, reachable: Bool) -> Decision {
        guard nullabilityOk else { return .reject }
        if sameSymbol { return .direct }
        if reachable { return .lifted }
        return .reject
    }

    @Test("Authoritative decision matches fallback on every input combination")
    func parityWithFallback() {
        for nullabilityOk in [false, true] {
            for sameSymbol in [false, true] {
                for reachable in [false, true] {
                    let lean = LeanNominalAlignmentPlanner.decide(
                        nullabilityOk: nullabilityOk, sameSymbol: sameSymbol, reachable: reachable
                    )
                    let legacy = fallback(nullabilityOk: nullabilityOk, sameSymbol: sameSymbol, reachable: reachable)
                    #expect(lean == legacy, "\(nullabilityOk) \(sameSymbol) \(reachable)")
                }
            }
        }
    }

    @Test("Unreachable targets never align and nullability dominates")
    func structuralProperties() {
        #expect(LeanNominalAlignmentPlanner.decide(nullabilityOk: true, sameSymbol: false, reachable: false) == .reject)
        #expect(LeanNominalAlignmentPlanner.decide(nullabilityOk: false, sameSymbol: true, reachable: true) == .reject)
        #expect(LeanNominalAlignmentPlanner.decide(nullabilityOk: true, sameSymbol: true, reachable: false) == .direct)
        #expect(LeanNominalAlignmentPlanner.decide(nullabilityOk: true, sameSymbol: false, reachable: true) == .lifted)
    }
}
