enum LeanToCollectionRewritePlanner {
    enum Runtime: UInt8 {
        case none
        case collection
        case sequence
    }

    enum ResultKind: UInt8 {
        case untracked
        case list
        case set
    }

    struct Input {
        let receiverIsList: Bool
        let receiverIsSet: Bool
        let receiverIsArray: Bool
        let receiverIsSequence: Bool
        let destinationIsList: Bool
        let destinationIsSet: Bool
    }

    struct Plan {
        let runtime: Runtime
        let aliasesDestination: Bool
        let resultKind: ResultKind
    }

    static func plan(_ input: Input) -> Plan {
        let encoded = requireLeanResult(LeanParser.toCollectionRewritePlan(ToCollectionRewritePlanInput(
            receiverList: input.receiverIsList ? 1 : 0,
            receiverSet: input.receiverIsSet ? 1 : 0,
            receiverArray: input.receiverIsArray ? 1 : 0,
            receiverSequence: input.receiverIsSequence ? 1 : 0,
            destinationList: input.destinationIsList ? 1 : 0,
            destinationSet: input.destinationIsSet ? 1 : 0
        )))
        guard encoded & 0xe0 == 0 else {
            preconditionFailure("LeanToCollectionRewritePlanner returned a plan with unknown bits")
        }
        let bits = encoded
        guard let runtime = Runtime(rawValue: bits & 0x03),
              let resultKind = ResultKind(rawValue: (bits >> 3) & 0x03)
        else {
            preconditionFailure("LeanToCollectionRewritePlanner returned an invalid plan")
        }
        return Plan(
            runtime: runtime,
            aliasesDestination: bits & 0x04 != 0,
            resultKind: resultKind
        )
    }
}
