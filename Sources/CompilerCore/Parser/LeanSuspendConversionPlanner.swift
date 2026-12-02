import Foundation

public enum LeanSuspendConversionPlanner {
    public enum SourceKind: UInt64 {
        case functionType = 0
        case classDirectFunction = 1
        case classInheritedOnly = 2
        case classNoFunction = 3
        case other = 4
    }

    public enum Decision: UInt64 {
        case reject = 0
        case useDirect = 1
        case useInherited = 2
    }

    public static func decide(
        targetIsSuspendFunction: Bool,
        sourceKind: SourceKind,
        sourceIsSuspend: Bool,
        sourceNonNull: Bool
    ) -> Decision {
        var flags: UInt64 = targetIsSuspendFunction ? 1 : 0
        flags += sourceKind.rawValue << 1
        if sourceIsSuspend { flags += 1 << 4 }
        if sourceNonNull { flags += 1 << 5 }
        if let raw = LeanParser.suspendConversionDecision(flags: flags),
           let decision = Decision(rawValue: raw) {
            return decision
        }
        return fallback(
            targetIsSuspendFunction: targetIsSuspendFunction,
            sourceKind: sourceKind,
            sourceIsSuspend: sourceIsSuspend,
            sourceNonNull: sourceNonNull
        )
    }

    private static func fallback(
        targetIsSuspendFunction: Bool,
        sourceKind: SourceKind,
        sourceIsSuspend: Bool,
        sourceNonNull: Bool
    ) -> Decision {
        guard targetIsSuspendFunction else { return .reject }
        switch sourceKind {
        case .functionType:
            return (!sourceIsSuspend && sourceNonNull) ? .useDirect : .reject
        case .classDirectFunction:
            return sourceNonNull ? .useDirect : .reject
        case .classInheritedOnly:
            return .useInherited
        case .classNoFunction, .other:
            return .reject
        }
    }
}
