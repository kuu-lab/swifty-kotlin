@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InterfacePropertyLayoutLeanMigrationTests {
    @Test
    func collectionPropertiesMatchRuntimeSlots() throws {
        let (sema, symbols, _, interner) = makeSemaModule()
        for (owner, members, expectedNames, expectedSlots) in [
            ("Collection", [], ["size"], [4]),
            ("Map", ["values", "entries", "keys"], ["entries", "keys", "size", "values"], [4, 5, 6, 7]),
        ] {
            let name = ["kotlin", "collections", owner].map(interner.intern)
            let symbol = symbols.define(
                kind: .interface, name: interner.intern(owner), fqName: name,
                declSite: nil, visibility: .public
            )
            symbols.setNominalLayout(
                NominalLayout(
                    objectHeaderWords: 0, instanceFieldCount: 0, instanceSizeWords: 0,
                    vtableSlots: [:], itableSlots: [:], vtableSize: 4, superClass: nil
                ),
                for: symbol
            )
            for member in members {
                let propertyName = interner.intern(member)
                let property = symbols.define(
                    kind: .property, name: propertyName, fqName: name + [propertyName],
                    declSite: nil, visibility: .public, flags: [.synthetic]
                )
                symbols.setParentSymbol(symbol, for: property)
                symbols.setExternalLinkName("kk_map_\(member)", for: property)
            }

            let slots = kirInterfacePropertyLayout(interfaceSymbol: symbol, sema: sema, interner: interner)
            #expect(slots.getters.map { interner.resolve($0.propertyName) } == expectedNames)
            #expect(slots.getters.map(\.slot) == expectedSlots)
            let size = try #require(slots.getters.first { interner.resolve($0.propertyName) == "size" })
            #expect(size.propertySymbol == nil)
            #expect(slots.setters.isEmpty)
        }
    }

    @Test
    func canonicallyEquivalentNamesUseSymbolOrderForGetterAndSetterSlots() throws {
        let decomposed = "e\u{0301}"
        let composed = "\u{00E9}"
        let ctx = try semaContext(
            from: """
                interface UnicodeProperties {
                    fun first(): Int
                    var `\(decomposed)`: Int
                    var `\(composed)`: Int
                    val ascii: Int
                }
                """,
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        let name = [ctx.interner.intern("UnicodeProperties")]
        let symbol = try #require(sema.symbols.lookup(fqName: name))
        let properties = try ["ascii", decomposed, composed].map { spelling in
            let propertyName = name + [ctx.interner.intern(spelling)]
            return try #require(sema.symbols.lookup(fqName: propertyName))
        }
        #expect(properties[1] != properties[2])
        let unicodeProperties = properties.suffix(2).sorted { $0.rawValue < $1.rawValue }
        let getterProperties = ([properties[0]] + unicodeProperties).map(Optional.some)

        let slots = kirInterfacePropertyLayout(interfaceSymbol: symbol, sema: sema, interner: ctx.interner)
        #expect(slots.getters.map(\.propertySymbol) == getterProperties)
        #expect(slots.getters.map(\.slot) == [1, 2, 3])
        #expect(slots.setters.map(\.propertySymbol) == unicodeProperties)
        #expect(slots.setters.map(\.slot) == [4, 5])
    }
}
