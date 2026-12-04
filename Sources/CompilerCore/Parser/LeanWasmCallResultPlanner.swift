package enum LeanWasmCallResultPlanner {
    package enum ResultAction: UInt8 {
        case drop = 0
        case store = 1
    }

    package enum ThrownAction: UInt8 {
        case none = 0
        case clearLocal = 1
        case captureAndClearGlobal = 2
        case returnZeroIfThrown = 3
    }

    private static let binding = WasmCallResultPlanScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func plan(
        hasResultLocal: Bool,
        canThrow: Bool,
        hasThrownLocal: Bool
    ) -> (result: ResultAction, thrown: ThrownAction) {
        guard let raw = binding?.call(WasmCallResultPlanInput(
            hasResultLocal: hasResultLocal ? 1 : 0,
            canThrow: canThrow ? 1 : 0,
            hasThrownLocal: hasThrownLocal ? 1 : 0
        )),
            let result = ResultAction(rawValue: raw.resultCode),
            let thrown = ThrownAction(rawValue: raw.thrownCode)
        else {
            preconditionFailure("Lean Wasm call result planner did not return a valid plan")
        }
        return (result, thrown)
    }
}
