@testable import CompilerCore
import Testing

@Suite
struct CoroutineLauncherBlockPlanTests {
    @Test
    func recognizesOnlySupportedKotlinxLaunchersAndStubsOrTimeoutLinks() {
        let candidate = argument(isSuspend: true, hasReceiver: true)

        let stub = plan(functionName: "runBlocking", isSyntheticStub: true, arguments: [candidate])
        #expect(stub.shouldAdapt)

        let timeoutLink = plan(
            functionName: "withTimeoutOrNull",
            externalLinkName: "kk_with_timeout_or_null_throwing",
            arguments: [candidate]
        )
        #expect(timeoutLink.shouldAdapt)

        let unsupportedLink = plan(
            functionName: "withTimeoutOrNull",
            externalLinkName: "kk_timeout_unrelated",
            arguments: [candidate]
        )
        #expect(!unsupportedLink.shouldAdapt)

        let unsupportedPackage = plan(
            qualifiedName: "kotlinx.coroutinesx",
            functionName: "runBlocking",
            isSyntheticStub: true,
            arguments: [candidate]
        )
        #expect(!unsupportedPackage.shouldAdapt)

        let missingStubOrLink = plan(functionName: "async", arguments: [candidate])
        #expect(!missingStubOrLink.shouldAdapt)
    }

    @Test
    func selectsFirstSuspendReceiverWithoutValueParameters() {
        let result = plan(
            functionName: "withTimeout",
            externalLinkName: "kk_with_timeout",
            arguments: [
                argument(isSuspend: true, hasReceiver: false),
                argument(isSuspend: true, hasReceiver: true, parameterCount: 1),
                argument(isSuspend: true, hasReceiver: true, hasCallableValue: true),
                argument(isSuspend: true, hasReceiver: true),
            ]
        )

        #expect(result.shouldAdapt)
        #expect(result.blockIndex == 2)
    }

    @Test
    func skipsBlockWhenItsCoroutineScopeIsAlreadyBound() {
        let result = plan(
            functionName: "launch",
            isSyntheticStub: true,
            hasBoundScope: true,
            arguments: [argument(isSuspend: true, hasReceiver: true)]
        )

        #expect(!result.shouldAdapt)
    }

    @Test
    func requestsLazyLinkLookupOnlyForAValidTimeoutCandidate() {
        let result = plan(
            functionName: "withTimeout",
            externalLinkLookupComplete: false,
            arguments: [argument(isSuspend: true, hasReceiver: true)]
        )

        #expect(!result.shouldAdapt)
        #expect(result.needsExternalLinkLookup)
    }

    @Test
    func putsScopeBeforeCapturesOnlyForMarkedCallableValues() {
        let candidate = argument(isSuspend: true, hasReceiver: true, hasCallableValue: true)
        let nonCallable = argument(isSuspend: true, hasReceiver: true)
        #expect(!plan(functionName: "async", isSyntheticStub: true, receiverFirstMarker: true, arguments: [nonCallable]).scopeFirst)
        #expect(!plan(functionName: "async", isSyntheticStub: true, arguments: [candidate]).scopeFirst)
        #expect(plan(functionName: "async", isSyntheticStub: true, receiverFirstMarker: true, arguments: [candidate]).scopeFirst)
    }

    private func plan(
        qualifiedName: String = "kotlinx.coroutines",
        functionName: String,
        externalLinkName: String? = nil,
        externalLinkLookupComplete: Bool = true,
        isSyntheticStub: Bool = false,
        hasBoundScope: Bool = false,
        receiverFirstMarker: Bool = false,
        arguments: [CoroutineLauncherBlockPlanArgument]
    ) -> CoroutineLauncherBlockPlanResult {
        LeanParser.coroutineLauncherBlockPlan(
            qualifiedName: qualifiedName,
            functionName: functionName,
            externalLinkName: externalLinkName,
            externalLinkLookupComplete: externalLinkLookupComplete,
            isSyntheticStub: isSyntheticStub,
            hasBoundScope: hasBoundScope,
            receiverFirstMarker: receiverFirstMarker,
            arguments: arguments
        )
    }

    private func argument(
        isSuspend: Bool,
        hasReceiver: Bool,
        parameterCount: UInt64 = 0,
        hasCallableValue: Bool = false
    ) -> CoroutineLauncherBlockPlanArgument {
        CoroutineLauncherBlockPlanArgument(
            isSuspend: isSuspend,
            hasReceiver: hasReceiver,
            parameterCount: parameterCount,
            hasCallableValue: hasCallableValue
        )
    }
}
