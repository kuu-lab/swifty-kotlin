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
        var flags: UInt64 = nullability.rawValue << 2
        if hasCapture { flags += 1 }
        if hasEntry { flags += 2 }
        if concreteNullable { flags += 16 }
        if let raw = LeanParser.substituteNullabilityDecision(flags: flags),
           let outcome = Outcome(rawValue: raw) {
            return outcome
        }
        return fallback(hasCapture: hasCapture, hasEntry: hasEntry, nullability: nullability, concreteNullable: concreteNullable)
    }

    public static func fallback(
        hasCapture: Bool, hasEntry: Bool,
        nullability: ParamNullability, concreteNullable: Bool
    ) -> Outcome {
        guard !hasCapture, hasEntry else { return .original }
        switch nullability {
        case .nullable: return .wrapNullable
        case .platformType: return concreteNullable ? .useConcretePlain : .adjustToPlatform
        case .nonNull: return .useConcreteNonNull
        }
    }
}
