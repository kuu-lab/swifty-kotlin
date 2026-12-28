@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct DelegateConstraintRefinementTests {
    @Test func propagatesThroughUpperBoundChainFromGetterResult() throws {
        let ctx = try semaContext(from: """
        class ChainDelegate<A, B, C> {
            operator fun getValue(receiver: Any?, property: Any?): A = null as A
        }

        fun <A : B, B : C, C> chainFactory(): ChainDelegate<A, B, C> = ChainDelegate()
        val chained: String by chainFactory()
        """, includeStdlib: false)

        try expectInferredStringArguments(for: "chained", delegate: "ChainDelegate", count: 3, in: ctx)
    }

    @Test func propagatesFromSupertypeWhenOnlyReceiverIsKnown() throws {
        let ctx = try semaContext(from: """
        class ReceiverDelegate<A, B> {
            operator fun getValue(receiver: B, property: Any?): String = "OK"
        }

        fun <A : B, B> receiverFactory(): ReceiverDelegate<A, B> = ReceiverDelegate()
        val String.receiverBound: String by receiverFactory()
        """, includeStdlib: false)

        try expectInferredStringArguments(for: "receiverBound", delegate: "ReceiverDelegate", count: 2, in: ctx)
    }

    @Test func leavesUnanchoredVarianceCycleUnresolved() throws {
        let ctx = try semaContext(
            from: """
            class VarianceDelegate<out O, in I, V>

            fun <A, V> varianceFactory(): VarianceDelegate<A, A, V> = VarianceDelegate()
            operator fun <B, V> VarianceDelegate<B, B, V>.getValue(receiver: Any?, property: Any?): V =
                null as V

            val cyclic: String by varianceFactory()
            """,
            expecting: [.error("KSWIFTK-SEMA-INFER")],
            includeStdlib: false
        )

        let range = try #require(ctx.errorDiagnostics.first?.primaryRange)
        #expect(String(ctx.sourceManager.slice(range)) == "varianceFactory()")
    }

    private func expectInferredStringArguments(
        for propertyName: String,
        delegate delegateName: String,
        count: Int,
        in ctx: CompilationContext
    ) throws {
        let sema = try #require(ctx.sema)
        let property = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(propertyName)]))
        let delegate = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(delegateName)]))
        let delegateType = try #require(sema.symbols.propertyType(for: SymbolID(rawValue: -(property.rawValue + 50000))))
        guard case let .classType(type) = sema.types.kind(of: delegateType) else {
            Issue.record("Expected an inferred delegate class for \(propertyName).")
            return
        }

        #expect(type.classSymbol == delegate)
        #expect(type.args == Array(repeating: .invariant(sema.types.stringType), count: count))
    }
}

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

        fun <E, R> omittedFactory(unused: Int = 0, vararg rest: Int): Delegate<E, R> = Delegate()
        object DefaultVarargHost {
            val Long.answer: String by omittedFactory()
        }
        """, includeStdlib: false)

        let sema = try #require(ctx.sema)
        let delegate = try #require(sema.symbols.lookup(fqName: ["probe", "Delegate"].map(ctx.interner.intern)))
        for host in ["Host", "ReceiverHost", "ExplicitHost", "ConstructorHost", "DefaultVarargHost"] {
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

#if canImport(Testing)
@Suite
struct DelegateReceiverProjectionTests {

    @Test
    func projectsInheritedGenericProviderAndAccessors() throws {
        let ctx = try semaContext(from: """
            package projection

            open class Delegate<H, V>(var value: V) {
                operator fun getValue(host: H, property: Any?): V = value
                operator fun setValue(host: H, property: Any?, value: V) { this.value = value }
            }
            class Derived<V, H>(value: V) : Delegate<H, V>(value)

            open class Provider<V, H>(val delegate: Derived<V, H>) {
                operator fun provideDelegate(host: Any?, property: Any?): Derived<V, H> = delegate
            }
            class Source<H, V>(value: V) : Provider<V, H>(Derived<V, H>(value))
            fun <H, V> source(value: V): Source<H, V> = Source(value)

            var String.answer: Int by source(42)
            var Long.second: Int by source(43)
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let provider = try #require(sema.symbols.lookup(fqName: ["projection", "Provider"].map(ctx.interner.intern)))
        let delegate = try #require(sema.symbols.lookup(fqName: ["projection", "Delegate"].map(ctx.interner.intern)))
        for name in ["answer", "second"] {
            let property = try #require(sema.symbols.lookup(fqName: ["projection", name].map(ctx.interner.intern)))
            let provideDelegate = try #require(sema.symbols.delegateProvideDelegateSymbol(for: property))
            let getValue = try #require(sema.symbols.delegateGetValueSymbol(for: property))
            let setValue = try #require(sema.symbols.delegateSetValueSymbol(for: property))
            #expect(sema.symbols.parentSymbol(for: provideDelegate) == provider)
            #expect(sema.symbols.parentSymbol(for: getValue) == delegate)
            #expect(sema.symbols.parentSymbol(for: setValue) == delegate)
            #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
            #expect(provideDelegate == sema.symbols.lookup(
                fqName: ["projection", "Provider", "provideDelegate"].map(ctx.interner.intern)
            ))
            #expect(getValue == sema.symbols.lookup(
                fqName: ["projection", "Delegate", "getValue"].map(ctx.interner.intern)
            ))
            #expect(setValue == sema.symbols.lookup(
                fqName: ["projection", "Delegate", "setValue"].map(ctx.interner.intern)
            ))
        }
    }

    @Test
    func acceptsNullableReceiverForNullableConvention() throws {
        let ctx = try semaContext(from: """
            package projection

            class Delegate<V>(val value: V)
            fun nullableDelegate(): Delegate<String>? = null
            operator fun Delegate<String>?.getValue(host: Any?, property: Any?): String = this?.value ?: ""

            val answer: String by nullableDelegate()
            val inferred by nullableDelegate()
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let getter = try #require(sema.symbols.lookup(fqName: ["projection", "getValue"].map(ctx.interner.intern)))
        for name in ["answer", "inferred"] {
            let property = try #require(sema.symbols.lookup(fqName: ["projection", name].map(ctx.interner.intern)))
            #expect(sema.symbols.delegateGetValueSymbol(for: property) == getter)
            #expect(sema.symbols.propertyType(for: property) == sema.types.stringType)
        }
    }

    @Test
    func rejectsNullableAndUnrelatedConventionReceivers() throws {
        _ = try semaContext(from: """
            class Delegate<V>(val value: V)
            class Unrelated<V>(val value: V)
            operator fun Delegate<String>.getValue(host: Any?, property: Any?): String = value

            fun nullableDelegate(): Delegate<String>? = null
            fun unrelatedDelegate(): Unrelated<String> = Unrelated("value")
            val nullable: String by nullableDelegate()
            val unrelated: String by unrelatedDelegate()
            """, expecting: [.error("KSWIFTK-SEMA-0103", count: 2)], includeStdlib: false)
    }
}
#endif

#if canImport(Testing)
@Suite
struct PropertyDelegateThisRefSelectionTests {

    @Test
    func minimalNoStdlibDelegatedPropertyAcceptsMatchingThisRef() throws {
        let ctx = try semaContext(from: """
        class ActualDelegate {
            operator fun getValue(thisRef: Host, property: Any?): Int = 1
        }
        class Provider {
            operator fun provideDelegate(thisRef: Host, property: Any?): ActualDelegate = ActualDelegate()
        }
        class Host {
            val member: Int by Provider()
        }
        class TopDelegate {
            operator fun getValue(thisRef: Any?, property: Any?): Int = 2
        }
        val topLevel: Int by TopDelegate()
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let member = try #require(sema.symbols.lookup(fqName: ["Host", "member"].map(ctx.interner.intern)))
        let topLevel = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("topLevel")]))
        #expect(sema.symbols.delegateProvideDelegateSymbol(for: member) != nil)
        #expect(sema.symbols.delegateGetValueSymbol(for: member) != nil)
        #expect(sema.symbols.delegateGetValueSymbol(for: topLevel) != nil)
    }

    @Test
    func minimalNoStdlibDelegatedPropertyRejectsIncompatibleThisRef() throws {
        _ = try semaContext(from: """
        class Delegate {
            operator fun getValue(thisRef: String, property: Any?): Int = 1
        }
        val topLevel: Int by Delegate()
        """, expecting: [.error("KSWIFTK-SEMA-0103", count: 1)], includeStdlib: false)
    }

    @Test
    func localDelegatedPropertyInsideClassKeepsNullableAnyThisRef() throws {
        _ = try semaContext(from: """
        class Delegate {
            operator fun getValue(thisRef: Host, property: Any?): Int = 1
        }
        class Host {
            fun use() {
                val local: Int by Delegate()
            }
        }
        """, expecting: [.error("KSWIFTK-SEMA-0103", count: 1)], includeStdlib: false)
    }

    @Test
    func memberDelegatedPropertyAcceptsOwnerTypeAsThisRef() throws {
        let ctx = try semaContext(from: """
        class Delegate {
            operator fun getValue(thisRef: Host, property: Any?): Int = 1
        }
        class Host {
            val member: Int by Delegate()
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let host = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Host")]))
        let memberName = ctx.interner.intern("member")
        let property = try #require(sema.symbols.children(of: host).first {
            sema.symbols.symbol($0)?.name == memberName
        })
        #expect(sema.symbols.delegateGetValueSymbol(for: property) != nil)
    }

    @Test
    func memberDelegatedPropertyRejectsThisRefOutsideOwnerType() throws {
        _ = try semaContext(from: """
        class Other
        class Delegate {
            operator fun getValue(thisRef: Other, property: Any?): Int = 1
        }
        class Host {
            val member: Int by Delegate()
        }
        """, expecting: [.error("KSWIFTK-SEMA-0103", count: 1)], includeStdlib: false)
    }

    @Test
    func extensionDelegatedPropertyUsesExtensionReceiverAsThisRef() throws {
        let ctx = try semaContext(from: """
        class Delegate {
            operator fun getValue(thisRef: String, property: Any?): Int = 1
        }
        val String.extensionMember: Int by Delegate()
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let property = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("extensionMember")]))
        #expect(sema.symbols.delegateGetValueSymbol(for: property) != nil)
    }
}
#endif
