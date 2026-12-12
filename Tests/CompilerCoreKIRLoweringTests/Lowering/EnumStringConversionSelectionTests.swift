@testable import CompilerCore
import Testing

struct EnumStringConversionSelectionTests {
    @Test
    func overridesSelectTheFirstAvailableTarget() throws {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let toString = interner.intern("toString")
        let className = interner.intern("Example")
        let classID = symbols.define(
            kind: .enumClass, name: className, fqName: [className], declSite: nil, visibility: .public
        )
        let classSymbol = try #require(symbols.symbol(classID))
        let baseID = symbols.define(
            kind: .function, name: toString,
            fqName: [interner.intern("kotlin"), interner.intern("Enum"), toString],
            declSite: nil, visibility: .public
        )
        let baseMember = try #require(symbols.symbol(baseID))

        func select() -> SymbolID? {
            enumToStringOverrideHelper(for: classSymbol, symbols: symbols, interner: interner)?.symbol
        }

        func addDispatchHelper(for member: SemanticSymbol) -> SymbolID {
            let name = NameMangler.enumEntryDispatchHelperName(for: member, interner: interner)
            return symbols.define(
                kind: .function, name: name, fqName: [className, name],
                declSite: nil, visibility: .public, flags: .synthetic
            )
        }

        #expect(select() == nil)
        let baseDispatch = addDispatchHelper(for: baseMember)
        #expect(select() == baseDispatch)

        let directOverride = symbols.define(
            kind: .function, name: toString, fqName: [className, toString],
            declSite: nil, visibility: .public
        )
        symbols.setParentSymbol(classID, for: directOverride)
        #expect(select() == directOverride)

        let classDispatch = addDispatchHelper(for: try #require(symbols.symbol(directOverride)))
        #expect(select() == classDispatch)
    }
}
