import Foundation
@testable import CompilerCore
import Testing

@Suite("Signature variance planner")
struct SignatureVariancePlannerTests {
    @Test("lean and legacy prefixes agree across the decision space")
    func exhaustivePrefixParity() {
        var checked = 0
        for kind in 0 ... 3 {
            for variance in 0 ... 2 {
                for position in [false, true] {
                    for suppressed in [false, true] {
                        let lean = LeanSignatureVariancePlanner.prefix(
                            kind: kind, declVariance: variance, parameterPosition: position, suppressed: suppressed
                        )
                        let legacy = LeanSignatureVariancePlanner.fallbackPrefix(
                            kind: kind, declVariance: variance, parameterPosition: position, suppressed: suppressed
                        )
                        if lean == legacy {
                            checked += 1
                        } else {
                            Issue.record("mismatch at kind=\(kind) variance=\(variance) position=\(position) suppressed=\(suppressed)")
                        }
                    }
                }
            }
        }
        #expect(checked == 48)
    }

    @Test("use-site variance always wins over declaration variance")
    func useSiteWins() {
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 1, declVariance: 2, parameterPosition: true, suppressed: false) == "-")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 2, declVariance: 1, parameterPosition: true, suppressed: false) == "+")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 3, declVariance: 2, parameterPosition: true, suppressed: false) == "*")
    }

    @Test("invariant arguments use declaration variance only in parameter position")
    func declarationVarianceGating() {
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: true, suppressed: false) == "+")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 1, parameterPosition: true, suppressed: false) == "-")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: false, suppressed: false) == "")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 2, parameterPosition: true, suppressed: true) == "")
        #expect(LeanSignatureVariancePlanner.authoritativePrefix(kind: 0, declVariance: 0, parameterPosition: true, suppressed: false) == "")
    }
}

private extension LeanSignatureVariancePlanner {
    static func fallbackPrefix(kind: Int, declVariance: Int, parameterPosition: Bool, suppressed: Bool) -> String {
        switch kind {
        case 3: return "*"
        case 1: return "-"
        case 2: return "+"
        default:
            guard parameterPosition && !suppressed else { return "" }
            switch declVariance {
            case 2: return "+"
            case 1: return "-"
            default: return ""
            }
        }
    }
}
