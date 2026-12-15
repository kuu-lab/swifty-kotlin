import Foundation

enum LeanRuntimeBuiltinCalleePlanner {
    typealias BuiltinKind = LeanBindings.RuntimeBuiltinKind
    typealias ArgumentKind = LeanBindings.RuntimeBuiltinArgumentKind
    typealias Decision = LeanBindings.RuntimeBuiltinCalleeDecision

    static func decision(
        calleeKind: BuiltinKind,
        argumentCount: Int,
        firstArgumentKind: ArgumentKind,
        secondArgumentKind: ArgumentKind
    ) -> Decision {
        requireLeanResult(LeanParser.runtimeBuiltinCalleeDecision(
            calleeKind: calleeKind,
            argumentCount: UInt8(clamping: argumentCount),
            firstArgumentKind: firstArgumentKind,
            secondArgumentKind: secondArgumentKind
        ))
    }
}
