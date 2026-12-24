
extension DataFlowSemaPhase {
    func collectCompanionObjectHeader(
        companionDeclID: DeclID,
        ownerFQName: [InternedString],
        ownerSymbol: SymbolID,
        ownerType: TypeID?,
        sourceFileID: FileID,
        ctx: CompilationContext,
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        bindings: BindingTable,
        scope: Scope,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        collectMembers: Bool = true
    ) {
        let sourceManager = ctx.sourceManager
        guard let decl = ast.arena.decl(companionDeclID),
              case let .objectDecl(companionObject) = decl
        else {
            return
        }

        let companionName: InternedString
        let parsedName = interner.resolve(companionObject.name)
        if parsedName.isEmpty {
            companionName = interner.intern("Companion")
        } else {
            companionName = companionObject.name
        }

        let companionFQName = ownerFQName + [companionName]
        let companionFlags = inheritedExpectActualFlags(
            flags(from: companionObject.modifiers),
            from: ownerSymbol,
            symbols: symbols
        )
        let companionSymbol: SymbolID
        if sourceManager.origin(of: sourceFileID) == .bundledStdlib,
           ownerFQName == KnownCompilerNames(interner: interner).kotlinNativeConcurrentWorkerFQName,
           companionName == interner.intern("Companion"),
           let workerCompanion = symbols.companionObjectSymbol(for: ownerSymbol),
           let anchor = symbols.symbol(workerCompanion),
           anchor.kind == .object,
           anchor.fqName == companionFQName,
           anchor.flags.contains(.synthetic) {
            companionSymbol = workerCompanion
            symbols.removeFlags(.synthetic, for: companionSymbol)
            symbols.setDeclSite(companionObject.range, for: companionSymbol)
        } else if let predeclaredSymbol = bindings.declSymbol(for: companionDeclID) {
            companionSymbol = predeclaredSymbol
        } else if let reusableSymbol = reusableSyntheticUuidSourceCompanionSymbol(
            fqName: companionFQName,
            sourceFileID: sourceFileID,
            ownerSymbol: ownerSymbol,
            ctx: ctx,
            symbols: symbols,
            interner: interner
        ) {
            companionSymbol = reusableSymbol
            symbols.removeFlags(.synthetic, for: companionSymbol)
        } else if let reusableSymbol = reusableSyntheticProgressionSourceCompanionSymbol(
            fqName: companionFQName,
            sourceFileID: sourceFileID,
            ownerSymbol: ownerSymbol,
            ctx: ctx,
            symbols: symbols,
            interner: interner
        ) {
            companionSymbol = reusableSymbol
            symbols.removeFlags(.synthetic, for: companionSymbol)
            symbols.setDeclSite(companionObject.range, for: companionSymbol)
        } else {
            companionSymbol = symbols.define(
                kind: .object,
                name: companionName,
                fqName: companionFQName,
                declSite: companionObject.range,
                visibility: visibility(from: companionObject.modifiers),
                flags: companionFlags
            )
        }
        symbols.insertFlags(companionFlags, for: companionSymbol)
        symbols.setSourceFileID(sourceFileID, for: companionSymbol)
        registerAnnotations(
            for: decl,
            symbol: companionSymbol,
            declRange: companionObject.range,
            sourceFileID: sourceFileID,
            sourceFile: ast.file(for: sourceFileID),
            sourceManager: sourceManager,
            interner: interner,
            symbols: symbols,
            diagnostics: diagnostics
        )
        bindings.bindDecl(companionDeclID, symbol: companionSymbol)
        symbols.setParentSymbol(ownerSymbol, for: companionSymbol)
        symbols.setCompanionObjectSymbol(companionSymbol, for: ownerSymbol)
        scope.insert(companionSymbol)

        guard collectMembers else { return }

        let companionType = types.make(.classType(ClassType(classSymbol: companionSymbol, args: [], nullability: .nonNull)))
        let companionScope = ClassMemberScope(
            parent: scope,
            symbols: symbols,
            ownerSymbol: companionSymbol,
            thisType: companionType
        )
        collectNestedTypeAliases(
            companionObject.nestedTypeAliases,
            ownerFQName: companionFQName,
            ownerSymbol: companionSymbol,
            sourceFileID: sourceFileID,
            ast: ast,
            symbols: symbols,
            types: types,
            diagnostics: diagnostics,
            interner: interner,
            sourceManager: sourceManager
        )
        collectMemberHeaders(
            members: MemberDeclarations(
                functions: companionObject.memberFunctions,
                properties: companionObject.memberProperties,
                nestedClasses: companionObject.nestedClasses,
                nestedObjects: companionObject.nestedObjects
            ),
            owner: OwnerContext(fqName: companionFQName, symbol: companionSymbol, type: companionType),
            sourceFileID: sourceFileID,
            ctx: ctx,
            ast: ast,
            symbols: symbols,
            types: types,
            bindings: bindings,
            scope: companionScope,
            diagnostics: diagnostics,
            interner: interner
        )
        if symbols.symbol(ownerSymbol)?.kind == .enumClass,
           let ownerType
        {
            collectSyntheticEnumCompanionMembers(
                ownerSymbol: ownerSymbol,
                ownerFQName: ownerFQName,
                companionSymbol: companionSymbol,
                companionFQName: companionFQName,
                enumType: ownerType,
                symbols: symbols,
                types: types,
                scope: companionScope,
                interner: interner
            )
        }
    }

