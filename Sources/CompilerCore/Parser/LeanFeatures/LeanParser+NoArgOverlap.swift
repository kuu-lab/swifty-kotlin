extension LeanParser {
    private static func appendNoArgOverlapU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    /// Returns whether an existing constructor already makes the plugin's
    /// zero-argument constructor redundant. Missing default flags are false.
    static func noArgShouldSkip(
        constructors: [(parameterCount: UInt64, defaultFlags: [Bool], isPrimary: Bool)]
    ) -> Bool? {
        var input: [UInt8] = []
        appendNoArgOverlapU64(&input, UInt64(constructors.count))
        for ctor in constructors {
            appendNoArgOverlapU64(&input, ctor.parameterCount)
            appendNoArgOverlapU64(&input, UInt64(ctor.defaultFlags.count))
            input.append(contentsOf: ctor.defaultFlags.map { $0 ? 1 : 0 })
            input.append(ctor.isPrimary ? 1 : 0)
        }
        guard let result = runScan(NoArgOverlapInput(bytes: input), capacityBoost: 2),
              result.words.count == 1
        else { return nil }
        switch result.words[0] {
        case 0: return false
        case 1: return true
        default: return nil
        }
    }
}
