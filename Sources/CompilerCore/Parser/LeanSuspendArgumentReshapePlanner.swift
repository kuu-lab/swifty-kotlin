import Foundation

enum LeanSuspendArgumentReshapePlanner {
    static func reshape(argCount: Int, masks: Int) -> [Int]? {
        LeanParser.suspendArgumentReshape(argCount: argCount, masks: masks)
    }

    static func fallbackReshape(argCount: Int, masks: Int) -> [Int] {
        let dropCount = masks == 0 ? 0 : masks + 1
        let keepCount = max(argCount - dropCount, 0)
        return Array(0 ..< keepCount) + [argCount] + (0 ..< dropCount).map { keepCount + $0 }
    }

    static func authoritativeReshape(argCount: Int, masks: Int) -> [Int] {
        reshape(argCount: argCount, masks: masks) ?? fallbackReshape(argCount: argCount, masks: masks)
    }
}
