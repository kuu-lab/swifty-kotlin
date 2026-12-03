import Foundation

public enum LeanGlbPlanner {
    public enum Result: UInt64 {
        case errorType = 0
        case singleType = 1
        case nullableNothing = 2
        case nothing = 3
        case intersection = 4
    }

    public static func decide(
        isEmpty: Bool,
        allEqual: Bool,
        containsNothing: Bool,
        containsNullableNothing: Bool,
        nullableNothingSubsumesAll: Bool
    ) -> Result {
        if let tag = LeanParser.glbSelection(
            isEmpty: isEmpty ? 1 : 0, allEqual: allEqual ? 1 : 0, containsNothing: containsNothing ? 1 : 0,
            containsNullableNothing: containsNullableNothing ? 1 : 0, nullableNothingSubsumesAll: nullableNothingSubsumesAll ? 1 : 0
        ), let result = Result(rawValue: UInt64(tag)) {
            return result
        }
        return fallback(
            isEmpty: isEmpty, allEqual: allEqual, containsNothing: containsNothing,
            containsNullableNothing: containsNullableNothing, nullableNothingSubsumesAll: nullableNothingSubsumesAll
        )
    }

    private static func fallback(
        isEmpty: Bool,
        allEqual: Bool,
        containsNothing: Bool,
        containsNullableNothing: Bool,
        nullableNothingSubsumesAll: Bool
    ) -> Result {
        if isEmpty { return .errorType }
        if allEqual { return .singleType }
        if containsNothing {
            if containsNullableNothing && nullableNothingSubsumesAll { return .nullableNothing }
            return .nothing
        }
        return .intersection
    }
}
