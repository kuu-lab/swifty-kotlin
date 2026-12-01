import Foundation

public enum LeanFinallyCleanupPlanner {
    public static func cleanupIndices(scopeIsFunction: [Bool], destinationPosition: Int) -> [Int]? {
        var input: [UInt64] = [UInt64(scopeIsFunction.count), UInt64(destinationPosition)]
        for isFunction in scopeIsFunction {
            input.append(isFunction ? 1 : 0)
        }
        guard let output = LeanParser.finallyCleanupPlan(input) else { return nil }
        return output.map(Int.init)
    }

    public static func fallbackCleanupIndices(scopeIsFunction: [Bool], destinationPosition: Int) -> [Int] {
        var indices: [Int] = []
        for (index, isFunction) in scopeIsFunction.enumerated() where index >= destinationPosition && !isFunction {
            indices.append(index)
        }
        return indices
    }

    public static func authoritativeCleanupIndices(scopeIsFunction: [Bool], destinationPosition: Int) -> [Int] {
        cleanupIndices(scopeIsFunction: scopeIsFunction, destinationPosition: destinationPosition)
            ?? fallbackCleanupIndices(scopeIsFunction: scopeIsFunction, destinationPosition: destinationPosition)
    }
}
