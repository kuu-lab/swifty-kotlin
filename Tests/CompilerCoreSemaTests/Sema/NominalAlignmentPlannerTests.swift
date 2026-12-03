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
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = NominalAlignmentScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(NominalAlignmentScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = NominalAlignmentScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(NominalAlignmentInput(nullabilityOk: 1, sameSymbol: 1, reachable: 0))?.tag == 1)
        #expect(scalar?.call(NominalAlignmentInput(nullabilityOk: 0, sameSymbol: 1, reachable: 1))?.tag == 0)
    }

}
