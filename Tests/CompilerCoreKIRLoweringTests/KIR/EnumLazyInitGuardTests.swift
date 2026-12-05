@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct EnumLazyInitGuardTests {
    private struct Fixture {
        let sema: SemaModule
        let symbols: SymbolTable
        let types: TypeSystem
        let interner: StringInterner
        let arena: KIRArena
        let enumSymbol: SymbolID
        let entrySymbol: SymbolID
        let companionSymbol: SymbolID
    }

    private func makeFixture(
        enumFlags: SymbolFlags = [],
        entryFlags: SymbolFlags = [],
        companionFlags: SymbolFlags = []
    ) -> Fixture {
        let (sema, symbols, types, interner) = makeSemaModule()
        let package = interner.intern("test")
        let enumName = interner.intern("E")
        let enumSymbol = symbols.define(
            kind: .enumClass, name: enumName, fqName: [package, enumName],
            declSite: nil, visibility: .public, flags: enumFlags
        )
        let entryName = interner.intern("A")
        let entrySymbol = symbols.define(
            kind: .field, name: entryName, fqName: [package, enumName, entryName],
            declSite: nil, visibility: .public, flags: entryFlags
        )
        let companionName = interner.intern("Companion")
        let companionSymbol = symbols.define(
            kind: .object, name: companionName, fqName: [package, enumName, companionName],
            declSite: nil, visibility: .public, flags: companionFlags
        )
        symbols.setParentSymbol(enumSymbol, for: entrySymbol)
        symbols.setParentSymbol(enumSymbol, for: companionSymbol)
        symbols.setCompanionObjectSymbol(companionSymbol, for: enumSymbol)
        return Fixture(
            sema: sema, symbols: symbols, types: types, interner: interner, arena: KIRArena(),
            enumSymbol: enumSymbol, entrySymbol: entrySymbol, companionSymbol: companionSymbol
        )
    }

    private func defineFunction(_ fixture: Fixture, name: InternedString, flags: SymbolFlags = []) -> SymbolID {
        fixture.symbols.define(
            kind: .function, name: name,
            fqName: [fixture.interner.intern("test"), name],
            declSite: nil, visibility: .public, flags: flags
        )
    }

    private func addLocalFunction(_ fixture: Fixture, symbol: SymbolID, name: InternedString) {
        _ = fixture.arena.appendDecl(.function(KIRFunction(
            symbol: symbol, name: name, params: [], returnType: fixture.types.unitType,
            body: [], isSuspend: false, isInline: false
        )))
    }

    private func emittedInstructions(_ fixture: Fixture, includeEntryMarker: Bool = true) -> [KIRInstruction] {
        var instructions: [KIRInstruction] = []
        emitEnumLazyInitGuard(
            enumSymbol: fixture.enumSymbol,
            entryFieldSymbols: includeEntryMarker ? [fixture.entrySymbol] : [],
            sema: fixture.sema,
            arena: fixture.arena,
            interner: fixture.interner,
            instructions: &instructions
        )
        return instructions
    }

    private func selectedCallSymbol(_ instructions: [KIRInstruction]) -> SymbolID? {
        guard let first = instructions.first,
              case let .call(symbol, _, _, _, _, _, _, _) = first
        else { return nil }
        return symbol
    }

    @Test
    func enumEnsureInitCarriesEntryBeforeCompanionInitialization() {
        let fixture = makeFixture()
        let ensureName = fixture.interner.intern("$enumEnsureInit$")
        let ensureInit = fixture.symbols.define(
            kind: .function, name: ensureName,
            fqName: fixture.symbols.symbol(fixture.enumSymbol)!.fqName + [ensureName],
            declSite: nil, visibility: .private
        )
        let localName = fixture.interner.intern("__companion_lazy_init_\(fixture.companionSymbol.rawValue)")
        let localInit = defineFunction(fixture, name: localName)
        addLocalFunction(fixture, symbol: localInit, name: localName)
        let importedName = fixture.interner.intern("importedCompanionInit")
        let importedInit = defineFunction(fixture, name: importedName, flags: [.importedLibrary])
        fixture.symbols.setObjectLazyInitializerSymbol(importedInit, for: fixture.companionSymbol)

        #expect(selectedCallSymbol(emittedInstructions(fixture)) == ensureInit)
    }

    @Test
    func storageFreeEnumUsesLocalCompanionInitializer() {
        let fixture = makeFixture()
        let localName = fixture.interner.intern("__companion_lazy_init_\(fixture.companionSymbol.rawValue)")
        let localInit = defineFunction(fixture, name: localName)
        addLocalFunction(fixture, symbol: localInit, name: localName)

        #expect(selectedCallSymbol(emittedInstructions(fixture)) == localInit)
    }

    @Test
    func sourceForwardEnumUsesEntryMarkerUntilItsInitializerIsLowered() throws {
        let fixture = makeFixture()
        let instructions = emittedInstructions(fixture)
        let first = try #require(instructions.first)
        guard case let .constValue(_, value) = first,
              case let .symbolRef(symbol) = value
        else {
            Issue.record("Expected a forward-reference entry marker")
            return
        }
        #expect(symbol == fixture.entrySymbol)
    }

    @Test
    func klibEnumUsesImportedCompanionInitializer() {
        let fixture = makeFixture(enumFlags: [.importedLibrary], entryFlags: [.importedLibrary], companionFlags: [.importedLibrary])
        let importedName = fixture.interner.intern("importedCompanionInit")
        let importedInit = defineFunction(fixture, name: importedName, flags: [.importedLibrary])
        fixture.symbols.setObjectLazyInitializerSymbol(importedInit, for: fixture.companionSymbol)

        #expect(selectedCallSymbol(emittedInstructions(fixture)) == importedInit)
    }

    @Test
    func missingInitializersAndEntriesEmitNoGuard() {
        let fixture = makeFixture()

        #expect(emittedInstructions(fixture, includeEntryMarker: false).isEmpty)
    }
}