    func collectNestedTypeAliases(
        _ aliases: [TypeAliasDecl],
        ownerFQName: [InternedString],
        ownerSymbol: SymbolID,
        sourceFileID: FileID,
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine,
        interner: StringInterner,
        sourceManager: SourceManager? = nil
    ) {
        let sourceFile = ast.file(for: sourceFileID)
        for alias in aliases {
            let aliasFQName = ownerFQName + [alias.name]
            checkAndReportDuplicateDeclaration(
                newKind: .typeAlias,
                fqName: aliasFQName,
                range: alias.range,
                symbols: symbols,
                diagnostics: diagnostics,
                newFlags: flags(from: alias.modifiers)
            )
            let aliasSymbol = symbols.define(
                kind: .typeAlias,
                name: alias.name,
                fqName: aliasFQName,
                declSite: alias.range,
                visibility: visibility(from: alias.modifiers),
                flags: flags(from: alias.modifiers)
            )
            symbols.setSourceFileID(sourceFileID, for: aliasSymbol)
            // Member-scope lookup resolves nested classifiers through
            // `children(of:)`; without the parent edge the alias is invisible
            // to simple-name and qualified member references (KUU-3840).
            symbols.setParentSymbol(ownerSymbol, for: aliasSymbol)
            let localTypeParameters = registerTypeAliasTypeParameters(
                alias.typeParams,
                aliasSymbol: aliasSymbol,
                parentFQName: aliasFQName,
                declSite: alias.range,
                symbols: symbols,
                interner: interner,
                diagnostics: diagnostics
            )
            if alias.underlyingType == nil {
                diagnostics.error(
                    "KSWIFTK-SEMA-0061",
                    "Type alias '\(interner.resolve(alias.name))' must have a right-hand side type.",
                    range: alias.range
                )
            } else if let resolvedUnderlying = resolveTypeRef(
                alias.underlyingType,
                ast: ast,
                symbols: symbols,
                types: types,
                interner: interner,
                sourceManager: sourceManager,
                localTypeParameters: localTypeParameters,
                relativeOwnerFQName: ownerFQName,
                currentPackageFQName: sourceFile?.packageFQName,
                imports: sourceFile?.imports ?? [],
                diagnostics: diagnostics,
                usageRange: alias.range,
                allowsTypeParameterArgumentsInTypeBounds: true
            ) {
                symbols.setTypeAliasUnderlyingType(resolvedUnderlying, for: aliasSymbol)
            }
        }
    }
}
