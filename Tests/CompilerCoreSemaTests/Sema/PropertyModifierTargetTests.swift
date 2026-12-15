#if canImport(Testing)
@testable import CompilerCore
import Testing

struct PropertyModifierTargetTests {
    private func target(
        local: Bool = false,
        delegated: Bool = false,
        abstract: Bool = false,
        expectModifier: Bool = false,
        inInterface: Bool = false,
        mutable: Bool = false,
        initialized: Bool = false,
        explicit: Bool = false,
        typed: Bool = true,
        body: Bool = true,
        readsField: Bool? = nil
    ) -> LeanBindings.Runtime.PropertyModifierTarget.Target {
        let input = PropertyModifierTargetInput(
            isLocal: local,
            hasDelegate: delegated,
            isAbstract: abstract,
            isExpect: expectModifier,
            inInterface: inInterface,
            isMutable: mutable,
            hasInitializer: initialized,
            hasExplicitField: explicit,
            hasType: typed,
            getterHasBody: body,
            getterUsesField: readsField
        )
        let binding = PropertyModifierTargetScalar(resolve: LeanParser.resolveFeatureSymbol)
        return requireLeanResult(binding?.call(input)).target
    }

    @Test func siteAndDelegationTakePrecedenceOverStorage() {
        #expect(target(local: true, delegated: true) == .localVariable)
        #expect(target(delegated: true, inInterface: true) == .delegated)
        #expect(target(abstract: true, initialized: true) == .fieldless)
        #expect(target(expectModifier: true, explicit: true) == .fieldless)
        #expect(target(inInterface: true, mutable: true) == .fieldless)
    }

    @Test func knownStorageSkipsGetterInspection() {
        #expect(target(mutable: true) == .backed)
        #expect(target(initialized: true) == .backed)
        #expect(target(explicit: true) == .backed)
        #expect(target(body: false) == .backed)
        #expect(target(typed: false) == .fieldless)
    }

    @Test func onlyUnresolvedTypedGettersNeedInspection() {
        #expect(target() == .inspectGetter)
        #expect(target(readsField: true) == .backed)
        #expect(target(readsField: false) == .fieldless)
    }
}
#endif
