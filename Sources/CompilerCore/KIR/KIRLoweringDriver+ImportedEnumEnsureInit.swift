extension KIRLoweringDriver {
    func registerImportedEnumEnsureInitializers(sema: SemaModule, interner: StringInterner) {
        let ensureInitName = interner.intern(EnumPropertyHelperNames.ensureInitName)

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
            // Only an imported enum-level initializer registers enum storage;
            // companion object initialization is handled by its own path.
            guard let symbol = enumEnsureInit,
                  let info = sema.symbols.symbol(symbol)
            else { continue }
            ctx.registerEnumLazyInit(for: enumSymbol.id, symbol: symbol, name: info.name)
        }
    }
}
