@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InterfacePropertyLayoutLeanMigrationTests {
    @Test
    func bundledCollectionPropertiesMatchRuntimeSlots() throws {
        let ctx = try semaContext(from: "fun main() {}")
        let sema = try #require(ctx.sema)

        for (owner, expectedNames, expectedSlots) in [
            ("Collection", ["size"], [4]),
            ("Map", ["entries", "keys", "size", "values"], [4, 5, 6, 7]),
        ] {
            let name = ["kotlin", "collections", owner].map(ctx.interner.intern)
            let symbol = try #require(sema.symbols.lookup(fqName: name))
            let slots = kirInterfacePropertyLayout(interfaceSymbol: symbol, sema: sema, interner: ctx.interner)
            #expect(slots.getters.map { ctx.interner.resolve($0.propertyName) } == expectedNames)
            #expect(slots.getters.map(\.slot) == expectedSlots)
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
