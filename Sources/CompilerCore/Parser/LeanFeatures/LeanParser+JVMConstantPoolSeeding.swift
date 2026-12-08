import Foundation

package struct JVMConstantPoolSeedEntryPlan: Equatable {
    package let bytes: [UInt8]
    package let indexed: Bool
}

extension LeanJVMConstantPool {
    package static func seedPlan(entries: [[UInt8]]) -> (valid: Bool, entries: [JVMConstantPoolSeedEntryPlan])? {
        var input: [UInt8] = []
        appendUInt64LE(UInt64(entries.count), to: &input)
        for entry in entries {
            appendUInt64LE(UInt64(entry.count), to: &input)
            input.append(contentsOf: entry)
        }

        guard let result = LeanParser.runScan(
            JVMConstantPoolSeedingInput(bytes: input),
            capacityBoost: entries.count + 16
        ), let byteCountWord = result.words.first, byteCountWord <= UInt64(Int.max) else {
            return nil
        }

        let byteCount = Int(byteCountWord)
        guard byteCount >= 8, result.words.count == 1 + (byteCount + 7) / 8 else { return nil }
        var payload: [UInt8] = []
        payload.reserveCapacity(byteCount)
        for index in 0..<byteCount {
            let word = result.words[1 + index / 8]
            payload.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }

        var offset = 0
        guard let valid = readUInt64LE(payload, at: &offset) else { return nil }
        if valid == 0 {
            return offset == payload.count ? (false, []) : nil
        }
        guard valid == 1, let count = readUInt64LE(payload, at: &offset), count <= Int.max else { return nil }
        var plans: [JVMConstantPoolSeedEntryPlan] = []
        plans.reserveCapacity(Int(count))
        for _ in 0..<Int(count) {
            guard let length = readUInt64LE(payload, at: &offset), length <= Int.max,
                  let indexed = readUInt64LE(payload, at: &offset), indexed <= 1,
                  length <= payload.count - offset
            else { return nil }
            let bytes = Array(payload[offset..<offset + Int(length)])
            offset += Int(length)
            plans.append(JVMConstantPoolSeedEntryPlan(bytes: bytes, indexed: indexed == 1))
        }
        guard offset == payload.count else { return nil }
        return (true, plans)
    }

    private static func appendUInt64LE(_ value: UInt64, to bytes: inout [UInt8]) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func readUInt64LE(_ bytes: [UInt8], at offset: inout Int) -> UInt64? {
        guard bytes.count - offset >= 8 else { return nil }
        var value: UInt64 = 0
        for index in 0..<8 {
            value |= UInt64(bytes[offset + index]) << UInt64(index * 8)
        }
        offset += 8
        return value
    }
}
