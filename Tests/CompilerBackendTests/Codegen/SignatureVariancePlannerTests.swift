import Foundation
@testable import CompilerCore
import Testing

@Suite("Signature variance planner")
struct SignatureVariancePlannerTests {
    @Test("lean and reference prefixes agree across the decision space")
    func exhaustivePrefixParity() {
        var checked = 0
        for kind in 0 ... 3 {
            for variance in 0 ... 2 {
                for position in [false, true] {
                    for suppressed in [false, true] {
                        for argumentFinal in [false, true] {
                            for forcedWildcard in [false, true] {
                                let lean = LeanSignatureVariancePlanner.prefix(
                                    kind: kind, declVariance: variance, parameterPosition: position,
                                    suppressed: suppressed, argumentFinal: argumentFinal,
                                    forcedWildcard: forcedWildcard
                                )
                                let reference = LeanSignatureVariancePlanner.referencePrefix(
                                    kind: kind, declVariance: variance, parameterPosition: position,
                                    suppressed: suppressed, argumentFinal: argumentFinal,
                                    forcedWildcard: forcedWildcard
                                )
                                if lean == reference {
                                    checked += 1
                                } else {
                                    Issue.record(
                                        "mismatch at kind=\(kind) variance=\(variance) position=\(position) suppressed=\(suppressed) final=\(argumentFinal) forced=\(forcedWildcard)"
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
        #expect(checked == 192)
    }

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

private extension LeanSignatureVariancePlanner {
    static func referencePrefix(
        kind: Int,
        declVariance: Int,
        parameterPosition: Bool,
        suppressed: Bool,
        argumentFinal: Bool,
        forcedWildcard: Bool
    ) -> String {
        func automatic() -> String {
            if suppressed { return "" }
            if forcedWildcard {
                switch declVariance {
                case 2: return "+"
                case 1: return "-"
                default: return ""
                }
            }
            guard parameterPosition else { return "" }
            switch declVariance {
            case 2: return argumentFinal ? "" : "+"
            case 1: return "-"
            default: return ""
            }
        }

        switch (kind, declVariance) {
        case (3, _): return "*"
        case (1, 1), (2, 2): return automatic()
        case (1, _): return "-"
        case (2, _): return "+"
        default: return automatic()
        }
    }
}
