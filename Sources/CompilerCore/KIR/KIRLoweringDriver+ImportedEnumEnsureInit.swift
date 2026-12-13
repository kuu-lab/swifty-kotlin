extension KIRLoweringDriver {
    func registerImportedEnumEnsureInitializers(sema: SemaModule, interner: StringInterner) {
        let ensureInitName = interner.intern(EnumPropertyHelperNames.ensureInitName)

        func importedInitializer(for object: SymbolID?) -> SymbolID? {
            guard let object,
                  let initializer = sema.symbols.objectLazyInitializerSymbol(for: object),
                  sema.symbols.symbol(initializer)?.flags.contains(.importedLibrary) == true,
                  sema.symbols.externalLinkName(for: initializer)?.isEmpty == false
            else { return nil }
            return initializer
        }

        for enumSymbol in sema.symbols.allSymbols() where enumSymbol.kind == .enumClass {
            guard ctx.enumLazyInitByOwner[enumSymbol.id] == nil else { continue }

            let enumEnsureInit = sema.symbols.lookupAll(
                fqName: enumSymbol.fqName + [ensureInitName]
            ).first { candidate in
                guard let info = sema.symbols.symbol(candidate) else { return false }
                return info.kind == .function
                    && info.flags.contains(.importedLibrary)
                    && sema.symbols.externalLinkName(for: candidate)?.isEmpty == false
            }
            let companionLazyInit = importedInitializer(
                for: sema.symbols.companionObjectSymbolIfKnown(for: enumSymbol.id)
            ) ?? importedInitializer(
                for: sema.symbols.companionBlockObjectSymbol(for: enumSymbol.id, interner: interner)
            )
            guard let choice = LeanParser.importedEnumEnsureInitChoice(
                enumEnsureInit: enumEnsureInit,
                companionLazyInit: companionLazyInit
            ) else {
                preconditionFailure("Lean imported enum ensure-init decision failed")
            }

            guard case let .importedEnsureInit(symbol) = choice,
                  let info = sema.symbols.symbol(symbol)
            else { continue }
            ctx.registerEnumLazyInit(for: enumSymbol.id, symbol: symbol, name: info.name)
        }
    }
}
