import Foundation

enum LeanSuspendArgumentReshapePlanner {
    static func reshape(argCount: Int, masks: Int) -> [Int]? {
        LeanParser.suspendArgumentReshape(argCount: argCount, masks: masks)
    }

    static func authoritativeReshape(argCount: Int, masks: Int) -> [Int] {
        requireLeanResult(reshape(argCount: argCount, masks: masks))
    }
}
