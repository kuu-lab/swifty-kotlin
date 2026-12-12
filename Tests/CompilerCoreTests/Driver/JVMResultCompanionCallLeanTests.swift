#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct JVMResultCompanionCallLeanTests {
    @Test(arguments: [
        ("success", false, LeanJVMResultCompanionCall.Lowering.successCarrier),
        ("success", true, LeanJVMResultCompanionCall.Lowering.successBoxed),
        ("failure", false, LeanJVMResultCompanionCall.Lowering.failureCarrier),
        ("failure", true, LeanJVMResultCompanionCall.Lowering.failureBoxed),
    ])
    func selectsCarrierFromNameAndStdlibMode(
        name: String,
        stdlibOnly: Bool,
        expected: LeanJVMResultCompanionCall.Lowering
    ) throws {
        let decision = try #require(LeanJVMResultCompanionCall.decision(
            ownerName: "kotlin/Result$Companion",
            calleeName: name,
            isResolved: true,
            isUserDeclaration: false,
            argumentCount: 1,
            stdlibOnly: stdlibOnly
        ))

        #expect(decision.lowering == expected)
        #expect(decision.argumentEvaluationCount == 1)
    }

    @Test(arguments: [
        ("kotlin/Other$Companion", "success", true, false, 1),
        ("kotlin/Result$Companion", "success", false, false, 1),
        ("kotlin/Result$Companion", "success", true, true, 1),
        ("kotlin/Result$Companion", "other", true, false, 1),
        ("kotlin/Result$Companion", "failure", true, false, 0),
        ("kotlin/Result$Companion", "success", true, false, 2),
    ])
    func passesThroughUnresolvedShadowedUnknownOrWrongArityCalls(
        ownerName: String,
        name: String,
        isResolved: Bool,
        isUserDeclaration: Bool,
        argumentCount: Int
    ) throws {
        let decision = try #require(LeanJVMResultCompanionCall.decision(
            ownerName: ownerName,
            calleeName: name,
            isResolved: isResolved,
            isUserDeclaration: isUserDeclaration,
            argumentCount: argumentCount,
            stdlibOnly: true
        ))

        #expect(decision.lowering == .passThrough)
        #expect(decision.argumentEvaluationCount == 0)
    }
}
#endif
