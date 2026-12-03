import Foundation

public enum LeanSubstituteNullabilityPlanner {
    public enum Outcome: UInt64 {
        case original = 0
        case wrapNullable = 1
        case useConcretePlain = 2
        case adjustToPlatform = 3
        case useConcreteNonNull = 4
    }

    public enum ParamNullability: UInt64 {
        case nullable = 0
        case platformType = 1
        case nonNull = 2
    }

    public static func decide(
        hasCapture: Bool, hasEntry: Bool,
        nullability: ParamNullability, concreteNullable: Bool
    ) -> Outcome {
        if let outcome = LeanParser.substituteNullabilityDecision(
            hasCapture: hasCapture ? 1 : 0, hasEntry: hasEntry ? 1 : 0,
            nullability: UInt8(nullability.rawValue), concreteNullable: concreteNullable ? 1 : 0
        ), let parsed = Outcome(rawValue: UInt64(outcome)) {
            return parsed
        }
        preconditionFailure("LeanSubstituteNullabilityPlanner did not return a valid result")
    }
}
