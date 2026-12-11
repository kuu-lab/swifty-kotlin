extension LeanParser {
    static func suspensionContextLambdaFlags(suppliesSuspension: Bool, inheritsInline: Bool) -> UInt64 {
        var flags: UInt64 = 0
        if suppliesSuspension { flags |= 1 }
        if inheritsInline { flags |= 2 }
        return flags
    }

    static func suspensionContextAllowsSuspension(functionIsSuspend: Bool, lambdaFlags: [UInt64]) -> Bool? {
        guard let result = runScan(SuspensionContextsInput(values: lambdaFlags, functionIsSuspend: functionIsSuspend)),
              result.valid
        else { return nil }
        return result.allowed
    }
}
