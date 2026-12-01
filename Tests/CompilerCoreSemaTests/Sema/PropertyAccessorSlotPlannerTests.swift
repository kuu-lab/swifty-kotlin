#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct PropertyAccessorSlotPlannerTests {
    @Test
    func leanPlannerPreservesInheritedSlotsAndAllocatesFreshSlots() throws {
        let plan = try #require(LeanPropertyAccessorSlotPlanner.plan(
            properties: [
                .init(mutable: true, inheritedGetterSlot: 0, inheritedSetterSlot: 1),
                .init(mutable: true, inheritedGetterSlot: nil, inheritedSetterSlot: nil),
                .init(mutable: false, inheritedGetterSlot: nil, inheritedSetterSlot: nil),
            ],
            startSlot: 2
        ))

        #expect(plan.assignments == [
            .init(getterSlot: 0, setterSlot: 1),
            .init(getterSlot: 2, setterSlot: 3),
            .init(getterSlot: 4, setterSlot: nil),
        ])
        #expect(plan.nextSlot == 5)
    }

    @Test
    func layoutSynthesisUsesLeanAccessorSlotPlan() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let baseName = interner.intern("Base")
        let derivedName = interner.intern("Derived")
        let valueName = interner.intern("value")
        let freshName = interner.intern("fresh")

        let base = symbols.define(
            kind: .class,
            name: baseName,
            fqName: [baseName],
            declSite: nil,
            visibility: .public
        )
        let baseValue = symbols.define(
            kind: .property,
            name: valueName,
            fqName: [baseName, valueName],
            declSite: nil,
            visibility: .public,
            flags: [.openType, .mutable]
        )
        symbols.setParentSymbol(base, for: baseValue)

        let derived = symbols.define(
            kind: .class,
            name: derivedName,
            fqName: [derivedName],
            declSite: nil,
            visibility: .public
        )
        let derivedValue = symbols.define(
            kind: .property,
            name: valueName,
            fqName: [derivedName, valueName],
            declSite: nil,
            visibility: .public,
            flags: [.overrideMember, .mutable]
        )
        symbols.setParentSymbol(derived, for: derivedValue)
        let fresh = symbols.define(
            kind: .property,
            name: freshName,
            fqName: [derivedName, freshName],
            declSite: nil,
            visibility: .public,
            flags: [.openType, .mutable]
        )
        symbols.setParentSymbol(derived, for: fresh)
        symbols.setDirectSupertypes([base], for: derived)

        let baseGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: baseValue)
        let baseSetter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: baseValue)
        let derivedGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: derivedValue)
        let derivedSetter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: derivedValue)
        let freshGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: fresh)
        let freshSetter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: fresh)
        var slots: [SymbolID: Int] = [:]
        var nextSlot = 2

        let usedLeanPlan = DataFlowSemaPhase.assignPropertyAccessorVtableSlots(
            for: try #require(symbols.symbol(derived)),
            symbols: symbols,
            inheritedVtable: [baseGetter: 0, baseSetter: 1],
            vtableSlots: &slots,
            nextVtableSlot: &nextSlot
        )

        #expect(usedLeanPlan)
        #expect(slots[derivedGetter] == 0)
        #expect(slots[derivedSetter] == 1)
        #expect(slots[freshGetter] == 2)
        #expect(slots[freshSetter] == 3)
        #expect(nextSlot == 4)
    }
}
#endif
