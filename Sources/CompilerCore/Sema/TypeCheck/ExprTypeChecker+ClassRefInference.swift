
extension ExprTypeChecker {
    func inferQualifiedClassRefExpr(
        _ id: ExprID,
        receiver: ExprID,
        range: SourceRange,
        ctx: inout TypeInferenceContext,
        locals: LocalBindings
    ) -> TypeID? {
        guard let targetType = resolveQualifiedClassifierReceiver(
            id, receiver: receiver, range: range, ctx: &ctx, locals: locals
        ) else { return nil }
        let sema = ctx.sema
        if targetType == sema.types.errorType { return targetType }
        guard case let .classType(target) = sema.types.kind(of: targetType) else { return nil }
        return bindUnboundClassRef(
            id, target: targetType, argument: classRefTypeArgument(for: target.classSymbol, ctx: ctx), sema: sema
        )
    }

    /// Resolve a qualified classifier through the existing package/scope/value
    /// precedence. Callable-reference callers may opt into a resolved nominal
    /// alias *only* at the final segment; class literals keep the original
    /// classifier policy, and failed alias probes do not bind ordinary paths.
    func resolveQualifiedClassifierReceiver(
        _ id: ExprID,
        receiver: ExprID,
        range: SourceRange,
        ctx: inout TypeInferenceContext,
        locals: LocalBindings,
        resolveFinalAlias: ((SemanticSymbol) -> TypeID?)? = nil
    ) -> TypeID? {
        let sema = ctx.sema
        let ast = ctx.ast
        var segments: [(expr: ExprID, name: InternedString)] = []
        func collect(_ expr: ExprID) -> Bool {
            switch ast.arena.expr(expr) {
            case let .nameRef(name, _):
                segments.append((expr, name))
                return true
            case let .memberCall(owner, name, typeArguments, arguments, _):
                guard arguments.isEmpty, typeArguments.isEmpty,
                      !ast.arena.isExplicitCall(expr), collect(owner) else { return false }
                segments.append((expr, name))
                return true
            default:
                return false
            }
        }
        guard collect(receiver), segments.count > 1,
              let first = segments.first
        else { return nil }
        let hasLocalReceiver = locals[first.name].map {
            ctx.cachedSymbol($0.symbol)?.kind != .function
        } ?? false
        let hasImplicitProperty = !hasLocalReceiver && ctx.implicitReceiverType.map {
            driver.helpers.lookupMemberProperty(
                named: first.name, receiverType: sema.types.makeNonNullable($0), sema: sema
            ) != nil
        } == true
        let shadowed = hasLocalReceiver || hasImplicitProperty

        let roots = shadowed ? [] : ctx.scope.lookup(first.name, matching: { candidate in
            guard let symbol = ctx.cachedSymbol(candidate),
                  QualifiedClassReferenceCandidate(symbol.kind) != .ignored
            else { return false }
            guard let receiver = sema.symbols.extensionPropertyReceiverType(for: candidate) else {
                return true
            }
            // An extension property without a usable receiver is not a bare
            // value and must not shadow a package prefix (e.g. kotlin.*).
            if ctx.implicitReceiverMemberLookupEntries().contains(where: { entry in
                driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: entry.type, declaredReceiver: receiver, sema: sema
                ) && driver.callChecker.implicitReceiverEntryNullabilityCompatible(
                    callSiteReceiver: entry.type, declaredReceiver: receiver, sema: sema
                )
            }) {
                return true
            }
            // An explicitly imported extension on an object can use that
            // singleton as its receiver, just as in ordinary name lookup.
            guard case let .classType(type) = sema.types.kind(of: receiver),
                  let object = ctx.cachedSymbol(type.classSymbol), object.kind == .object
            else { return false }
            return ctx.currentASTFile?.imports.contains { declaration in
                !declaration.isWildcard
                    && (declaration.alias ?? declaration.path.last) == first.name
                    && declaration.path == object.fqName + [symbol.name]
            } == true
        }).compactMap { ctx.cachedSymbol($0) }
        let rootDecision = requireLeanResult(LeanParser.qualifiedClassReference(
            .scope, candidates: roots.map { QualifiedClassReferenceCandidate($0.kind) }, shadowed: shadowed
        ))

