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
        if valueIsSubtypeOf.dropFirst(bounds.count).contains(true) { return bounds }
        var input: [UInt64] = [UInt64(bounds.count)] + bounds + [value]
        for index in bounds.indices {
            input.append(valueIsSubtypeOf.indices.contains(index) && valueIsSubtypeOf[index] ? 1 : 0)
            input.append(isSubtypeOfValue.indices.contains(index) && isSubtypeOfValue[index] ? 1 : 0)
        }
        if let output = LeanParser.constraintBoundInsert(input: input, capacity: bounds.count + 2),
           output.count >= 1,
           Int(output[0]) == output.count - 1 {
            return Array(output.dropFirst())
        }
        preconditionFailure("LeanConstraintBoundPlanner did not return a valid result")
    }
}
