@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite
struct EnumBasePropertySourceTests {
    enum StdlibMode: CaseIterable {
        case none
        case source
        case artifact
    }

    @Test(arguments: ["name", "ordinal"])
    func registersOnlyTheUnindexedBootstrapProperty(indexedName: String) {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let owner = ["kotlin", "Enum"].map(interner.intern)
        let oldIndex = BundledSyntheticStubRegistration.bundledIndex
        defer { BundledSyntheticStubRegistration.bundledIndex = oldIndex }
        BundledSyntheticStubRegistration.bundledIndex = BundledDeclarationIndex(
            keys: [BundledMemberKey(ownerFQName: owner, name: interner.intern(indexedName), arity: 0)]
        )
        DataFlowSemaPhase().registerSyntheticEnumStubs(symbols: symbols, types: types, interner: interner)

        let fallbackName = indexedName == "name" ? "ordinal" : "name"
        #expect(symbols.lookupAll(fqName: owner + [interner.intern(indexedName)]).isEmpty)
        let fallbackSymbols = symbols.lookupAll(fqName: owner + [interner.intern(fallbackName)])
        #expect(fallbackSymbols.count == 1)
        #expect(fallbackSymbols.allSatisfy(symbols.isSyntheticStubSymbol))
    }

    @Test(arguments: StdlibMode.allCases)
    func enumBasePropertiesUseTheBundledDeclarationsOrBootstrapFallback(mode: StdlibMode) throws {
        if mode == .artifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let ctx = makeContextFromSource(
            """
            fun enumName(value: Enum<*>): String = value.name
            fun enumOrdinal(value: Enum<*>): Int = value.ordinal
            """,
            emit: mode == .artifact ? .executable : .kirDump,
            includeStdlib: mode != .none,
            allowDefaultStdlibLibrary: mode == .artifact
        )
        try runSema(ctx)
        #expect((ctx.options.stdlibLibraryPath != nil) == (mode == .artifact))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let enumClass = try #require(ctx.symbol("kotlin.Enum"))
        for (name, type) in [("name", sema.types.stringType), ("ordinal", sema.types.intType)] {
            let fqName = ["kotlin", "Enum", name].map(ctx.interner.intern)
            let candidates = sema.symbols.lookupAll(fqName: fqName)
                .filter { sema.symbols.symbol($0)?.kind == .property }
            #expect(candidates.count == 1)
            let property = try #require(candidates.first)
            let info = try #require(sema.symbols.symbol(property))
            #expect(sema.symbols.parentSymbol(for: property) == enumClass)
            #expect(sema.symbols.propertyType(for: property) == type)
            #expect(sema.symbols.isSourceBackedSymbol(property) == (mode != .none))
            if mode == .source {
                #expect(info.declSite != nil)
                #expect(!info.flags.contains(.synthetic))
            } else if mode == .artifact {
                #expect(info.flags.contains(.importedLibrary))
            } else {
                #expect(sema.symbols.isSyntheticStubSymbol(property))
            }
            #expect(sema.bindings.identifierSymbols.contains { expression, symbol in
                symbol == property && isUserSourceExpr(expression, in: ctx)
            })
        }
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" &&
                ($0.message.contains("Enum.name") || $0.message.contains("Enum.ordinal"))
        })
    }
}
