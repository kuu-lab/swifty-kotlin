import Foundation

public enum LeanGCRootClearancePlanner {
    // Plans clearance for zero-based expression bit indices. Slot ordinals must
    // be unique: a shared slot cannot prove which expression keeps it live, so
    // the conservative result for that malformed allocation is an empty plan.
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

        let ordinals = slots.values.sorted()
        if Set(ordinals).count != ordinals.count {
            return []
        }
        let maxIndex = ([-1] + candidates.map(Int.init) + live.map(Int.init) + slots.keys.map(Int.init)).max() ?? -1
        let valueCount = maxIndex + 1
        var liveWords = Array(repeating: UInt64(0), count: valueCount)
        for expression in live {
            liveWords[Int(expression)] = 1
        }
        var slotWords = Array(repeating: UInt64(rootCount), count: valueCount)
        for (expression, slot) in slots {
            slotWords[Int(expression)] = UInt64(slot)
        }

        var input: [UInt64] = [
            UInt64(rootCount),
            UInt64(candidates.count),
            UInt64(valueCount),
        ]
        input.reserveCapacity(3 + candidates.count + valueCount * 2)
        input.append(contentsOf: candidates.map { UInt64(bitPattern: Int64($0)) })
        input.append(contentsOf: liveWords)
        input.append(contentsOf: slotWords)
        guard let output = LeanParser.gcRootClearancePlan(input, candidateCount: candidates.count),
              let count = Int(exactly: output.first ?? UInt64.max),
              output.count == count + 1
        else { return nil }
        let allowed = Set(candidates)
        var plan: [Int32] = []
        plan.reserveCapacity(count)
        for word in output.dropFirst() {
            guard word <= UInt64(Int32.max), let expression = Int32(exactly: word), allowed.contains(expression) else { return nil }
            plan.append(expression)
        }
        return plan
    }
}
