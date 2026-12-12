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
            argumentCount: 1,
            signatureParameterCount: 0,
            hasResolvedConstructor: true,
            signatureParameterIsCollection: false,
            firstArgumentIsCollection: false,
            secondArgumentIsCollection: false
        ) == .init(dropSyntheticReceiver: true, action: .empty))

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
            signatureParameterCount: 0,
            hasResolvedConstructor: false,
            signatureParameterIsCollection: false,
            firstArgumentIsCollection: true,
            secondArgumentIsCollection: false
        ) == .init(dropSyntheticReceiver: false, action: .collectionCopy))

        #expect(LeanArrayListConstructorPlanner.authoritativeDecision(
            argumentCount: 2,
            signatureParameterCount: 1,
            hasResolvedConstructor: true,
            signatureParameterIsCollection: false,
            firstArgumentIsCollection: false,
            secondArgumentIsCollection: false
        ) == .init(dropSyntheticReceiver: true, action: .initialCapacity))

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
