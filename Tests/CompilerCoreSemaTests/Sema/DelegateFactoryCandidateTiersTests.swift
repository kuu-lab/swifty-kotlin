@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct DelegateFactoryCandidateTiersTests {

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
