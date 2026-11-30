import Foundation

public enum LeanGCRootClearancePlanner {
    public static func plan(
        candidates: [Int32],
        live: [Int32],
        slots: [Int32: Int],
        rootCount: Int
    ) -> [Int32]? {
        guard rootCount >= 0,
              candidates.allSatisfy({ $0 >= 0 }),
              live.allSatisfy({ $0 >= 0 }),
              slots.allSatisfy({ $0.key >= 0 && $0.value >= 0 })
        else { return nil }

        var input: [UInt64] = [
            UInt64(rootCount),
            UInt64(candidates.count),
            UInt64(live.count),
            UInt64(slots.count),
        ]
        input.reserveCapacity(4 + candidates.count + live.count + slots.count * 2)
        input.append(contentsOf: candidates.map { UInt64(bitPattern: Int64($0)) })
        input.append(contentsOf: live.map { UInt64(bitPattern: Int64($0)) })
        for (expression, slot) in slots.sorted(by: { $0.key < $1.key }) {
            input.append(UInt64(bitPattern: Int64(expression)))
            input.append(UInt64(slot))
        }
        guard let output = LeanParser.gcRootClearancePlan(input, candidateCount: candidates.count),
              let count = Int(exactly: output.first ?? UInt64.max),
              output.count == count + 1
        else { return nil }
        var plan: [Int32] = []
        plan.reserveCapacity(count)
        for word in output.dropFirst() {
            guard word <= UInt64(Int32.max), let expression = Int32(exactly: word) else { return nil }
            plan.append(expression)
        }
        return plan
    }
}
