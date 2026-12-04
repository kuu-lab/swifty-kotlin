@testable import CompilerCore
import Testing

@Suite
struct DelegateFactoryCandidateTiersTests {
    @Test
    func unqualifiedCallsKeepTheFirstVisibleOccurrenceInLookupOrder() {
        let local = SymbolID(rawValue: .min)
        let receiver = SymbolID(rawValue: 4)
        let firstImplicit = SymbolID(rawValue: 3)
        let secondImplicit = SymbolID(rawValue: 2)
        let scope = SymbolID(rawValue: 1)
        let constructor = SymbolID(rawValue: 0)
        let overload = SymbolID(rawValue: .max)

        let tiers = LeanParser.delegateFactoryCandidateTiers(
            hasExplicitReceiver: false,
            local: [local],
            receiver: [receiver, overload, local, receiver],
            implicitReceivers: [[receiver], [firstImplicit, local], [], [secondImplicit, firstImplicit]],
            scope: [secondImplicit, scope],
            constructors: [constructor, scope]
        )
        #expect(tiers == [[local], [receiver, overload], [firstImplicit], [secondImplicit], [scope], [constructor]])
    }

    @Test
    func explicitReceiverUsesOnlyScopeAndHasItsOwnDuplicateTracking() {
        let factory = SymbolID(rawValue: 2)
        let other = SymbolID(rawValue: 1)

        let tiers = LeanParser.delegateFactoryCandidateTiers(
            hasExplicitReceiver: true,
            local: [factory, other],
            receiver: [factory],
            implicitReceivers: [[other]],
            scope: [factory, other, factory],
            constructors: [other]
        )
        #expect(tiers == [[factory, other]])
    }

    @Test
    func emptyLookupsProduceNoTiers() {
        let tiers = LeanParser.delegateFactoryCandidateTiers(
            hasExplicitReceiver: false,
            local: [],
            receiver: [],
            implicitReceivers: [[], []],
            scope: [],
            constructors: []
        )
        #expect(tiers == [])
    }
}
