extension DeclTypeChecker {
    func typeCheckPrimaryConstructorAnnotationFactories(
        _ annotations: [AnnotationNode],
        symbol: SymbolID?,
        ctx: TypeInferenceContext
    ) {
        guard !annotations.isEmpty, let symbol else { return }
        typeCheckAnnotationFactories(annotations, symbol: symbol, ctx: ctx)
    }

    func typeCheckAnnotationFactories(
        _ annotations: [AnnotationNode], symbol: SymbolID, ctx: TypeInferenceContext
    ) {
        let sema = ctx.sema
        let knownNames = KnownCompilerNames(interner: ctx.interner)
        var records = sema.symbols.annotations(for: symbol)
        for annotation in annotations {
            guard let usageID = annotation.usageID,
                  let index = records.firstIndex(where: { $0.usageID == usageID })
            else { continue }

            let initialRecord = records[index]
            guard let recordDecision = LeanParser.annotationFactoryStageDecision(
                phase: .record,
                recordFQName: initialRecord.annotationFQName,
                factoryAlreadyExists: initialRecord.factorySymbol != nil
            ) else {
                preconditionFailure("Lean annotation factory record decision is unavailable")
            }
            switch recordDecision {
            case .skip, .metadata:
                continue
            case .resolveConstruction:
                break
            default:
                preconditionFailure("Lean annotation factory returned an invalid record decision")
            }

            let annotationFQNamePath = initialRecord.annotationFQName.split(separator: ".").map {
                ctx.interner.intern(String($0))
            }
            let annotationSymbol = sema.symbols.lookup(fqName: annotationFQNamePath)
            let annotationDeclaration = annotationSymbol.flatMap { sema.symbols.symbol($0) }
            let annotationFQName = annotationDeclaration?.fqName ?? []
            let annotationFQNameText = annotationFQName.map(ctx.interner.resolve).joined(separator: ".")
            let constructors = annotationDeclaration?.kind == .annotationClass
                ? sema.symbols.lookupAll(fqName: annotationFQName + [ctx.interner.intern("<init>")])
                    .compactMap { sema.symbols.symbol($0) }
                : []
            let hasAvailableConstructor = constructors.contains(where: {
                $0.declSite != nil || sema.symbols.externalLinkName(for: $0.id) != nil
            })
            let constructionTokens = annotation.constructionTokens
            let hasConstructionTokens = constructionTokens?.first != nil && constructionTokens?.last != nil
            guard let typeCheckDecision = LeanParser.annotationFactoryStageDecision(
                phase: .typeCheck,
                recordFQName: initialRecord.annotationFQName,
                resolvedFQName: annotationFQNameText,
                argumentCount: annotation.arguments.count,
                useSiteTarget: annotation.useSiteTarget,
                factoryAlreadyExists: initialRecord.factorySymbol != nil,
                annotationClassExists: annotationDeclaration?.kind == .annotationClass,
                constructionTokensExist: hasConstructionTokens,
                availableConstructorExists: hasAvailableConstructor
            ) else {
                preconditionFailure("Lean annotation factory type-check decision is unavailable")
            }
            switch typeCheckDecision {
            case .skip, .dedicatedJSValidation:
                continue
            case .continueTypeChecking:
                break
            default:
                preconditionFailure("Lean annotation factory returned an invalid type-check decision")
            }
            guard let annotationSymbol, var tokens = constructionTokens,
                  let first = tokens.first, let last = tokens.last else {
                preconditionFailure("Lean annotation factory type-check decision requires a resolved construction")
            }

            if AnnotationParsingSupport.constructionArgumentListStart(in: tokens, name: annotation.name) == nil {
                tokens.append(Token(kind: .symbol(.lParen), range: last.range))
                tokens.append(Token(kind: .symbol(.rParen), range: last.range))
            }
            let constructionScope: Scope
            if annotation.name.contains(".") {
                let alias = ctx.interner.intern(annotation.name)
                let replacementEnd = min(
                    AnnotationParsingSupport.qualifiedNameTokenCount(for: annotation.name),
                    tokens.count
                )
                tokens.replaceSubrange(0..<replacementEnd, with: [Token(kind: .identifier(alias), range: first.range)])
                let scope = BaseScope(parent: ctx.scope, symbols: sema.symbols)
                scope.insertWithAlias(annotationSymbol, asName: alias)
                constructionScope = scope
            } else {
                constructionScope = ctx.scope
            }
            let parser = BuildASTPhase.ExpressionParser(
                tokens: tokens, interner: ctx.interner, astArena: ctx.ast.arena, diagnostics: sema.diagnostics
            )
            parser.allowAnnotationArrayLiterals = true
            guard let parsedConstruction = parser.parse(),
                  let construction = resolvedAnnotationConstruction(
                      parsedConstruction, annotationClass: annotationSymbol, ctx: ctx
                  ) else { continue }
            let wasCheckingAnnotation = driver.isCheckingAnnotationConstruction
            driver.isCheckingAnnotationConstruction = true
            defer { driver.isCheckingAnnotationConstruction = wasCheckingAnnotation }
            var locals: LocalBindings = [:]
            if let constructor = constructors.first,
               let signature = sema.symbols.functionSignature(for: constructor.id) {
                let arguments: [CallArgument]
                switch ctx.ast.arena.expr(construction) {
                case let .call(_, _, args, _), let .memberCall(_, _, _, args, _): arguments = args
                default: arguments = []
                }
                for (argumentIndex, argument) in arguments.enumerated() {
                    guard case let .call(callee, _, _, _) = ctx.ast.arena.expr(argument.expr),
                          case let .nameRef(name, _) = ctx.ast.arena.expr(callee),
                          name == knownNames.annotationArrayLiteralMarker,
                          let parameterIndex = driver.callChecker.parameterIndexForCallArgument(
                              at: argumentIndex, label: argument.label, in: signature, sema: sema
                          ), let expectedType = driver.callChecker.contextualCallArgumentType(
                              argument, parameterIndex: parameterIndex, in: signature, ctx: ctx
                          ) else { continue }
                    _ = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals,
                                         expectedType: expectedType)
                }
            }
            var constructionContext = ctx.copying(scope: constructionScope, currentDeclSymbol: .some(symbol))
            constructionContext.annotationConstructionTarget = (construction, annotationSymbol)
            constructionContext.annotationOptInValidation = (
                owner: annotationSymbol, range: ctx.ast.arena.exprRange(construction),
                markers: sema.bindings.validatedAnnotationOptInMarkers[usageID] ?? []
            )
            _ = driver.inferExpr(construction, ctx: constructionContext, locals: &locals)
            let typeCheckSucceeded = sema.bindings.callBindings[construction] != nil
            guard typeCheckSucceeded else { continue }
            validateAnnotationArguments(construction, ctx: ctx)
            let runtimeRetention = resolvedAnnotationRetention(
                records[index], symbols: sema.symbols, interner: ctx.interner
            ) == .runtime
            guard let factoryDecision = LeanParser.annotationFactoryStageDecision(
                phase: .runtimeFactory,
                recordFQName: initialRecord.annotationFQName,
                factoryAlreadyExists: records[index].factorySymbol != nil,
                typeCheckSucceeded: typeCheckSucceeded,
                runtimeRetention: runtimeRetention
            ) else {
                preconditionFailure("Lean annotation factory generation decision is unavailable")
            }
            guard factoryDecision == .createRuntimeFactory else { continue }
            let name = ctx.interner.intern("$annotationFactory$\(symbol.rawValue)$\(index)")
            let factory = sema.symbols.define(
                kind: .function, name: name, fqName: [name], declSite: first.range,
                visibility: .private, flags: [.synthetic]
            )
            sema.symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: [], returnType: sema.types.anyType, canThrow: true
            ), for: factory)
            sema.bindings.bindAnnotationFactory(factory, expression: construction)
            let record = records[index]
            records[index] = MetadataAnnotationRecord(
                annotationFQName: record.annotationFQName, arguments: record.arguments,
                useSiteTarget: record.useSiteTarget, retention: record.retention, usageID: usageID,
                factorySymbol: factory, factoryLinkName: record.factoryLinkName
            )
        }
        sema.symbols.setAnnotations(records, for: symbol)
    }

    private func resolvedAnnotationConstruction(
        _ expression: ExprID,
        annotationClass: SymbolID,
        ctx: TypeInferenceContext
    ) -> ExprID? {
        let arguments: [CallArgument]
        let typeArgs: [TypeRefID]
        let range: SourceRange
        switch ctx.ast.arena.expr(expression) {
        case let .call(_, typeArgs_, arguments_, range_):
            arguments = arguments_
            typeArgs = typeArgs_
            range = range_
        case let .memberCall(_, _, typeArgs_, arguments_, range_):
            arguments = arguments_
            typeArgs = typeArgs_
            range = range_
        default:
            return nil
        }
        guard let annotationName = ctx.sema.symbols.symbol(annotationClass)?.name else { return nil }
        let callee = ctx.ast.arena.appendExpr(.nameRef(annotationName, range))
        let construction = ctx.ast.arena.appendExpr(.call(
            callee: callee, typeArgs: typeArgs, args: arguments, range: range
        ))
        return construction
    }

    func validateAnnotationDefaultValue(_ expression: ExprID, ctx: TypeInferenceContext) {
        pendingAnnotationConstants.append((expression, ctx, true))
    }

    func validatePendingAnnotationConstants() {
        for (expression, ctx, isDefault) in pendingAnnotationConstants {
            guard !isAnnotationConstant(expression, ctx: ctx, depth: 0) else { continue }
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST",
                isDefault ? "Annotation default values must be compile-time constants." : "Annotation arguments must be compile-time constants.",
                range: ctx.ast.arena.exprRange(expression)
            )
        }
        pendingAnnotationConstants.removeAll()
    }

    private func validateAnnotationArguments(_ construction: ExprID, ctx: TypeInferenceContext) {
        let arguments: [CallArgument]
        switch ctx.ast.arena.expr(construction) {
        case let .call(_, _, args, _), let .memberCall(_, _, _, args, _): arguments = args
        default: return
        }
        for argument in arguments { pendingAnnotationConstants.append((argument.expr, ctx, false)) }
    }

    private func isAnnotationConstant(_ id: ExprID, ctx: TypeInferenceContext, depth: Int) -> Bool {
        let knownNames = KnownCompilerNames(interner: ctx.interner)
        guard depth < 64, let expression = ctx.ast.arena.expr(id) else { return false }
        if annotationConstantEvaluator == nil {
            annotationConstantEvaluator = ConstPropertyEvaluator(ast: ctx.ast, sema: ctx.sema, interner: ctx.interner)
        }
        if annotationConstantEvaluator?.constantExpression(id) != nil { return true }
        func constant(_ id: ExprID) -> Bool { isAnnotationConstant(id, ctx: ctx, depth: depth + 1) }
        func constantSymbol() -> Bool {
            guard let symbolID = ctx.sema.bindings.identifierSymbols[id],
                  let symbol = ctx.sema.symbols.symbol(symbolID) else { return false }
            guard symbol.kind == .field,
                  let owner = ctx.sema.symbols.lookup(fqName: Array(symbol.fqName.dropLast())) else { return false }
            return ctx.sema.symbols.symbol(owner)?.kind == .enumClass
        }
        switch expression {
        case .nameRef: return constantSymbol()
        case let .callableRef(receiver, member, _):
            guard member == knownNames.className, let receiver,
                  let symbolID = ctx.sema.bindings.identifierSymbols[receiver],
                  let kind = ctx.sema.symbols.symbol(symbolID)?.kind else { return false }
            return [.class, .interface, .object, .enumClass, .annotationClass, .typeAlias].contains(kind)
        case let .call(_, _, arguments, _), let .memberCall(_, _, _, arguments, _):
            if arguments.isEmpty, constantSymbol() { return true }
            guard let binding = ctx.sema.bindings.callBindings[id],
                  let callee = ctx.sema.symbols.symbol(binding.chosenCallee) else { return false }
            let isArrayFactory = callee.fqName.count == 2
                && callee.fqName[0] == knownNames.kotlin
                && KnownCompilerNames(interner: ctx.interner).arrayFactoryFunctionNames.contains(callee.name)
            let isAnnotationConstructor = callee.kind == .constructor
                && ctx.sema.symbols.lookup(fqName: Array(callee.fqName.dropLast())).flatMap {
                    ctx.sema.symbols.symbol($0)?.kind
                } == .annotationClass
            return (isArrayFactory || isAnnotationConstructor) && arguments.allSatisfy { constant($0.expr) }
        default: return false
        }
    }
}
