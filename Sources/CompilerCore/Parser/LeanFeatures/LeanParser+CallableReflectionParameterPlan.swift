extension LeanParser {
    static func callableReflectionParameterPlan(_ input: [UInt64], parameterCount: Int) -> [UInt64]? {
        guard parameterCount >= 0 else { return nil }
        let (rows, overflow) = parameterCount.multipliedReportingOverflow(by: 6)
        let (capacity, capacityOverflow) = rows.addingReportingOverflow(2)
        guard !overflow, !capacityOverflow,
              let result = runScan(
                  CallableReflectionParametersInput(values: input),
                  capacityBoost: capacity
              ), result.valid != 0,
              result.output.count == rows
        else { return nil }
        return result.output
    }
}
