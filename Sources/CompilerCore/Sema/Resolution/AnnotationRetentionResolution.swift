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
