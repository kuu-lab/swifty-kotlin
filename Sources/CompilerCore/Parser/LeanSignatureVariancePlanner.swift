import Foundation

enum LeanSignatureVariancePlanner {
    static func prefix(
        kind: Int,
        declVariance: Int,
        parameterPosition: Bool,
        suppressed: Bool,
        argumentFinal: Bool = false,
        forcedWildcard: Bool = false
    ) -> String? {
        LeanParser.signatureVarianceScalar(
            kind: UInt8(kind),
            declVariance: UInt8(declVariance),
            parameterPosition: parameterPosition,
            suppressed: suppressed,
            argumentFinal: argumentFinal,
            forcedWildcard: forcedWildcard
        ).flatMap {
            switch $0 {
            case 0: return "+"
            case 1: return "-"
            case 2: return "*"
            case 3: return ""
            default: return nil
            }
        }
    }

    static func authoritativePrefix(
        kind: Int,
        declVariance: Int,
        parameterPosition: Bool,
        suppressed: Bool,
        argumentFinal: Bool = false,
        forcedWildcard: Bool = false
    ) -> String {
        requireLeanResult(prefix(
            kind: kind,
            declVariance: declVariance,
            parameterPosition: parameterPosition,
            suppressed: suppressed,
            argumentFinal: argumentFinal,
            forcedWildcard: forcedWildcard
        ))
    }
}
