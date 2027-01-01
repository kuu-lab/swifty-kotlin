package enum LeanJVMSignatureVariables {
    package static func decode(
        _ signature: String?, parameterCount: Int
    ) -> (parameters: [Int: String], result: String?)? {
        guard let signature, let count = UInt64(exactly: parameterCount) else { return nil }
        let characters = Array(signature)
        let input = JVMSignatureVariablesInput(
            tokens: characters.map { $0.asciiValue ?? 0 }, parameterCount: count
        )
        guard let plan = LeanParser.runScan(input, capacityBoost: 2 * characters.count) else {
            preconditionFailure("Lean JVM signature variable decoder unavailable")
        }
        guard plan.valid else { return nil }
        precondition(plan.ranges.count.isMultiple(of: 3))
        var parameters: [Int: String] = [:]
        var result: String?
        for i in stride(from: 0, to: plan.ranges.count, by: 3) {
            guard let position = Int(exactly: plan.ranges[i]), position <= parameterCount,
                  let start = Int(exactly: plan.ranges[i + 1]),
                  let end = Int(exactly: plan.ranges[i + 2]), start <= end, end <= characters.count
            else { preconditionFailure("Invalid Lean JVM signature variable range") }
            let name = String(characters[start ..< end])
            if position == parameterCount {
                result = name
            } else {
                parameters[position] = name
            }
        }
        return (parameters, result)
    }
}
