import Foundation

enum LeanSignatureVariancePlanner {
    static func prefix(kind: Int, declVariance: Int, parameterPosition: Bool, suppressed: Bool) -> String? {
        LeanParser.signatureVariancePrefix(kind: kind, declVariance: declVariance, parameterPosition: parameterPosition, suppressed: suppressed).flatMap {
            switch $0 {
            case 0: return "+"
            case 1: return "-"
            case 2: return "*"
            case 3: return ""
            default: return nil
            }
        }
    }

    static func authoritativePrefix(kind: Int, declVariance: Int, parameterPosition: Bool, suppressed: Bool) -> String {
        requireLeanResult(prefix(kind: kind, declVariance: declVariance, parameterPosition: parameterPosition, suppressed: suppressed))
    }
}
