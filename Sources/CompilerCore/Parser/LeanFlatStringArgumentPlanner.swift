import Foundation

public enum LeanFlatStringArgumentPlanner {
    public enum Slot: Equatable {
        case single(Int)
        case field(Int, Int)
    }

    public static func expansionPlan(isString: [Bool]) -> [Slot]? {
        var input: [UInt64] = [UInt64(isString.count)]
        for flag in isString { input.append(flag ? 1 : 0) }
        let capacity = 1 + isString.count * 4 * 3 + 2
        guard let output = LeanParser.flatStringArgumentPlan(input, outputCapacity: capacity),
              !output.isEmpty
        else { return nil }
        let count = Int(output[0])
        guard output.count == 1 + count * 3 else { return nil }
        var slots: [Slot] = []
        for index in 0 ..< count {
            let base = 1 + index * 3
            switch output[base] {
            case 1 where output[base + 2] == 0:
                slots.append(.single(Int(output[base + 1])))
            case 4:
                slots.append(.field(Int(output[base + 1]), Int(output[base + 2])))
            default:
                return nil
            }
        }
        return slots
    }

    public static func expansionWidth(isStringArgument: Bool) -> Int {
        isStringArgument ? 4 : 1
    }
}
