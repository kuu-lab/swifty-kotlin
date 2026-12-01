public enum LeanThrownChannelPlanner {
    public enum Plan: UInt8 {
        case storeResult = 1
        case storeCopyTarget = 2
        case branchOnNonzero = 3
    }

    public static func plan(hasSlot: Bool, hasResult: Bool, hasCopyTarget: Bool) -> Plan? {
        guard let code = LeanParser.thrownSlotPlan(
            hasSlot: hasSlot,
            hasResult: hasResult,
            hasCopyTarget: hasCopyTarget
        ) else {
            preconditionFailure("Lean throw channel planner is unavailable")
        }
        if code == 0 { return nil }
        guard let plan = Plan(rawValue: code) else {
            preconditionFailure("Invalid Lean throw channel plan: \(code)")
        }
        return plan
    }
}
