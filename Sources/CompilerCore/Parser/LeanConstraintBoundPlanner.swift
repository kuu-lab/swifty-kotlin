import Foundation

public enum LeanConstraintBoundPlanner {
    /// Mirrors `appendNonRedundantLowerBound`: returns the resulting bound
    /// list after inserting `value` given the precomputed subtype relations
    /// (valueIsSubtypeOf / isSubtypeOfValue per existing bound, in order).
    public static func insert(
        bounds: [UInt64],
        value: UInt64,
        valueIsSubtypeOf: [Bool],
        isSubtypeOfValue: [Bool]
    ) -> [UInt64] {
        guard valueIsSubtypeOf.count == bounds.count,
              isSubtypeOfValue.count == bounds.count
        else {
            return fallback(bounds: bounds, value: value, valueIsSubtypeOf: valueIsSubtypeOf, isSubtypeOfValue: isSubtypeOfValue)
        }
        var input: [UInt64] = [UInt64(bounds.count)] + bounds + [value]
        for index in bounds.indices {
            input.append(valueIsSubtypeOf[index] ? 1 : 0)
            input.append(isSubtypeOfValue[index] ? 1 : 0)
        }
        if let output = LeanParser.constraintBoundInsert(input: input, capacity: bounds.count + 2),
           output.count >= 1,
           Int(output[0]) == output.count - 1 {
            return Array(output.dropFirst())
        }
        return fallback(bounds: bounds, value: value, valueIsSubtypeOf: valueIsSubtypeOf, isSubtypeOfValue: isSubtypeOfValue)
    }

    private static func fallback(
        bounds: [UInt64],
        value: UInt64,
        valueIsSubtypeOf: [Bool],
        isSubtypeOfValue: [Bool]
    ) -> [UInt64] {
        guard !valueIsSubtypeOf.contains(true) else {
            return bounds
        }
        var result: [UInt64] = []
        for (index, bound) in bounds.enumerated() {
            if index < isSubtypeOfValue.count, !isSubtypeOfValue[index] {
                result.append(bound)
            } else if index >= isSubtypeOfValue.count {
                result.append(bound)
            }
        }
        if !result.contains(value) {
            result.append(value)
        }
        return result
    }
}
