import Foundation

public enum LeanPropertyAccessorSlotPlanner {
    public struct Input: Equatable {
        public let mutable: Bool
        public let inheritedGetterSlot: Int?
        public let inheritedSetterSlot: Int?

        public init(mutable: Bool, inheritedGetterSlot: Int?, inheritedSetterSlot: Int?) {
            self.mutable = mutable
            self.inheritedGetterSlot = inheritedGetterSlot
            self.inheritedSetterSlot = inheritedSetterSlot
        }
    }

    public struct Assignment: Equatable {
        public let getterSlot: Int
        public let setterSlot: Int?
    }

    public struct Plan: Equatable {
        public let assignments: [Assignment]
        public let nextSlot: Int
    }

    public static func plan(properties: [Input], startSlot: Int) -> Plan? {
        guard startSlot >= 0, let startWord = UInt64(exactly: startSlot),
              let countWord = UInt64(exactly: properties.count)
        else { return nil }
        var input: [UInt64] = [startWord, countWord]
        for property in properties {
            guard let getterWord = encodeOptionalSlot(property.inheritedGetterSlot),
                  let setterWord = encodeOptionalSlot(property.inheritedSetterSlot)
            else { return nil }
            input.append(property.mutable ? 1 : 0)
            input.append(getterWord)
            input.append(setterWord)
        }
        guard let output = LeanParser.propertyAccessorSlotPlan(input, propertyCount: properties.count),
              output.count == 1 + properties.count * 2,
              let nextSlot = Int(exactly: output[0])
        else { return nil }
        var assignments: [Assignment] = []
        assignments.reserveCapacity(properties.count)
        for index in 0 ..< properties.count {
            let base = 1 + index * 2
            guard let getterSlot = Int(exactly: output[base]),
                  let setterSlot = decodeOptionalSlot(output[base + 1])
            else { return nil }
            assignments.append(Assignment(getterSlot: getterSlot, setterSlot: setterSlot))
        }
        return Plan(assignments: assignments, nextSlot: nextSlot)
    }

    private static func encodeOptionalSlot(_ slot: Int?) -> UInt64? {
        guard let slot else { return 0 }
        guard slot >= 0, slot < Int.max, let encoded = UInt64(exactly: slot + 1) else { return nil }
        return encoded
    }

    private static func decodeOptionalSlot(_ word: UInt64) -> Int?? {
        if word == 0 { return .some(nil) }
        guard let encoded = Int(exactly: word), encoded > 0 else { return nil }
        return .some(encoded - 1)
    }
}
