extension LeanParser {
    enum EnumEntryOverrideCheck: UInt8 {
        case hasCandidates = 0
        case isFunction = 1
        case hasSourceBackedFunction = 2
        case hasCompleteFunctionIndex = 3
        case hasCompleteOtherMemberIndex = 4
        case hasFunctionNamesake = 5
        case parentIsOverridable = 6
    }

    enum EnumEntryOverrideAction: UInt8 {
        case checkParent = 0
        case checkMemberKind = 1
        case checkSourceBackedFunction = 2
        case checkFunctionIndex = 3
        case checkOtherMemberIndex = 4
        case checkFunctionNamesake = 5
        case reportOverrideNothing = 6
        case reportFinalParent = 7
        case finish = 8
    }

    private static let enumEntryOverrideBinding = EnumEntryOverrideScalar(resolve: resolveFeatureSymbol)

    static func enumEntryOverrideAction(
        after check: EnumEntryOverrideCheck,
        answer: Bool?
    ) -> EnumEntryOverrideAction {
        let encodedAnswer: UInt8 = answer.map { $0 ? 1 : 0 } ?? 2
        let result = enumEntryOverrideBinding?.call(EnumEntryOverrideInput(
            check: check.rawValue,
            answer: encodedAnswer
        ))
        return requireLeanResult(result.flatMap { EnumEntryOverrideAction(rawValue: $0.action) })
    }
}
