enum LeanIncrementDecrementCallPlanner {
    enum ArgumentGroup: UInt64 {
        case captures = 0
        case dispatchReceiver = 1
        case target = 2
        case context = 3
        case normalized = 4
        case reified = 5
        case defaultMasks = 6
    }

    enum Dispatch: UInt64 {
        case runtimeCollection = 0
        case virtual = 1
        case direct = 2
    }

    struct Plan {
        let usesDefaultStub: Bool
        let virtualUsesDispatchReceiver: Bool
        let arguments: [ArgumentGroup]
        let ordinaryDispatches: [Dispatch]
    }

    static func plan(
        hasDispatchReceiver: Bool,
        hasOmittedDefaults: Bool,
        hasExternalCallee: Bool,
        hasExternalStub: Bool
    ) -> Plan {
        let result = requireLeanResult(LeanParser.runScan(IncrementDecrementCallInput(
            hasDispatchReceiver: hasDispatchReceiver,
            hasOmittedDefaults: hasOmittedDefaults,
            hasExternalCallee: hasExternalCallee,
            hasExternalStub: hasExternalStub
        )))
        precondition(result.argumentGroupCount <= UInt64(result.words.count))
        let argumentGroupCount = Int(result.argumentGroupCount)
        return Plan(
            usesDefaultStub: result.usesDefaultStub,
            virtualUsesDispatchReceiver: result.virtualUsesDispatchReceiver,
            arguments: result.words.prefix(argumentGroupCount).map { requireLeanResult(ArgumentGroup(rawValue: $0)) },
            ordinaryDispatches: result.words.dropFirst(argumentGroupCount).map { requireLeanResult(Dispatch(rawValue: $0)) }
        )
    }
}
