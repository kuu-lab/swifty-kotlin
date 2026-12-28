extension ExprTypeChecker {
    func predeclareObjectLiteralSymbol(
        declID: DeclID,
        objectDecl: ObjectDecl,
        superTypes: [TypeRefID],
        fqNamePrefix: [InternedString] = [],
        symbolKind: SymbolKind = .class,
        ctx: TypeInferenceContext
    ) -> SymbolID {
        let ast = ctx.ast
        let sema = ctx.sema
        let interner = ctx.interner
        if let existing = sema.bindings.declSymbols[declID] {
            return existing
        }

        let objectSymbol = sema.symbols.define(
            kind: symbolKind,
            name: objectDecl.name,
            fqName: fqNamePrefix + [objectDecl.name],
            declSite: objectDecl.range,
            visibility: .private,
            flags: symbolKind == .class ? [.synthetic, .objectLiteralType] : [.synthetic]
        )
        sema.bindings.bindDecl(declID, symbol: objectSymbol)
        // KUU-3867: the object type itself keeps every lexical type parameter
        // as its own arguments — escaped members whose inferred types still
        // resolve to them (e.g. `val stored = v` / `fun get() = stored`)
        // substitute through these arguments at the call site. What must not
        // happen is each member *signature* prefixing parameters its declared
        // surface does not spell; `collectObjectLiteralMemberFunctions`
        // filters that per-member prefix instead.
        let capturedTypeParameters = driver.helpers.lexicalTypeParameterSymbols(in: ctx)
            .sorted { $0.rawValue < $1.rawValue }
        sema.types.setNominalTypeParameterSymbols(capturedTypeParameters, for: objectSymbol)
        let lexicalEnclosingFQNames = localNominalLexicalEnclosingFQNames(ctx: ctx)
        sema.bindings.deferAnnotationTargets(declID, lexicalEnclosingFQNames: lexicalEnclosingFQNames)
        if let enclosingClassSymbol = ctx.enclosingClassSymbol {
            sema.symbols.setParentSymbol(enclosingClassSymbol, for: objectSymbol)
        }
        sema.symbols.setSourceFileID(ctx.currentFileID, for: objectSymbol)

        let declIsBundledStdlib = driver.sourceManager?
            .origin(of: ctx.currentFileID)?.isBundledStdlib == true
        var directSuperSymbols: [SymbolID] = []
        directSuperSymbols.reserveCapacity(superTypes.count)
        var directSuperTypeArgs: [SymbolID: [TypeArg]] = [:]
        for (index, superTypeRef) in superTypes.enumerated() {
            let resolved = driver.helpers.resolveTypeRef(
                superTypeRef,
                ast: ast,
                sema: sema,
                interner: interner,
                scope: ctx.scope,
                diagnostics: ctx.sema.diagnostics,
                usageRange: index < objectDecl.superTypeEntries.count
                    ? objectDecl.superTypeEntries[index].range ?? objectDecl.range
                    : objectDecl.range
            )
            let resolvedNominal = driver.helpers.nominalFunctionInterfaceSupertype(
                for: resolved,
                owner: objectSymbol,
                sema: sema,
                interner: interner
            )
            if case let .classType(classType) = sema.types.kind(of: resolvedNominal),
               !directSuperSymbols.contains(classType.classSymbol)
            {
                if index < objectDecl.superTypeEntries.count {
                    let entry = objectDecl.superTypeEntries[index]
                    if entry.hasConstructorCallSyntax,
                       !declIsBundledStdlib,
                       sema.symbols.symbol(classType.classSymbol)?.kind == .interface
                    {
                        ctx.sema.diagnostics.error(
                            "KSWIFTK-SEMA-0481",
                            "this type does not have a constructor.",
                            range: entry.range ?? objectDecl.range
                        )
                    }
                    if !entry.hasConstructorCallSyntax,
                       entry.delegateExpression == nil,
                       sema.symbols.symbol(classType.classSymbol)?.kind == .class,
                       !declIsBundledStdlib
                    {
                        ctx.sema.diagnostics.error(
                            "KSWIFTK-SEMA-0436",
                            "this type has a constructor, so it must be initialized here.",
                            range: entry.range ?? objectDecl.range
                        )
                    }
                }
                directSuperSymbols.append(classType.classSymbol)
                directSuperTypeArgs[classType.classSymbol] = sema.types
                    .allTypeArguments(for: classType)
            }
        }
        let concreteClassSupers = directSuperSymbols.filter { symbolID in
            guard let symbol = sema.symbols.symbol(symbolID) else {
                return false
            }
            switch symbol.kind {
            case .class, .enumClass, .object, .annotationClass:
                return true
            default:
                return false
            }
        }
        if concreteClassSupers.count > 1 {
            let classNames = concreteClassSupers.compactMap { sema.symbols.symbol($0)?.fqName.last }
                .map { interner.resolve($0) }
                .joined(separator: ", ")
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0170",
                "Object literal '\(interner.resolve(objectDecl.name))' cannot inherit from more than one class. Found: \(classNames).",
                range: objectDecl.range
            )
        }
        sema.symbols.setDirectSupertypes(directSuperSymbols, for: objectSymbol)
        sema.types.setNominalDirectSupertypes(directSuperSymbols, for: objectSymbol)
        for (superSymbol, args) in directSuperTypeArgs {
            sema.symbols.setSupertypeTypeArgs(args, for: objectSymbol, supertype: superSymbol)
            sema.types.setNominalSupertypeTypeArgs(args, for: objectSymbol, supertype: superSymbol)
        }

        let inheritance = DataFlowSemaPhase()
        inheritance.validateSupertypesAreOpen(
            directSupertypes: directSuperSymbols,
            declRange: objectDecl.range,
            symbols: sema.symbols,
            diagnostics: ctx.sema.diagnostics,
            interner: interner
        )

        driver.predeclaredObjectLiteralDecls.insert(declID)
        return objectSymbol
    }

    // Keep lexical scopes in inner-to-outer order. Inheritance callers
    // reverse this list explicitly; annotation target deferral uses it directly.
    func localNominalLexicalEnclosingFQNames(ctx: TypeInferenceContext) -> [[InternedString]] {
        let sema = ctx.sema
        var lexicalEnclosingFQNames: [[InternedString]] = []
        var lexicalScope: Scope? = ctx.scope
        while let scope = lexicalScope as? BaseScope {
            if let memberScope = scope as? ClassMemberScope,
               let owner = sema.symbols.symbol(memberScope.owner) {
                lexicalEnclosingFQNames.append(owner.fqName)
            }
            lexicalScope = scope.parent
        }
        return lexicalEnclosingFQNames
    }

    func localNominalLexicalReceiverSymbols(ctx: TypeInferenceContext) -> Set<SymbolID> {
        let sema = ctx.sema
        var lexicalReceiverSymbols = Set(ctx.outerReceiverTypes.compactMap(\.symbol))
        lexicalReceiverSymbols.formUnion(ctx.implicitReceiverStack.map(\.symbol))
        if let implicitReceiverType = ctx.implicitReceiverType,
           let receiverSymbol = driver.helpers.nominalSymbol(
               of: sema.types.makeNonNullable(implicitReceiverType),
               types: sema.types
           ) {
            lexicalReceiverSymbols.insert(receiverSymbol)
        }
        return lexicalReceiverSymbols
    }

    func localNominalNestedSymbols(
        _ roots: [DeclID], ast: ASTModule, sema: SemaModule
    ) -> [SymbolID] {
        var pendingNestedNominalDecls = roots
        var nestedNominalSymbols: [SymbolID] = []
        while let nestedDeclID = pendingNestedNominalDecls.popLast() {
            guard let nestedSymbol = sema.bindings.declSymbols[nestedDeclID],
                  let nestedDecl = ast.arena.decl(nestedDeclID)
            else {
                continue
            }
            nestedNominalSymbols.append(nestedSymbol)
            switch nestedDecl {
            case let .classDecl(nestedClass):
                pendingNestedNominalDecls.append(contentsOf: nestedClass.nestedClasses + nestedClass.nestedObjects)
                if let companionObject = nestedClass.companionObject {
                    pendingNestedNominalDecls.append(companionObject)
                }
            case let .interfaceDecl(nestedInterface):
                pendingNestedNominalDecls.append(contentsOf: nestedInterface.nestedClasses + nestedInterface.nestedObjects)
                if let companionObject = nestedInterface.companionObject {
                    pendingNestedNominalDecls.append(companionObject)
                }
            case let .objectDecl(nestedObject):
                pendingNestedNominalDecls.append(contentsOf: nestedObject.nestedClasses + nestedObject.nestedObjects)
            default:
                break
            }
        }
        return nestedNominalSymbols
    }

    func objectLiteralType(for symbol: SymbolID, sema: SemaModule) -> TypeID {
        let arguments = sema.types.nominalTypeParameterSymbols(for: symbol).map { parameter in
            TypeArg.invariant(sema.types.make(.typeParam(TypeParamType(
                symbol: parameter,
                nullability: .nonNull
            ))))
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: symbol,
            args: arguments,
            nullability: .nonNull
        )))
    }
}
