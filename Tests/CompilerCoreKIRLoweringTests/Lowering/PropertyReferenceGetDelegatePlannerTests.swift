import Testing

@testable import CompilerCore

@Suite
struct PropertyReferenceGetDelegatePlannerTests {
    @Test func plansReceiverAndStorageRoutes() throws {
        let unboundMember = try #require(LeanPropertyReferenceGetDelegatePlanner.decision(
            receiverArity: 1,
            hasParameterReceiver: true,
            hasCapturedReceiver: false,
            hasDelegateStorage: true,
            ownerKind: .classOwner,
            hasMemberStorageOffset: true,
            hasStorageName: true
        ))
        #expect(unboundMember == .init(receiverSource: .parameter, delegateSource: .memberField))

        let boundMember = try #require(LeanPropertyReferenceGetDelegatePlanner.decision(
            receiverArity: 0,
            hasParameterReceiver: false,
            hasCapturedReceiver: true,
            hasDelegateStorage: true,
            ownerKind: .classOwner,
            hasMemberStorageOffset: true,
            hasStorageName: true
        ))
        #expect(boundMember == .init(receiverSource: .capture, delegateSource: .memberField))

        let topLevel = try #require(LeanPropertyReferenceGetDelegatePlanner.decision(
            receiverArity: 0,
            hasParameterReceiver: false,
            hasCapturedReceiver: false,
            hasDelegateStorage: true,
            ownerKind: .other,
            hasMemberStorageOffset: false,
            hasStorageName: true
        ))
        #expect(topLevel == .init(receiverSource: .none, delegateSource: .globalStorage))

        let enumMember = try #require(LeanPropertyReferenceGetDelegatePlanner.decision(
            receiverArity: 1,
            hasParameterReceiver: true,
            hasCapturedReceiver: false,
            hasDelegateStorage: true,
            ownerKind: .enumClass,
            hasMemberStorageOffset: false,
            hasStorageName: true
        ))
        #expect(enumMember == .init(receiverSource: .parameter, delegateSource: .enumAccessor))

        let nonDelegate = try #require(LeanPropertyReferenceGetDelegatePlanner.decision(
            receiverArity: 0,
            hasParameterReceiver: false,
            hasCapturedReceiver: false,
            hasDelegateStorage: false,
            ownerKind: .other,
            hasMemberStorageOffset: false,
            hasStorageName: false
        ))
        #expect(nonDelegate == .init(receiverSource: .none, delegateSource: .null))
    }

    @Test func rejectsUnsupportedPlanInputs() {
        #expect(LeanPropertyReferenceGetDelegatePlanner.decision(
            receiverArity: 3,
            hasParameterReceiver: true,
            hasCapturedReceiver: false,
            hasDelegateStorage: true,
            ownerKind: .classOwner,
            hasMemberStorageOffset: true,
            hasStorageName: true
        ) == nil)
    }
}
