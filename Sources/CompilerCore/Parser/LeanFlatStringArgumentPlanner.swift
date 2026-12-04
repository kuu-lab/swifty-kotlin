import Foundation

public enum LeanFlatStringArgumentPlanner {
    public enum Slot: Equatable {
        case single(Int)
        case field(Int, Int)
    }

    public static func expansionPlan(isString: [Bool]) -> [Slot]? {
        guard let planned = authoritativePlan(isString) else {
            preconditionFailure("LeanFlatStringArgumentPlanner did not return a valid result")
        }
        return planned
    }

    private static func authoritativePlan(_ isString: [Bool]) -> [Slot]? {
        var input: [UInt64] = [UInt64(isString.count)]
        for flag in isString { input.append(flag ? 1 : 0) }
        guard let scanResult = LeanParser.runScan(FlatStringArgumentInput(words: input)),
              scanResult.valid != 0, !scanResult.output.isEmpty
        else { return nil }
        let output = scanResult.output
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
}
