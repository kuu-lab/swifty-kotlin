#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct DelegateReceiverProjectionTests {
    @Test
    func routesNominalBoundAndCapturedReceivers() {
        let nullabilities: [Nullability] = [.nonNull, .nullable, .platformType]
        for actualIsNominal in [false, true] {
            for declaredKind in LeanParser.DelegateReceiverKind.allCases {
                for actualNullability in nullabilities {
                    for declaredNullability in nullabilities {
                        let acceptsNullability = actualNullability != .nullable || declaredNullability != .nonNull
                        let expected: LeanParser.DelegateReceiverPlan = switch (actualIsNominal, declaredKind) {
                        case (true, .nominal): acceptsNullability ? .projectNominal : .reject
                        case (_, .typeParameter): acceptsNullability ? .checkUpperBounds : .reject
                        default: .checkSubtype
                        }
                        let plan = LeanParser.delegateReceiverProjectionPlan(
                            actualIsNominal: actualIsNominal,
                            declaredKind: declaredKind,
                            actualNullability: actualNullability,
                            declaredNullability: declaredNullability
                        )
                        #expect(plan == expected)
                    }
                }
            }
        }
    }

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
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let property = try #require(sema.symbols.lookup(fqName: ["projection", "answer"].map(ctx.interner.intern)))
        let provider = try #require(sema.symbols.lookup(fqName: ["projection", "Provider"].map(ctx.interner.intern)))
        let delegate = try #require(sema.symbols.lookup(fqName: ["projection", "Delegate"].map(ctx.interner.intern)))
        let provideDelegate = try #require(sema.symbols.delegateProvideDelegateSymbol(for: property))
        let getValue = try #require(sema.symbols.delegateGetValueSymbol(for: property))
        let setValue = try #require(sema.symbols.delegateSetValueSymbol(for: property))
        #expect(sema.symbols.parentSymbol(for: provideDelegate) == provider)
        #expect(sema.symbols.parentSymbol(for: getValue) == delegate)
        #expect(sema.symbols.parentSymbol(for: setValue) == delegate)
        #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
    }

    @Test
    func acceptsNullableReceiverForNullableConvention() throws {
        let ctx = try semaContext(from: """
            package projection

            class Delegate<V>(val value: V)
            fun nullableDelegate(): Delegate<String>? = null
            operator fun Delegate<String>?.getValue(host: Any?, property: Any?): String = this?.value ?: ""

            val answer: String by nullableDelegate()
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let property = try #require(sema.symbols.lookup(fqName: ["projection", "answer"].map(ctx.interner.intern)))
        let getter = try #require(sema.symbols.lookup(fqName: ["projection", "getValue"].map(ctx.interner.intern)))
        #expect(sema.symbols.delegateGetValueSymbol(for: property) == getter)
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
