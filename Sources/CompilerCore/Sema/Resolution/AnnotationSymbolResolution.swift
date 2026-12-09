func resolveAnnotationSymbol(
    named rawName: String,
    in file: ASTFile,
    symbols: SymbolTable,
    interner: StringInterner,
    types: TypeSystem? = nil,
    enclosingSymbol: SymbolID? = nil,
    enclosingFQName: [InternedString] = [],
    lexicalEnclosingFQNames: [[InternedString]] = [],
    allowGlobalShortNameFallback: Bool = true,
    expandTypeAliases: Bool = true
) -> SymbolID? {
    let parts = rawName.split(separator: ".").map(String.init)

    func annotationClass(at path: [InternedString]) -> SymbolID? {
        guard var symbol = symbols.lookup(fqName: path) else { return nil }
        if !expandTypeAliases {
            guard let kind = symbols.symbol(symbol)?.kind else { return nil }
            return kind == .annotationClass || kind == .typeAlias ? symbol : nil
        }
        var visited: Set<SymbolID> = []
        while symbols.symbol(symbol)?.kind == .typeAlias {
            guard visited.insert(symbol).inserted, let types,
                  let underlying = symbols.typeAliasUnderlyingType(for: symbol),
                  case let .classType(classType) = types.kind(of: underlying) else { return nil }
            symbol = classType.classSymbol
        }
        return symbols.symbol(symbol)?.kind == .annotationClass ? symbol : nil
    }

    let effectiveEnclosingFQName: [InternedString] = {
        if !enclosingFQName.isEmpty { return enclosingFQName }
        if let enclosingSymbol, let info = symbols.symbol(enclosingSymbol), info.kind != .package {
            return info.fqName
        }
        return []
    }()

    let name = parts.isEmpty ? [interner.intern(rawName)] : parts.map(interner.intern)
    return LeanParser.resolveAnnotationSymbol(
        name: name,
        in: file,
        owners: [effectiveEnclosingFQName] + lexicalEnclosingFQNames,
        symbols: symbols,
        interner: interner,
        allowGlobalShortNameFallback: allowGlobalShortNameFallback,
        annotationClass: annotationClass,
        globalShortName: { shortName in
            symbols.lookupByShortName(shortName).first { candidate in
                guard symbols.symbol(candidate)?.kind == .annotationClass else { return false }
                guard let parent = symbols.parentSymbol(for: candidate) else { return true }
                return symbols.symbol(parent)?.kind == .package
            }
        }
    )
}
