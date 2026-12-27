@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeScopeFailurePrecedenceTests {
    @Test func failureSelectorPreservesPriorChildAndBodyPrecedence() {
        let prior = runtimeAllocateIllegalStateException(message: "prior child")
        let child = runtimeAllocateIllegalStateException(message: "waited child")
        let bodyFailure = runtimeAllocateIllegalStateException(message: "body")
        let cancellation = runtimeAllocateCancellationException(message: "body cancelled")
        let roots = [prior, child, bodyFailure, cancellation].map { RuntimeGCRootedValue($0) }
        defer { withExtendedLifetime(roots) {} }
        #expect(runtimeCoroutineIsCancellationResult(cancellation))
        #expect(!runtimeCoroutineIsCancellationResult(bodyFailure))

        let cases: [(Int, Int, Int)] = [
            (0, 0, 0),
            (0, child, child),
            (cancellation, 0, cancellation),
            (cancellation, child, child),
            (bodyFailure, 0, bodyFailure),
            (bodyFailure, child, bodyFailure),
            (runtimeNullSentinelInt, 0, runtimeNullSentinelInt),
            (runtimeNullSentinelInt, child, runtimeNullSentinelInt),
        ]
        for (body, waitedChild, expectedWithoutPrior) in cases {
            #expect(runtimeResolveScopeFailure(body: body, priorChild: 0, child: waitedChild) == expectedWithoutPrior)
            #expect(runtimeResolveScopeFailure(body: body, priorChild: prior, child: waitedChild) == prior)
        }
    }
}
