extension DataFlowSemaPhase {
    func unsafeVarianceTypeParameterSymbols(
        in typeRefID: TypeRefID?,
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        sourceManager: SourceManager?,
        localTypeParameters: [InternedString: SymbolID],
        relativeOwnerFQName: [InternedString]?,
        currentPackageFQName: [InternedString]?,
        imports: [ImportDecl],
        diagnostics: DiagnosticEngine?,
        usageRange: SourceRange?
    ) -> Set<SymbolID> {
        guard let typeRefID else { return [] }
        return LeanParser.unsafeVarianceSymbols(
            in: typeRefID,
            arena: ast.arena,
            types: types,
            localSymbols: Set(localTypeParameters.values)
        ) { base in
            self.resolveTypeRef(
                base,
                ast: ast,
                symbols: symbols,
                types: types,
                interner: interner,
                sourceManager: sourceManager,
                localTypeParameters: localTypeParameters,
                relativeOwnerFQName: relativeOwnerFQName,
                currentPackageFQName: currentPackageFQName,
                imports: imports,
                diagnostics: diagnostics,
                usageRange: usageRange
            )
        }
    }
}
