@testable import CompilerCore
import Testing

@Suite
struct NativePlatformOwnershipTests {
    @Test
    func nativePlatformFallbackDoesNotClaimBundledNominalWithoutOldMarker() throws {
        let interner = StringInterner()
        let platform = ["kotlin", "native", "Platform"].map(interner.intern)
        let marker = BundledMemberKey(ownerFQName: platform, name: interner.intern("canAccessUnaligned"), arity: 0)
        let cases: [(BundledDeclarationIndex, Bool)] = [
            (.init(nominalFQNames: [platform]), false),
            (.init(keys: [marker]), false),
            (.empty, true),
        ]

        for (index, expectsFallback) in cases {
            let symbols = SymbolTable()
            let types = TypeSystem()
            types.symbolTable = symbols
            DataFlowSemaPhase().registerSyntheticNativePlatformStubs(
                symbols: symbols, types: types, interner: interner, bundledIndex: index
            )
            let object = symbols.lookup(fqName: platform)
            #expect((object != nil) == expectsFallback)
            let processors = symbols.lookup(
                fqName: platform + [interner.intern("getAvailableProcessors")]
            )
            #expect((processors != nil) == expectsFallback)
            if expectsFallback {
                let callable = try #require(processors)
                #expect(symbols.parentSymbol(for: callable) == object)
                #expect(symbols.functionSignature(for: callable)?.parameterTypes.isEmpty == true)
                #expect(symbols.functionSignature(for: callable)?.returnType == types.intType)
                #expect(symbols.externalLinkName(for: callable) == "kk_platform_getAvailableProcessors")
            }
        }
    }
}
