import Foundation

enum LeanRuntimeBuiltinCalleePlanner {
    enum BuiltinKind: UInt8 {
        case other = 0
        case primitiveArray = 1
        case regex = 2
        case stringBuilder = 3
    }

    enum ArgumentKind: UInt8 {
        case unresolved = 0
        case string = 1
        case charSequence = 2
        case setLike = 3
        case other = 4
    }

    enum Decision: UInt64 {
        case noRewrite = 0
        case primitiveArray = 1
        case regexPattern = 2
        case regexOption = 3
        case regexOptions = 4
        case stringBuilderEmpty = 5
        case stringBuilderString = 6
        case stringBuilderCharSequence = 7
        case stringBuilderCapacity = 8
        case stringBuilderUnresolved = 9
    }

    static func decision(
        calleeKind: BuiltinKind,
        argumentCount: Int,
        firstArgumentKind: ArgumentKind,
        secondArgumentKind: ArgumentKind
    ) -> Decision {
        let tag = requireLeanResult(LeanParser.runtimeBuiltinCalleeDecision(
            calleeKind: calleeKind.rawValue,
            argumentCount: UInt8(clamping: argumentCount),
            firstArgumentKind: firstArgumentKind.rawValue,
            secondArgumentKind: secondArgumentKind.rawValue
        ))
        guard let decision = Decision(rawValue: UInt64(tag)) else {
            preconditionFailure("Lean returned an unknown runtime builtin callee decision")
        }
        return decision
    }
}
