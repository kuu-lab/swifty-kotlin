extension DataFlowAnalyzer {
    func resolveStableReference(
        _ id: ExprID,
        locals: LocalBindings,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner,
        narrowingType: TypeID? = nil,
        narrowingToNonNull: Bool = false
    ) -> (symbol: DataFlowReference, type: TypeID, isStable: Bool)? {
        guard let expr = ast.arena.expr(id) else { return nil }
        let local: LocalBindings.Value
        switch expr {
        case let .nameRef(name, _):
            if let resolved = locals[name] {
                local = resolved
            } else if let property = sema.bindings.identifierSymbols[id],
                      isStableTopLevelProperty(property, ast: ast, sema: sema),
                      let type = sema.bindings.exprType(for: id)
            {
                return (DataFlowReference(root: property), type, true)
            } else {
                // A bare member name and `this.member` must share a flow reference.
                // Only use the current receiver when lookup selects the same property;
                // a member on an outer receiver must not inherit this receiver's facts.
                guard sema.bindings.implicitReceiverMemberNames[id] != nil,
                      let property = sema.bindings.identifierSymbols[id],
                      isStableMemberProperty(property, ast: ast, sema: sema),
                      let type = sema.bindings.exprType(for: id)
                else { return nil }
                // A member resolved through an *outer* implicit receiver keeps
                // its own flow reference — `alias` inside `buildString {}`
                // belongs to the enclosing class's `this`, not the lambda's
                // StringBuilder receiver, so `if (alias != null)` can narrow it
                // inside the inline lambda (KUU-4473).
                if let outerSymbol = sema.bindings.implicitReceiverOuterReceiver(for: id),
                   isStableReceiverValueSymbol(outerSymbol, sema: sema)
                {
                    return (DataFlowReference(root: outerSymbol, properties: [property]), type, true)
                }
                guard let receiver = locals[interner.intern("this")],
                      TypeCheckHelpers().lookupMemberProperty(
                          named: name, receiverType: receiver.type, sema: sema
                      )?.symbol == property
                else { return nil }
                return (DataFlowReference(root: receiver.symbol, properties: [property]), type, true)
            }
        case let .thisRef(label, _):
            guard let resolved = locals[interner.intern("this")] else { return nil }
            if label != nil, sema.bindings.identifierSymbols[id] != resolved.symbol {
                // A labeled `this@…` shares the unqualified receiver's flow
                // slot only when it denotes that same receiver — e.g.
                // `this@func` inside the extension function `func`, which
                // binds the same synthetic receiver parameter symbol. When the
                // label instead binds a different *receiver value* (an
                // extension receiver parameter or a labeled lambda's
                // receiver), root the reference at that symbol so
                // `this@func.alias` smart-casts inside inner lambdas.
                // `this@Class` binds the classifier itself, which would
                // conflate different instances, so it keeps the nil result.
                guard let bound = sema.bindings.identifierSymbols[id],
                      isStableReceiverValueSymbol(bound, sema: sema),
                      let type = sema.bindings.exprType(for: id)
                else { return nil }
                return (DataFlowReference(root: bound), type, true)
            }
            local = resolved
        case let .memberCall(receiver, _, _, args, _):
            guard args.isEmpty, !ast.arena.isExplicitCall(id),
                  let property = sema.bindings.identifierSymbols[id],
                  isStableMemberProperty(property, ast: ast, sema: sema),
                  let base = resolveStableReference(receiver, locals: locals, ast: ast, sema: sema, interner: interner),
                  base.isStable,
                  !locals.values.contains(where: {
                      $0.symbol == base.symbol.root && $0.isMutable
                          && !stableMutableReceivers.contains($0.symbol)
                  }),
                  let type = sema.bindings.exprType(for: id)
            else { return nil }
            var reference = base.symbol
            reference.properties.append(property)
            return (reference, type, true)
        default:
            return nil
        }
        let isStable: Bool = if let symbol = sema.symbols.symbol(local.symbol) {
            symbol.kind == .valueParameter || symbol.kind == .local
        } else {
            true
        }
        let targetType = narrowingType ?? (narrowingToNonNull ? sema.types.makeNonNullable(local.type) : nil)
        let mutatedInClosure = localDeclarations[local.symbol].map { declaration in
            guard localStability.isMutatedInClosure(declaration, sema: sema) else { return false }
            guard let targetType else { return true }
            // localDeclarations tracks mutable locals only; immutable aliases
            // must also be excluded from this conservative value proof.
            return !localStability.closureWritesPreserve(
                declaration, type: targetType, ast: ast, sema: sema, localSymbols: localFlowSymbols(sema: sema)
            )
        } ?? false
        return (DataFlowReference(root: local.symbol), local.type, isStable && !mutatedInClosure)
    }

    private func localFlowSymbols(sema: SemaModule) -> Set<SymbolID> {
        let count = sema.symbols.count
        if let cached = localFlowSymbolCache, cached.symbolCount == count {
            return cached.symbols
        }
        // The kind index already contains every local ID in symbol storage.
        // Keep the existing symbol-count invalidation and avoid the full scan.
        let symbols = Set(sema.symbols.symbols(ofKind: .local))
        localFlowSymbolCache = (count, symbols)
        return symbols
    }

    private func isStableReceiverValueSymbol(_ symbol: SymbolID, sema: SemaModule) -> Bool {
        if symbol.rawValue < 0 { return true }
        switch sema.symbols.symbol(symbol)?.kind {
        case .object, .local, .valueParameter:
            return true
        default:
            return false
        }
    }

    func isStableMemberProperty(_ property: SymbolID, ast: ASTModule, sema: SemaModule) -> Bool {
        if let cached = stableMemberProperties[property] { return cached }
        let stable = hasStableMemberDeclaration(property, ast: ast, sema: sema)
        stableMemberProperties[property] = stable
        return stable
    }

    func isStableTopLevelProperty(_ property: SymbolID, ast: ASTModule, sema: SemaModule) -> Bool {
        guard sema.symbols.symbol(property)?.kind == .property else { return false }
        var facts: LeanPropertyStability.Facts = []
        if sema.symbols.extensionPropertyReceiverType(for: property) != nil {
            facts.insert(.extensionProperty)
        } else if let parent = sema.symbols.parentSymbol(for: property),
                  sema.symbols.symbol(parent)?.kind != .package
        {
            facts.insert(.nonPackageParent)
        }
        guard LeanPropertyStability.accepts(.topLevel, facts: facts) else { return false }
        return isStableMemberProperty(property, ast: ast, sema: sema)
    }

    private func hasStableMemberDeclaration(_ property: SymbolID, ast: ASTModule, sema: SemaModule) -> Bool {
        guard let symbol = sema.symbols.symbol(property), symbol.kind == .property else { return false }
        var symbolFacts: LeanPropertyStability.Facts = []
        if symbol.flags.contains(.mutable) { symbolFacts.insert(.mutable) }
        if symbol.flags.contains(.openType) { symbolFacts.insert(.openProperty) }
        if symbol.flags.contains(.abstractType) { symbolFacts.insert(.abstractProperty) }
        if symbol.flags.contains(.importedLibrary) { symbolFacts.insert(.imported) }
        guard LeanPropertyStability.accepts(.memberSymbol, facts: symbolFacts) else { return false }

        var declarationFacts: LeanPropertyStability.Facts = []
        if sema.symbols.extensionPropertyReceiverType(for: property) != nil {
            declarationFacts.insert(.extensionProperty)
        } else if let declID = sema.bindings.declSymbols.first(where: { $0.value == property })?.key,
                  case let .propertyDecl(decl) = ast.arena.decl(declID)
        {
            declarationFacts.insert(.sourceDeclaration)
            if decl.delegateExpression != nil { declarationFacts.insert(.delegated) }
            if decl.modifiers.contains(.open) { declarationFacts.insert(.openProperty) }
            if decl.modifiers.contains(.abstract) { declarationFacts.insert(.abstractProperty) }
            if decl.getter.map({ $0.body != .unit }) == true { declarationFacts.insert(.customGetter) }

            let isOverride = decl.modifiers.contains(.override)
            let isFinal = decl.modifiers.contains(.final)
            if isOverride { declarationFacts.insert(.overrideProperty) }
            if isFinal { declarationFacts.insert(.finalProperty) }
            if isOverride, !isFinal,
               let owner = sema.symbols.parentSymbol(for: property),
               let ownerFlags = sema.symbols.symbol(owner)?.flags
            {
                if ownerFlags.contains(.openType) { declarationFacts.insert(.openOwner) }
                if ownerFlags.contains(.abstractType) { declarationFacts.insert(.abstractOwner) }
            }
        }
        return LeanPropertyStability.accepts(.memberDeclaration, facts: declarationFacts)
    }

    func whenElseState(subjectSymbol: SymbolID, subjectType: TypeID, hasExplicitNullBranch: Bool, base: DataFlowState, sema: SemaModule) -> DataFlowState {
        whenElseState(subjectSymbol: DataFlowReference(root: subjectSymbol), subjectType: subjectType, hasExplicitNullBranch: hasExplicitNullBranch, base: base, sema: sema)
    }

    func whenNonNullBranchState(subjectSymbol: SymbolID, subjectType: TypeID, base: DataFlowState, sema: SemaModule) -> DataFlowState {
        whenNonNullBranchState(subjectSymbol: DataFlowReference(root: subjectSymbol), subjectType: subjectType, base: base, sema: sema)
    }
}
