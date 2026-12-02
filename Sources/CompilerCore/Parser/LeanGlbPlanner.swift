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
        var flags: UInt64 = 0
        if isEmpty { flags += 1 }
        if allEqual { flags += 2 }
        if containsNothing { flags += 4 }
        if containsNullableNothing { flags += 8 }
        if nullableNothingSubsumesAll { flags += 16 }
        if let raw = LeanParser.glbSelection(flags: flags),
           let result = Result(rawValue: raw) {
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
