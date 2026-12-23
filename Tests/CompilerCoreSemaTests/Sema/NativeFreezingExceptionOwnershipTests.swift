@testable import CompilerCore
import Testing

@Suite
struct NativeFreezingExceptionOwnershipTests {
    @Test(arguments: [false, true])
    func freezingExceptionUsesBundledDeclarationOrSyntheticFallback(hasBundledDeclaration: Bool) throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let phase = DataFlowSemaPhase()
        let packagePath = ["kotlin", "native", "concurrent"]
        let packageFQName = packagePath.map(interner.intern)
        let fqName = packageFQName + [interner.intern("FreezingException")]
        let previous = BundledSyntheticStubRegistration.bundledIndex
        BundledSyntheticStubRegistration.bundledIndex = hasBundledDeclaration
            ? BundledDeclarationIndex(nominalFQNames: [fqName])
            : .empty
        defer { BundledSyntheticStubRegistration.bundledIndex = previous }

        phase.registerNativeConcurrentFreezingException(
            packageFQName: packageFQName, pkgSymbol: nil,
            symbols: symbols, types: types, interner: interner
        )

        let declarations = symbols.lookupAll(fqName: fqName)
        if hasBundledDeclaration {
            #expect(declarations.isEmpty)
        } else {
            #expect(declarations.count == 1)
            let fallback = try #require(declarations.first.flatMap(symbols.symbol))
            #expect(fallback.kind == .class)
            #expect(fallback.flags.contains(.synthetic))
            let supertype = try #require(symbols.directSupertypes(for: fallback.id).first.flatMap(symbols.symbol))
            #expect(supertype.fqName == ["kotlin", "RuntimeException"].map(interner.intern))
        }
    }
}
