@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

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

    @Test
    func factoryResultsUsePropertyContext() throws {
        let ctx = try semaContext(from: """
        package probe

        class Delegate<E, R> {
            operator fun getValue(receiver: E, property: Any?): R = "OK" as R
        }

        private fun <E, R> factory(): Delegate<E, R> = Delegate()

        object Host {
            val Long.answer: String by factory()
        }

        class ReceiverHost {
            fun <E, R> factory(): Delegate<E, R> = Delegate()
            val Long.answer: String by factory()
        }

        fun <E, R> String.receiverFactory(): Delegate<E, R> = Delegate()

        object ExplicitHost {
            val Long.answer: String by "".receiverFactory()
        }

        object ConstructorHost {
            val Long.answer: String by Delegate()
        }
        """, includeStdlib: false)

        let sema = try #require(ctx.sema)
        let delegate = try #require(sema.symbols.lookup(fqName: ["probe", "Delegate"].map(ctx.interner.intern)))
        for host in ["Host", "ReceiverHost", "ExplicitHost", "ConstructorHost"] {
            let property = try #require(sema.symbols.lookup(fqName: ["probe", host, "answer"].map(ctx.interner.intern)))
            let delegateTypeSymbol = SymbolID(rawValue: -(property.rawValue + 50000))
            let delegateType = try #require(sema.symbols.propertyType(for: delegateTypeSymbol))
            guard case let .classType(type) = sema.types.kind(of: delegateType) else {
                Issue.record("Expected a class type for the delegate in \(host)")
                continue
            }
            #expect(type.classSymbol == delegate)
            #expect(type.args == [.invariant(sema.types.longType), .invariant(sema.types.stringType)])
        }
    }
}
