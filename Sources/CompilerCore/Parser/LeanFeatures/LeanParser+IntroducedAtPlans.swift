import Foundation

extension LeanParser {
    /// Decodes Lean `@IntroducedAt` overload plans. The input uses three bytes
    /// per value parameter: flags bit 0 = versioned, bit 1 = has default,
    /// bit 2 = vararg, followed by the little-endian sorted version rank + 1.
    /// Remaining input bytes are ignored padding that reserves enough scan
    /// output capacity for the quadratic wrapper-index stream.
    static func introducedAtOverloadPlans(
        parameters: [(versionRank: Int?, hasDefault: Bool, isVararg: Bool)],
        versionCount: Int,
        hasJvmOverloads: Bool
    ) -> [(indices: [Int], preservesDefaultValues: Bool)]? {
        let parameterCount = parameters.count
        guard versionCount >= 0, versionCount <= UInt16.max - 1 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(parameterCount * 3)
        for parameter in parameters {
            var flags: UInt8 = 0
            if parameter.versionRank != nil { flags |= 1 }
            if parameter.hasDefault { flags |= 2 }
            if parameter.isVararg { flags |= 4 }
            let versionCode = parameter.versionRank.map { $0 + 1 } ?? 0
            guard versionCode >= 0, versionCode <= UInt16.max else { return nil }
            bytes.append(flags)
            bytes.append(UInt8(versionCode & 0xff))
            bytes.append(UInt8((versionCode >> 8) & 0xff))
        }

        let paddedCount = max(bytes.count, 16 * parameterCount * (parameterCount + 2))
        if paddedCount > bytes.count {
            bytes.append(contentsOf: repeatElement(0, count: paddedCount - bytes.count))
        }

        guard let result = runScan(IntroducedAtPlansInput(
            bytes: bytes,
            parameterCount: UInt64(parameterCount),
            versionCount: UInt64(versionCount),
            hasJvmOverloads: hasJvmOverloads ? 1 : 0
        )), let planCountWord = result.words.first,
              planCountWord <= UInt64(Int.max)
        else { return nil }

        let planCount = Int(planCountWord)
        var offset = 1
        var plans: [(indices: [Int], preservesDefaultValues: Bool)] = []
        plans.reserveCapacity(planCount)
        for _ in 0 ..< planCount {
            guard offset + 2 <= result.words.count,
                  result.words[offset] <= 1,
                  result.words[offset + 1] <= UInt64(Int.max)
            else { return nil }
            let preservesDefaults = result.words[offset] == 1
            let indexCount = Int(result.words[offset + 1])
            offset += 2
            guard offset + indexCount <= result.words.count else { return nil }

            var indices: [Int] = []
            indices.reserveCapacity(indexCount)
            for _ in 0 ..< indexCount {
                let word = result.words[offset]
                guard word <= UInt64(Int.max) else { return nil }
                let index = Int(word)
                guard index >= 0, index < parameterCount else { return nil }
                indices.append(index)
                offset += 1
            }
            guard indices == indices.sorted(), indices.count == Set(indices).count else { return nil }
            plans.append((indices: indices, preservesDefaultValues: preservesDefaults))
        }
        guard offset == result.words.count else { return nil }
        return plans
    }
}
