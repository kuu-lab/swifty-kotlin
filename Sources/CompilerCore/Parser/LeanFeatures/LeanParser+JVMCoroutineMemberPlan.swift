import Foundation

extension LeanParser {
    static func jvmCoroutineMemberPlanDecision(
        memberName: String,
        argumentCount: UInt64,
        hasSuspendFunctionType: Bool,
        suspendFunctionHasReceiver: Bool,
        createCoroutineCalleeValid: Bool,
        isContinuationReceiver: Bool,
        isResultReceiver: Bool
    ) -> JVMCoroutineMemberPlanResult? {
        runScan(JVMCoroutineMemberPlanInput(
            memberName: Array(memberName.utf8),
            argumentCount: argumentCount,
            hasSuspendFunctionType: hasSuspendFunctionType,
            suspendFunctionHasReceiver: suspendFunctionHasReceiver,
            createCoroutineCalleeValid: createCoroutineCalleeValid,
            isContinuationReceiver: isContinuationReceiver,
            isResultReceiver: isResultReceiver
        ))
    }
}
