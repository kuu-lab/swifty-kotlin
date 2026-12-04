#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct ErasedBridgeChecksLeanMigrationTests {
    private func typeParameter(
        _ name: String,
        sema: SemaModule,
        interner: StringInterner,
        nullable: Bool = false
    ) -> (symbol: SymbolID, type: TypeID) {
        let interned = interner.intern(name)
        let symbol = sema.symbols.define(
            kind: .typeParameter,
            name: interned,
            fqName: [interned],
            declSite: nil,
            visibility: .private
        )
        let type = sema.types.make(.typeParam(TypeParamType(
            symbol: symbol,
            nullability: nullable ? .nullable : .nonNull
        )))
        return (symbol, type)
    }

    @Test
    func nonNullTerminalRejectsNullAndBecomesCheckType() {
        let (sema, _, types, interner) = makeSemaModule()
        let t = typeParameter("T", sema: sema, interner: interner)
        sema.symbols.setTypeParameterUpperBounds([types.stringType], for: t.symbol)

        #expect(!kirErasedDispatchImplementationAcceptsNull(t.type, sema: sema))
        #expect(kirErasedDispatchBarrierCheckType(implementationParamType: t.type, sema: sema) == types.stringType)
    }

    @Test
    func nullableTerminalAcceptsNullAndHasNoCheckType() {
        let (sema, _, types, interner) = makeSemaModule()
        let t = typeParameter("T", sema: sema, interner: interner)
        sema.symbols.setTypeParameterUpperBounds([types.nullableAnyType], for: t.symbol)

        #expect(kirErasedDispatchImplementationAcceptsNull(t.type, sema: sema))
        #expect(kirErasedDispatchBarrierCheckType(implementationParamType: t.type, sema: sema) == nil)
    }

    @Test
    func nullableIntermediateOnlyStopsNullabilitySearch() {
        let (sema, _, types, interner) = makeSemaModule()
        let t = typeParameter("T", sema: sema, interner: interner)
        let u = typeParameter("U", sema: sema, interner: interner, nullable: true)
        sema.symbols.setTypeParameterUpperBounds([u.type], for: t.symbol)
        sema.symbols.setTypeParameterUpperBounds([types.stringType], for: u.symbol)

        #expect(kirErasedDispatchImplementationAcceptsNull(t.type, sema: sema))
        #expect(kirErasedDispatchBarrierCheckType(implementationParamType: t.type, sema: sema) == types.stringType)
    }

    @Test
    func selfReferenceUsesMissingBoundDefaults() {
        let (sema, _, _, interner) = makeSemaModule()
        let t = typeParameter("T", sema: sema, interner: interner)
        sema.symbols.setTypeParameterUpperBounds([t.type], for: t.symbol)

        #expect(kirErasedDispatchImplementationAcceptsNull(t.type, sema: sema))
        #expect(kirErasedDispatchBarrierCheckType(implementationParamType: t.type, sema: sema) == nil)
    }

    @Test
    func castTargetUsesPrimitiveNullabilityThroughChainedBounds() {
        let (sema, _, types, interner) = makeSemaModule()
        let dispatch = typeParameter("Dispatch", sema: sema, interner: interner)
        let outer = typeParameter("Outer", sema: sema, interner: interner)
        let inner = typeParameter("Inner", sema: sema, interner: interner, nullable: true)
        sema.symbols.setTypeParameterUpperBounds([inner.type], for: outer.symbol)
        sema.symbols.setTypeParameterUpperBounds([types.intType], for: inner.symbol)

        let cast = kirErasedDispatchArgumentCastTarget(
            implementationType: outer.type, dispatchType: dispatch.type, sema: sema
        )
        #expect(cast == types.makeNullable(types.intType))

        let definitelyNonNull = types.definitelyNonNullForm(of: outer.type)
        let nonNullCast = kirErasedDispatchArgumentCastTarget(
            implementationType: definitelyNonNull, dispatchType: dispatch.type, sema: sema
        )
        #expect(nonNullCast == types.intType)
    }

    @Test
    func castTargetUsesErasedDispatchSubtypeAndKeepsReferencesNullable() {
        let (sema, _, types, interner) = makeSemaModule()
        let dispatch = typeParameter("Dispatch", sema: sema, interner: interner)
        sema.symbols.setTypeParameterUpperBounds([types.stringType], for: dispatch.symbol)

        #expect(kirErasedDispatchArgumentCastTarget(
            implementationType: types.stringType, dispatchType: dispatch.type, sema: sema
        ) == nil)

        sema.symbols.setTypeParameterUpperBounds([dispatch.type], for: dispatch.symbol)
        #expect(kirErasedDispatchArgumentCastTarget(
            implementationType: types.stringType, dispatchType: dispatch.type, sema: sema
        ) == types.makeNullable(types.stringType))
        #expect(kirErasedDispatchArgumentCastTarget(
            implementationType: dispatch.type, dispatchType: dispatch.type, sema: sema
        ) == nil)
    }

    @Test
    func castTargetAllowsConcreteDispatchOnlyWhenRequested() {
        let (sema, _, types, _) = makeSemaModule()
        #expect(kirErasedDispatchArgumentCastTarget(
            implementationType: types.stringType, dispatchType: types.nullableAnyType, sema: sema
        ) == nil)
        #expect(kirErasedDispatchArgumentCastTarget(
            implementationType: types.stringType,
            dispatchType: types.nullableAnyType,
            sema: sema,
            allowNonTypeParameterDispatchType: true
        ) == types.makeNullable(types.stringType))
    }
}
#endif
