import Foundation
@testable import CompilerCore
import Testing

@Suite("Signature variance planner")
struct SignatureVariancePlannerTests {
    @Test("nonredundant use-site variance always wins over declaration variance")
    func useSiteWins() {
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 1, declVariance: 2, parameterPosition: true, suppressed: false) == "-")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 2, declVariance: 1, parameterPosition: true, suppressed: false) == "+")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 3, declVariance: 2, parameterPosition: true, suppressed: false) == "*")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 1, declVariance: 2, parameterPosition: true, suppressed: true, argumentFinal: true) == "-")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 2, declVariance: 1, parameterPosition: true, suppressed: true, argumentFinal: true) == "+")
    }

    @Test("invariant arguments use declaration variance only in parameter position for nonfinal types")
    func declarationVarianceGating() {
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: true, suppressed: false) == "+")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 1, parameterPosition: true, suppressed: false) == "-")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: false, suppressed: false) == "")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: true, suppressed: true) == "")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 0, parameterPosition: true, suppressed: false) == "")
    }

    @Test("final argument types suppress automatic covariant wildcards")
    func finalArgumentSuppressesAutomaticWildcard() {
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: true, suppressed: false, argumentFinal: true) == "")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 1, parameterPosition: true, suppressed: false, argumentFinal: true) == "-")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 2, declVariance: 2, parameterPosition: true, suppressed: false, argumentFinal: true) == "")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 1, declVariance: 1, parameterPosition: true, suppressed: false, argumentFinal: true) == "-")
    }

    @Test("forced wildcard ignores position and finality only when declaration variance exists")
    func forcedWildcardContract() {
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: false, suppressed: false, argumentFinal: true, forcedWildcard: true) == "+")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 1, parameterPosition: false, suppressed: false, argumentFinal: true, forcedWildcard: true) == "-")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 0, parameterPosition: true, suppressed: false, argumentFinal: true, forcedWildcard: true) == "")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: true, suppressed: true, argumentFinal: false, forcedWildcard: true) == "")
    }
}
