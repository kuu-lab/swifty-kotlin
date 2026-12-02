import Foundation

enum LeanSignatureVariancePlanner {
    static func prefix(kind: Int, declVariance: Int, parameterPosition: Bool, suppressed: Bool) -> String? {
        LeanParser.signatureVariancePrefix(kind: kind, declVariance: declVariance, parameterPosition: parameterPosition, suppressed: suppressed).map {
            switch $0 {
            case 0: return "+"
            case 1: return "-"
            case 2: return "*"
            default: return ""
            }
        }
    }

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

    static func authoritativePrefix(kind: Int, declVariance: Int, parameterPosition: Bool, suppressed: Bool) -> String {
        prefix(kind: kind, declVariance: declVariance, parameterPosition: parameterPosition, suppressed: suppressed)
            ?? fallbackPrefix(kind: kind, declVariance: declVariance, parameterPosition: parameterPosition, suppressed: suppressed)
    }
}
