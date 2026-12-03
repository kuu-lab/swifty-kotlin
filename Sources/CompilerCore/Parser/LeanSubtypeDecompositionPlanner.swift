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
        if let tag = LeanParser.subtypeDecompositionDecision(
            rightIsNullable: rightIsNullable ? 1 : 0, shape: UInt8(shape.rawValue)
        ), let decomposition = Decomposition(rawValue: UInt64(tag)) {
            return decomposition
        }
        preconditionFailure("LeanSubtypeDecompositionPlanner did not return a valid result")
    }
}
