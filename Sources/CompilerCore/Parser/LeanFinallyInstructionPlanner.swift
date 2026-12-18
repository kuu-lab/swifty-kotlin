enum LeanFinallyInstructionPlanner {
    enum Kind: UInt64, CaseIterable {
        case other = 0
        case call = 1
        case virtualCall = 2
        case nullAssert = 3
        case rethrow = 4
    }

    struct Plan: Equatable {
        let requiresGuard: Bool
        let routesToOuterHandler: Bool
    }

    static func plan(kinds: [Kind], hasOuterHandler: Bool) -> Plan {
        guard let result = LeanParser.runScan(FinallyInstructionPlanInput(
            instructions: kinds.map(\.rawValue),
            hasOuterHandler: hasOuterHandler
        )), result.valid else {
            preconditionFailure("LeanFinallyInstructionPlanner did not return a valid result")
        }
        return Plan(
            requiresGuard: result.requiresGuard,
            routesToOuterHandler: result.routesToOuterHandler
        )
    }

    static func plan(instructions: [KIRInstruction], hasOuterHandler: Bool) -> Plan {
        plan(kinds: instructions.map(kind(of:)), hasOuterHandler: hasOuterHandler)
    }

    private static func kind(of instruction: KIRInstruction) -> Kind {
        switch instruction {
        case .call: .call
        case .virtualCall: .virtualCall
        case .nullAssert: .nullAssert
        case .rethrow: .rethrow
        default: .other
        }
    }
}
