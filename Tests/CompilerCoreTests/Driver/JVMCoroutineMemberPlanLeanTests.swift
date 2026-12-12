#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct JVMCoroutineMemberPlanLeanTests {
    private func decision(
        _ name: String,
        argumentCount: Int,
        hasSuspendFunctionType: Bool = false,
        suspendFunctionHasReceiver: Bool = false,
        createCoroutineCalleeValid: Bool = false,
        isContinuationReceiver: Bool = false,
        isResultReceiver: Bool = false
    ) throws -> LeanJVMCoroutineMemberPlan.Decision {
        try #require(LeanJVMCoroutineMemberPlan.decision(
            memberName: name,
            argumentCount: argumentCount,
            hasSuspendFunctionType: hasSuspendFunctionType,
            suspendFunctionHasReceiver: suspendFunctionHasReceiver,
            createCoroutineCalleeValid: createCoroutineCalleeValid,
            isContinuationReceiver: isContinuationReceiver,
            isResultReceiver: isResultReceiver
        ))
    }

    @Test
    func selectsSuspendFunctionLoweringBeforeNominalReceivers() throws {
        let start = try decision(
            "startCoroutine",
            argumentCount: 1,
            hasSuspendFunctionType: true,
            isContinuationReceiver: true,
            isResultReceiver: true
        )
        #expect(start == .init(lowering: .startCoroutine, evaluateReceiver: true, argumentEvaluation: .allSupplied))

        let create = try decision(
            "createCoroutine",
            argumentCount: 2,
            hasSuspendFunctionType: true,
            suspendFunctionHasReceiver: true,
            createCoroutineCalleeValid: true,
            isContinuationReceiver: true,
            isResultReceiver: true
        )
        #expect(create == .init(lowering: .createCoroutine, evaluateReceiver: true, argumentEvaluation: .allSupplied))
    }

    @Test
    func invalidCreateCoroutineCalleePassesThroughBeforeEvaluationOrArityRejection() throws {
        let decision = try decision(
            "createCoroutine",
            argumentCount: 0,
            hasSuspendFunctionType: true,
            suspendFunctionHasReceiver: true,
            createCoroutineCalleeValid: false,
            isContinuationReceiver: true,
            isResultReceiver: true
        )

        #expect(decision == .init(lowering: .passThrough, evaluateReceiver: false, argumentEvaluation: .none))
    }

    @Test(arguments: [0, 2, 3])
    func wrongSuspendFunctionArityStillEvaluatesReceiverAndSuppliedArguments(argumentCount: Int) throws {
        let decision = try decision(
            "startCoroutine",
            argumentCount: argumentCount,
            hasSuspendFunctionType: true
        )

        #expect(decision == .init(lowering: .unsupportedSuspendFunctionArity, evaluateReceiver: true, argumentEvaluation: .allSupplied))
    }

    @Test
    func continuationRoutesPrecedeResultOnlyWhenTheirNameAndArityMatch() throws {
        let context = try decision(
            "context",
            argumentCount: 0,
            isContinuationReceiver: true,
            isResultReceiver: true
        )
        #expect(context == .init(lowering: .continuationContext, evaluateReceiver: true, argumentEvaluation: .none))

        let resume = try decision(
            "resumeWith",
            argumentCount: 1,
            isContinuationReceiver: true,
            isResultReceiver: true
        )
        #expect(resume == .init(lowering: .continuationResume, evaluateReceiver: true, argumentEvaluation: .single))

        let resumeWithException = try decision(
            "resumeWithException",
            argumentCount: 1,
            isContinuationReceiver: true,
            isResultReceiver: true
        )
        #expect(resumeWithException == .init(lowering: .continuationResumeWithException, evaluateReceiver: true, argumentEvaluation: .single))
    }

    @Test
    func unmatchedContinuationShapeFallsThroughToResultSelection() throws {
        let result = try decision(
            "getOrThrow",
            argumentCount: 0,
            isContinuationReceiver: true,
            isResultReceiver: true
        )
        #expect(result == .init(lowering: .resultGetOrThrow, evaluateReceiver: true, argumentEvaluation: .none))

        let wrongArityResume = try decision(
            "resume",
            argumentCount: 0,
            isContinuationReceiver: true,
            isResultReceiver: true
        )
        #expect(wrongArityResume == .init(lowering: .passThrough, evaluateReceiver: true, argumentEvaluation: .none))
    }

    @Test(arguments: [
        ("getOrThrow", LeanJVMCoroutineMemberPlan.Lowering.resultGetOrThrow),
        ("isSuccess", .resultIsSuccess),
        ("isFailure", .resultIsFailure),
        ("exceptionOrNull", .resultExceptionOrNull),
    ])
    func selectsResultMemberLowering(
        name: String,
        expected: LeanJVMCoroutineMemberPlan.Lowering
    ) throws {
        let decision = try decision(
            name,
            argumentCount: 0,
            isResultReceiver: true
        )

        #expect(decision == .init(lowering: expected, evaluateReceiver: true, argumentEvaluation: .none))
    }

    @Test
    func resultUnknownZeroArityMemberEvaluatesReceiverBeforePassingThrough() throws {
        let decision = try decision(
            "unknownMember",
            argumentCount: 0,
            isContinuationReceiver: true,
            isResultReceiver: true
        )

        #expect(decision == .init(lowering: .passThrough, evaluateReceiver: true, argumentEvaluation: .none))
    }

    @Test(arguments: [
        ("unknownMember", 1, false, true),
        ("getOrThrow", 1, false, true),
        ("unknownMember", 0, false, false),
        ("context", 1, true, false),
    ])
    func unmatchedShapesEvaluateNothing(
        name: String,
        argumentCount: Int,
        isContinuationReceiver: Bool,
        isResultReceiver: Bool
    ) throws {
        let decision = try decision(
            name,
            argumentCount: argumentCount,
            isContinuationReceiver: isContinuationReceiver,
            isResultReceiver: isResultReceiver
        )

        #expect(decision == .init(lowering: .passThrough, evaluateReceiver: false, argumentEvaluation: .none))
    }

    @Test
    func memberNameMatchingIsExactAtTheLeanBoundary() throws {
        let decision = try decision(
            "resumeWith\0",
            argumentCount: 1,
            isContinuationReceiver: true,
            isResultReceiver: true
        )

        #expect(decision == .init(lowering: .passThrough, evaluateReceiver: false, argumentEvaluation: .none))
    }
}
#endif
