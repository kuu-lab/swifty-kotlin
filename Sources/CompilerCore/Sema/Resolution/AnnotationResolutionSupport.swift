public enum AnnotationRetentionKind: String, Codable {
    case source = "SOURCE"
    case binary = "BINARY"
    case runtime = "RUNTIME"
}

func resolvedAnnotationRetention(
    _ annotation: MetadataAnnotationRecord,
    symbols: SymbolTable,
    interner: StringInterner
) -> AnnotationRetentionKind {
    if let retention = annotation.retention { return retention }
    guard let annotationSymbol = symbols.lookup(
        fqName: annotation.annotationFQName.split(separator: ".").map { interner.intern(String($0)) }
    ), let retention = symbols.annotations(for: annotationSymbol).first(where: {
        $0.annotationFQName == KnownCompilerAnnotation.retention.qualifiedName
    }), let argument = retention.arguments.first else {
        return .runtime
    }
    return LeanParser.annotationRetentionKind(argument)
}

func canonicalRetentionArguments(
    _ arguments: [String], file: ASTFile?, interner: StringInterner
) -> [String] {
    LeanParser.canonicalAnnotationRetentionArguments(arguments, imports: file?.imports ?? [], interner: interner)
}

extension DataFlowSemaPhase {
    /// Run after every header exists, including forward declarations and aliases.
    func canonicalizeDeclarationAnnotations(
        ast: ASTModule, bindings: BindingTable, symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        var declarations: [SymbolID: DeclID] = [:]
        for (declID, symbolID) in bindings.declSymbols { declarations[symbolID] = declID }
        for symbol in symbols.allSymbols() {
            guard let fileID = symbols.sourceFileID(for: symbol.id) ?? symbol.declSite?.start.file,
                  let file = ast.file(for: fileID) else { continue }
            let annotations = symbols.annotations(for: symbol.id)
            guard !annotations.isEmpty else { continue }
            let sourceAnnotations = declarations[symbol.id].flatMap { ast.arena.decl($0) }
                .map { metadataAnnotations(for: $0) } ?? []
            let sourceByUsage = Dictionary(sourceAnnotations.compactMap { annotation in
                annotation.usageID.map { ($0, annotation) }
            }, uniquingKeysWith: { first, _ in first })
            let canonical = annotations.map { annotation in
                // Re-resolve the original AST spelling after all headers exist.
                // An early name match must not override a later nested declaration.
                let sourceAnnotation = annotation.usageID.flatMap { sourceByUsage[$0] }
                let rawName = sourceAnnotation?.name ?? annotation.annotationFQName
                let resolved = resolveAnnotationSymbol(
                    named: rawName, in: file, symbols: symbols,
                    interner: interner, types: types, enclosingFQName: Array(symbol.fqName.dropLast())
                )
                let name = resolved.flatMap { symbols.symbol($0)?.fqName.map(interner.resolve).joined(separator: ".") }
                    ?? annotation.annotationFQName
                return MetadataAnnotationRecord(
                    annotationFQName: name,
                    arguments: name == KnownCompilerAnnotation.retention.qualifiedName
                        ? canonicalRetentionArguments(
                            sourceAnnotation?.arguments ?? annotation.arguments,
                            file: file, interner: interner
                        )
                        : annotation.arguments,
                    useSiteTarget: annotation.useSiteTarget, retention: annotation.retention,
                    usageID: annotation.usageID, factorySymbol: annotation.factorySymbol,
                    factoryLinkName: annotation.factoryLinkName
                )
            }
            symbols.setAnnotations(canonical, for: symbol.id)
        }
    }
}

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

/// Only the canonical bundled marker may authorize flexible declaration types.
/// Matching the short name or a user-provided annotation's FQName is insufficient.
func isTrustedPlatformTypeAnnotation(
    _ symbol: SemanticSymbol,
    symbols: SymbolTable,
    sourceManager: SourceManager?,
    interner: StringInterner
) -> Bool {
    guard symbol.kind == .annotationClass,
          symbol.fqName.map({ interner.resolve($0) }).joined(separator: ".")
              == KnownCompilerAnnotation.ksPlatformType.qualifiedName
    else { return false }
    return symbol.declSite.flatMap { sourceManager?.origin(of: $0.start.file) }?.isBundledStdlib == true
        || symbols.isImportedStdlibSymbol(symbol.id)
}
