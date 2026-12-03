import Foundation

public enum LeanSubtypeDecompositionPlanner {
    public enum SubtypeShape: UInt64 {
        case typeParamNonNull = 0
        case typeParamOther = 1
        case nothingNullable = 2
        case other = 3
    }

    public enum Decomposition: UInt64 {
        case varToVar = 0
        case nothingToVar = 1
        case nonNullSubtypeToVar = 2
        case subtypeToVar = 3
    }

    public static func decide(rightIsNullable: Bool, shape: SubtypeShape) -> Decomposition {
        var flags = shape.rawValue
        if rightIsNullable { flags += 4 }
        if let raw = LeanParser.subtypeDecompositionDecision(flags: flags),
           let decomposition = Decomposition(rawValue: raw) {
            return decomposition
        }
        return fallback(rightIsNullable: rightIsNullable, shape: shape)
    }

    private static func fallback(rightIsNullable: Bool, shape: SubtypeShape) -> Decomposition {
        switch shape {
        case .typeParamNonNull:
            return rightIsNullable ? .subtypeToVar : .varToVar
        case .nothingNullable:
            return rightIsNullable ? .nothingToVar : .subtypeToVar
        case .typeParamOther, .other:
            return rightIsNullable ? .nonNullSubtypeToVar : .subtypeToVar
        }
    }
}
