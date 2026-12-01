import Foundation

enum LeanComposeMaskPlanner {
    static func plan(paramCount: Int, hasDefault: Bool, maskCount: Int) -> (changes: Int, defaults: Int)?? {
        LeanParser.composeMaskPlan(paramCount: paramCount, hasDefault: hasDefault, maskCount: maskCount)
    }

    static func fallbackPlan(paramCount: Int, hasDefault: Bool, maskCount: Int) -> (changes: Int, defaults: Int)? {
        let defaults = hasDefault ? (paramCount + 30) / 31 : 0
        guard maskCount > defaults else { return nil }
        return (changes: maskCount - defaults, defaults: defaults)
    }

    static func authoritativePlan(paramCount: Int, hasDefault: Bool, maskCount: Int) -> (changes: Int, defaults: Int)? {
        if let result = plan(paramCount: paramCount, hasDefault: hasDefault, maskCount: maskCount) {
            return result
        }
        return fallbackPlan(paramCount: paramCount, hasDefault: hasDefault, maskCount: maskCount)
    }
}