        var path: [InternedString] = []
        var resolved: [(ExprID, SymbolID)] = []
        var finalAliasType: TypeID?
        for (index, segment) in segments.enumerated() {
            let useScope = index == 0 && rootDecision != .lookupPackagePath
            let symbols = useScope ? roots : sema.symbols.lookupAll(fqName: path + [segment.name])
                .compactMap { ctx.cachedSymbol($0) }
            let aliasTypes: [TypeID?] = if index == segments.count - 1, let resolveFinalAlias {
                symbols.map(resolveFinalAlias)
            } else {
                []
            }
            let decision = useScope ? rootDecision : requireLeanResult(LeanParser.qualifiedClassReference(
                resolved.isEmpty ? .packagePath : .classifierPath,
                candidates: aliasTypes.isEmpty
                    ? symbols.map { QualifiedClassReferenceCandidate($0.kind) }
                    : symbols.enumerated().map { index, symbol in
                        aliasTypes[index] != nil ? .classifier : QualifiedClassReferenceCandidate(symbol.kind)
                    }
            ))
            switch decision {
            case .bindClassifier(let candidate):
                let classifier = symbols[candidate]
                path = classifier.fqName
                resolved.append((segment.expr, classifier.id))
                if aliasTypes.indices.contains(candidate) {
                    finalAliasType = aliasTypes[candidate]
                }
            case .appendPackage:
                path.append(segment.name)
            case .useValue:
                if useScope {
                    ctx.classLiteralValueRoot = first.expr
                }
                return nil
            case .reject:
                return nil
            case .lookupPackagePath:
                preconditionFailure("Lean requested a package lookup for a qualified path segment")
            }
        }
        guard let target = resolved.last, target.0 == receiver,
              resolveFinalAlias == nil || finalAliasType != nil
        else { return nil }
        for (expr, symbolID) in resolved {
            guard let symbol = ctx.cachedSymbol(symbolID) else { return nil }
            guard ctx.visibilityChecker.isAccessible(
                symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
            ) else {
                driver.helpers.emitVisibilityError(
                    for: symbol, name: ctx.interner.resolve(symbol.name), range: range,
                    diagnostics: ctx.sema.diagnostics
                )
                return driver.helpers.bindAndReturnErrorType(id, sema: sema)
            }
            driver.helpers.checkDeprecation(
                for: symbolID, sema: sema, interner: ctx.interner, range: range,
                diagnostics: ctx.sema.diagnostics
            )
            driver.helpers.checkOptIn(
                for: symbolID, ctx: ctx, range: range, diagnostics: ctx.sema.diagnostics
            )
            sema.bindings.bindIdentifier(expr, symbol: symbolID)
            let type = (expr == receiver ? finalAliasType : nil)
                ?? sema.types.make(.classType(ClassType(classSymbol: symbolID)))
            sema.bindings.bindExprType(expr, type: type)
        }
        return finalAliasType ?? sema.types.make(.classType(ClassType(classSymbol: target.1)))
    }

    func inferClassRefExpr(
        _ id: ExprID,
        receiver: ExprID,
        receiverName: InternedString,
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let allCandidateIDs = ctx.cachedScopeLookup(receiverName)
        for candidateID in allCandidateIDs {
            guard let sym = ctx.cachedSymbol(candidateID),
                  sym.kind == .typeParameter else { continue }
            if !sym.flags.contains(.reifiedTypeParameter) {
                let name = interner.resolve(sym.name)
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-REIFIED",
                    "Cannot use 'T::class' on non-reified type parameter '\(name)'.",
                    range: range
                )
                sema.bindings.bindExprType(id, type: sema.types.errorType)
                return sema.types.errorType
            }
            let resolved = sema.types.make(.typeParam(TypeParamType(symbol: sym.id)))
            let kClassType = bindUnboundClassRef(
                id, target: resolved, argument: resolved, sema: sema
            )
            _ = driver.inferExpr(receiver, ctx: ctx, locals: &locals, expectedType: nil)
            return kClassType
        }
        for candidateID in allCandidateIDs {
            guard let sym = ctx.cachedSymbol(candidateID),
                  sym.kind == .class || sym.kind == .interface
                  || sym.kind == .object || sym.kind == .enumClass
                  || sym.kind == .annotationClass
            else { continue }
            let classType = sema.types.make(.classType(ClassType(classSymbol: sym.id)))
            let kClassType = bindUnboundClassRef(
                id, target: classType, argument: classRefTypeArgument(for: sym.id, ctx: ctx), sema: sema
            )
            _ = driver.inferExpr(receiver, ctx: ctx, locals: &locals, expectedType: nil)
            return kClassType
        }
        let builtinNames = driver.builtinTypeNamesCache
        if let builtinType = builtinNames.resolveBuiltinType(receiverName, types: sema.types) {
            let kClassType = bindUnboundClassRef(
                id, target: builtinType, argument: builtinType, sema: sema
            )
            _ = driver.inferExpr(receiver, ctx: ctx, locals: &locals, expectedType: nil)
            return kClassType
        }
        let receiverNameString = interner.resolve(receiverName)
        if receiverNameString.hasPrefix("Function"),
           let arity = Int(receiverNameString.dropFirst("Function".count)),
           arity >= 0 {
            let functionFQName = [
                interner.intern("kotlin"), interner.intern("Function"), receiverName,
            ]
            if let functionSymbol = sema.symbols.lookupAll(fqName: functionFQName)
                .compactMap({ sema.symbols.symbol($0) })
                .first(where: { $0.kind == .interface })?.id {
                let classType = sema.types.make(.classType(ClassType(classSymbol: functionSymbol)))
                let kClassType = bindUnboundClassRef(
                    id, target: classType, argument: classType, sema: sema
                )
                _ = driver.inferExpr(receiver, ctx: ctx, locals: &locals, expectedType: nil)
                return kClassType
            }
        }
        return nil
    }

    private func bindUnboundClassRef(
        _ id: ExprID,
        target: TypeID,
        argument: @autoclosure () -> TypeID,
        sema: SemaModule
    ) -> TypeID {
        sema.bindings.bindClassRefTargetType(id, type: target)
        let result = sema.types.makeKClassType(argument: argument())
        sema.bindings.bindExprType(id, type: result)
        return result
    }

    private func classRefTypeArgument(for symbolID: SymbolID, ctx: TypeInferenceContext) -> TypeID {
        if let symbol = ctx.cachedSymbol(symbolID),
           symbol.fqName.count == 2,
           symbol.fqName[0] == ctx.interner.intern("kotlin"),
           let primitive = driver.builtinTypeNamesCache.primitiveType(for: symbol.name) {
            return ctx.sema.types.make(.primitive(primitive, .nonNull))
        }
        if let symbol = ctx.cachedSymbol(symbolID),
           let builtin = driver.builtinTypeNamesCache.resolveBuiltinType(
               for: symbol, symbols: ctx.sema.symbols,
               sourceManager: ctx.visibilityChecker.sourceManager,
               interner: ctx.interner, nullability: .nonNull, types: ctx.sema.types
           ),
           case .stringStruct = ctx.sema.types.kind(of: builtin) {
            return builtin
        }
        return ctx.sema.types.make(.classType(ClassType(classSymbol: symbolID)))
    }

    func inferExprReceiverClassRef(
        _ id: ExprID,
        receiver: ExprID,
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID {
        let sema = ctx.sema
        let receiverType = driver.inferExpr(receiver, ctx: ctx, locals: &locals, expectedType: nil)
        if receiverType == sema.types.errorType {
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        if case let .memberCall(_, _, _, args, _) = ctx.ast.arena.expr(receiver),
           args.isEmpty, !ctx.ast.arena.isExplicitCall(receiver),
           let symbolID = sema.bindings.identifierSymbol(for: receiver),
           let symbol = sema.symbols.symbol(symbolID),
           symbol.kind == .class || symbol.kind == .interface || symbol.kind == .enumClass
               || symbol.kind == .annotationClass || symbol.kind == .object
        {
            let targetType = sema.types.makeNonNullable(receiverType)
            return bindUnboundClassRef(id, target: targetType, argument: targetType, sema: sema)
        }
        let flow: VariableFlowState?
        if case let .nameRef(name, _) = ctx.ast.arena.expr(receiver), let local = locals[name] {
            flow = ctx.flowState.variables[local.symbol]
        } else {
            flow = nil
        }
        if classRefReceiverCanBeNull(receiverType, flow: flow, sema: sema) {
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-CLASS-REF-NULLABLE",
                "Expression in a class literal has a nullable type. Use '!!' to make it non-nullable.",
                range: range
            )
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        let targetType = sema.types.makeNonNullable(receiverType)
        sema.bindings.bindClassRefTargetType(id, type: targetType)
        sema.bindings.bindBoundClassRef(id)
        guard let kClassSymbol = sema.types.kClassInterfaceSymbol else {
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }
        let kClassType = sema.types.make(.classType(ClassType(
            classSymbol: kClassSymbol, args: [.out(targetType)]
        )))
        sema.bindings.bindExprType(id, type: kClassType)
        return kClassType
    }

    private func classRefReceiverCanBeNull(_ type: TypeID, flow: VariableFlowState?, sema: SemaModule) -> Bool {
        enum NodeKind: UInt64 {
            case leaf
            case parameter
            case intersection
        }

        var types = [type]
        var indices = [type: 0]
        var input: [UInt64] = [flow?.isStable == true ? 1 : 0, flow?.nullability == .nonNull ? 1 : 0, 0]
        var index = 0
        while index < types.count {
            let current = types[index]
            let kind: NodeKind
            let nullable: Bool
            let dependencies: [TypeID]
            switch sema.types.kind(of: current) {
            case let .typeParam(parameter):
                kind = .parameter
                nullable = parameter.nullability == .nullable
                dependencies = sema.symbols.typeParameterUpperBounds(for: parameter.symbol)
            case let .intersection(parts):
                kind = .intersection
                nullable = false
                dependencies = parts
            default:
                kind = .leaf
                nullable = sema.types.nullability(of: current) == .nullable
                dependencies = []
            }

            input.append(kind.rawValue)
            input.append(nullable ? 1 : 0)
            input.append(UInt64(dependencies.count))
            for dependency in dependencies {
                if let existing = indices[dependency] {
                    input.append(UInt64(existing))
                } else {
                    input.append(UInt64(types.count))
                    indices[dependency] = types.count
                    types.append(dependency)
                }
            }
            index += 1
        }
        input[2] = UInt64(types.count)
        return requireLeanResult(LeanParser.classRefReceiverCanBeNull(input))
    }
}
