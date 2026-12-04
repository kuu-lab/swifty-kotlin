import Foundation

enum LeanComposeMaskPlanner {
    static func plan(paramCount: Int, hasDefault: Bool, maskCount: Int) -> (changes: Int, defaults: Int)?? {
        LeanParser.composeMaskPlan(paramCount: paramCount, hasDefault: hasDefault, maskCount: maskCount)
    }

    static func authoritativePlan(paramCount: Int, hasDefault: Bool, maskCount: Int) -> (changes: Int, defaults: Int)? {
        requireLeanResult(plan(paramCount: paramCount, hasDefault: hasDefault, maskCount: maskCount))
    }
}
