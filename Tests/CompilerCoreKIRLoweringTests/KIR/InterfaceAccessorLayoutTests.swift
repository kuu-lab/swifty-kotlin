@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InterfaceAccessorLayoutTests {}

extension InterfaceAccessorLayoutTests {
    @Test
    func selectsAccessorsRequiredByDescendantInterfaces() throws {
        let ctx = try semaContext(from: """
        interface Readable {
            val immutable: Int
            val readOnly: Int
        }
        interface Writable {
            var readWrite: Int
        }
        open class Base {
            val immutable: Int = 1
            var readOnly: Int = 2
            var readWrite: Int = 3
            var unrelated: Int = 4
        }
        open class Middle : Base()
        class Leaf : Middle(), Readable, Writable
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let owner = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Base")]))

        for (name, getter, setter) in [
            ("immutable", true, false),
            ("readOnly", true, false),
            ("readWrite", true, true),
            ("unrelated", false, false),
        ] {
            let property = try #require(sema.symbols.lookup(fqName: ["Base", name].map(ctx.interner.intern)))
            let accessors = kirStoredPropertyInheritedInterfaceAccessors(
                propertySymbol: property,
                ownerSymbol: owner,
                sema: sema
            )
            #expect(accessors.getter == getter, "Getter for \(name)")
            #expect(accessors.setter == setter, "Setter for \(name)")
        }
    }
}

extension InterfaceAccessorLayoutTests {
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
