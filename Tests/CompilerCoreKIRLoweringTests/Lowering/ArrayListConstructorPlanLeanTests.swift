@testable import CompilerCore
import Testing

@Suite
struct ArrayListConstructorPlanLeanTests {
    @Test
    func decidesSyntheticReceiverAndConstructorMode() {
        #expect(LeanArrayListConstructorPlanner.authoritativeDecision(
            argumentCount: 0,
            signatureParameterCount: 0,
            hasResolvedConstructor: false,
            signatureParameterIsCollection: false,
            firstArgumentIsCollection: false,
            secondArgumentIsCollection: false
        ) == .init(dropSyntheticReceiver: false, action: .empty))

        #expect(LeanArrayListConstructorPlanner.authoritativeDecision(
            argumentCount: 2,
            signatureParameterCount: 1,
            hasResolvedConstructor: true,
            signatureParameterIsCollection: true,
            firstArgumentIsCollection: false,
            secondArgumentIsCollection: true
        ) == .init(dropSyntheticReceiver: true, action: .collectionCopy))

        #expect(LeanArrayListConstructorPlanner.authoritativeDecision(
            argumentCount: 1,
            signatureParameterCount: 1,
            hasResolvedConstructor: true,
            signatureParameterIsCollection: false,
            firstArgumentIsCollection: false,
            secondArgumentIsCollection: false
        ) == .init(dropSyntheticReceiver: false, action: .initialCapacity))
    }
}
