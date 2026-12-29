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
    func registersOnlyTheUnindexedBootstrapProperty(indexedName: String) throws {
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
        let enumSymbol = try #require(symbols.lookupNominal(fqName: owner))
        let binderFQName = owner + [interner.intern("T")]
        let binders = symbols.lookupAll(fqName: binderFQName)
        try #require(binders.count == 1)
        let binder = try #require(symbols.symbol(binders[0]))
        #expect(binder.kind == .typeParameter)
        #expect(binder.visibility == .private)
        #expect(binder.flags.isEmpty)
        #expect(types.nominalTypeParameterSymbols(for: enumSymbol) == [binder.id])
        let fallback = try #require(fallbackSymbols.first)
        #expect(symbols.parentSymbol(for: fallback) == enumSymbol)
        #expect(symbols.propertyType(for: fallback) == (fallbackName == "name" ? types.stringType : types.intType))
    }

    @Test
    func concreteEnumFallbackPropertyInsertionPreservesExistingDeclarations() throws {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let scope = BaseScope(parent: nil, symbols: symbols)
        let ownerName = interner.intern("Example")
        let owner = symbols.define(
            kind: .enumClass, name: ownerName, fqName: [ownerName], declSite: nil, visibility: .public
        )
        let name = interner.intern("name")
        let ordinal = interner.intern("ordinal")
        let existingProperty = symbols.define(
            kind: .property, name: name, fqName: [ownerName, name], declSite: nil, visibility: .public
        )
        symbols.setParentSymbol(owner, for: existingProperty)
        symbols.setPropertyType(types.stringType, for: existingProperty)
        let phase = DataFlowSemaPhase()
        phase.collectSyntheticEnumEntryProperties(
            ownerSymbol: owner, ownerFQName: [ownerName], symbols: symbols,
            types: types, scope: scope, interner: interner
        )
        let newProperties = symbols.lookupAll(fqName: [ownerName, ordinal])
        try #require(newProperties.count == 1)
        let property = newProperties[0]
        #expect(symbols.lookupAll(fqName: [ownerName, name]) == [existingProperty])
        #expect(scope.lookup(name).isEmpty)
        #expect(symbols.symbol(existingProperty)?.flags.contains(.synthetic) == false)
        #expect(symbols.parentSymbol(for: property) == owner)
        #expect(symbols.propertyType(for: property) == types.intType)
        #expect(symbols.isSyntheticStubSymbol(property))
        #expect(scope.lookup(ordinal) == [property])
        phase.collectSyntheticEnumEntryProperties(
            ownerSymbol: owner, ownerFQName: [ownerName], symbols: symbols,
            types: types, scope: scope, interner: interner
        )
        #expect(symbols.lookupAll(fqName: [ownerName, ordinal]) == [property])
        #expect(scope.lookup(ordinal) == [property])
    }

    @Test(arguments: [false, true])
    func onlyTheCharReceiverKeySuppressesTheCategoryFacade(receiverOwned: Bool) {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let oldIndex = BundledSyntheticStubRegistration.bundledIndex
        let oldTypes = BundledSyntheticStubRegistration.types
        defer {
            BundledSyntheticStubRegistration.bundledIndex = oldIndex
            BundledSyntheticStubRegistration.types = oldTypes
        }
        let owner = ["kotlin", receiverOwned ? "Char" : "text"].map(interner.intern)
        BundledSyntheticStubRegistration.bundledIndex = BundledDeclarationIndex(
            keys: [BundledMemberKey(ownerFQName: owner, name: interner.intern("category"), arity: 0)]
        )
        BundledSyntheticStubRegistration.types = types
        DataFlowSemaPhase().registerSyntheticCharStubs(symbols: symbols, types: types, interner: interner)
        for name in ["category", "directionality", "code"] {
            let declarations = symbols.lookupAll(fqName: ["kotlin", "text", name].map(interner.intern))
            #expect(declarations.count == (name == "category" && receiverOwned ? 0 : 1))
        }
    }

    @Test(arguments: StdlibMode.allCases)
    func enumBasePropertiesUseTheBundledDeclarationsOrBootstrapFallback(mode: StdlibMode) throws {
        if mode == .artifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let categoryUsage = mode == .none ? """
            fun readCategory(c: Char): kotlin.text.CharCategory = c.category
            """ : """
            import kotlin.text.category
            import kotlin.text.category as aliasedCategory

            fun readCategory(c: Char): kotlin.text.CharCategory = c.category
            fun readAliased(c: Char): kotlin.text.CharCategory = c.aliasedCategory
            fun Char.readImplicitCategory(): kotlin.text.CharCategory = category
            """
        let ctx = makeContextFromSource(
            categoryUsage + "\n" + """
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
        let charCategory = try #require(ctx.symbol("kotlin.text.CharCategory"))
        let categoryType = sema.types.make(.classType(ClassType(
            classSymbol: charCategory, args: [], nullability: .nonNull
        )))
        let fqName = ["kotlin", "text", "category"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: fqName)
        let facades = declarations.filter {
            guard let signature = sema.symbols.functionSignature(for: $0) else { return false }
            return signature.receiverType == sema.types.charType && signature.parameterTypes.isEmpty
        }
        let ast = try #require(ctx.ast)
        if mode == .none {
            #expect(facades.count == 1)
            let facade = try #require(facades.first)
            #expect(sema.symbols.isSyntheticStubSymbol(facade))
            #expect(sema.symbols.externalLinkName(for: facade) == "kk_char_category")
            #expect(sema.symbols.functionSignature(for: facade)?.returnType == categoryType)
        } else {
            // The receiver-keyed bundled index suppresses only the old
            // category facade. Real property/getter declarations own reads.
            #expect(facades.isEmpty)
            let properties = declarations.filter {
                sema.symbols.symbol($0)?.kind == .property
                    && sema.symbols.extensionPropertyReceiverType(for: $0) == sema.types.charType
            }
            #expect(properties.count == 1)
            let property = try #require(properties.first)
            #expect(sema.symbols.propertyType(for: property) == categoryType)
            #expect(sema.symbols.isSourceBackedSymbol(property))
            #expect(!sema.symbols.isSyntheticStubSymbol(property))
            #expect(sema.symbols.externalLinkName(for: property) == nil)
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            #expect(sema.symbols.functionSignature(for: getter)?.returnType == categoryType)
            #expect(sema.symbols.externalLinkName(for: getter) != "kk_char_category")
            if mode == .source {
                #expect(sema.symbols.symbol(property)?.declSite.map {
                    ctx.sourceManager.path(of: $0.start.file)
                } == "__bundled_native/CharCategoryProperty.kt")
            } else {
                #expect(sema.symbols.isImportedStdlibSymbol(property))
            }
            for name in ["category", "aliasedCategory"] {
                let reads = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                #expect(reads.count == 1)
                let read = try #require(reads.first)
                #expect(sema.bindings.extensionPropertyGetterCalls[read]?.chosenCallee == getter)
            }
            #expect(sema.bindings.identifierSymbols.contains { expr, symbol in
                symbol == property && isUserSourceExpr(expr, in: ctx)
                    && sema.bindings.implicitReceiverMemberReceiverType(for: expr) == sema.types.charType
            })
            #expect(!ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("category")
            })
        }
    }
}
