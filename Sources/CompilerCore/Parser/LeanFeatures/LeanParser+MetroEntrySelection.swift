extension LeanParser {
    enum MetroEntrySelectionOutcome {
        case success([Int])
        case invalid(Int)
    }

    private static func appendMetroEntryU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendMetroEntryString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendMetroEntryU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    /// Plans Metro graph entry selection from an interface graph whose root is owner 0.
    static func metroEntrySelection(
        owners: [(interfaces: [UInt64], methods: [(id: UInt64, key: String, isAbstract: Bool, isSuspend: Bool, parameterCount: UInt64, isUnit: Bool)])]
    ) -> MetroEntrySelectionOutcome? {
        var input: [UInt8] = []
        appendMetroEntryU64(&input, UInt64(owners.count))
        var methodTotal = 0
        for owner in owners {
            appendMetroEntryU64(&input, UInt64(owner.interfaces.count))
            for interface in owner.interfaces { appendMetroEntryU64(&input, interface) }
            appendMetroEntryU64(&input, UInt64(owner.methods.count))
            methodTotal += owner.methods.count
            for method in owner.methods {
                appendMetroEntryU64(&input, method.id)
                appendMetroEntryString(&input, method.key)
                var flags: UInt64 = 0
                if method.isAbstract { flags |= 1 }
                if method.isSuspend { flags |= 2 }
                if method.isUnit { flags |= 4 }
                appendMetroEntryU64(&input, flags)
                appendMetroEntryU64(&input, method.parameterCount)
            }
        }
        guard let result = runScan(MetroEntrySelectionInput(bytes: input), capacityBoost: methodTotal + 4),
              let status = result.words.first
        else { return nil }
        if status == 0, result.words.count == 2 {
            return .invalid(Int(result.words[1]))
        }
        if status == 1, result.words.count >= 2 {
            let count = Int(result.words[1])
            guard result.words.count == count + 2 else { return nil }
            return .success(result.words.dropFirst(2).map(Int.init))
        }
        return nil
    }
}
