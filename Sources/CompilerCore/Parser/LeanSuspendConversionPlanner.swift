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
        if let tag = LeanParser.suspendConversionDecision(
            targetIsSuspendFunction: targetIsSuspendFunction ? 1 : 0,
            kind: UInt8(sourceKind.rawValue), isSuspend: sourceIsSuspend ? 1 : 0, nonNull: sourceNonNull ? 1 : 0
        ), let decision = Decision(rawValue: UInt64(tag)) {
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
