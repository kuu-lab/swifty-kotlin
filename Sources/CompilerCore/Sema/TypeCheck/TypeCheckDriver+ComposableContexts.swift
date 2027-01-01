extension TypeCheckDriver {
    func composableCallTargets(for id: ExprID) -> [SymbolID] {
        guard !sema.composableFunctions.isEmpty || !sema.composableFunctionParameters.isEmpty else {
            return []
        }
        var result: [SymbolID] = []
        if let call = sema.bindings.callBinding(for: id),
           sema.composableFunctions.contains(call.chosenCallee)
        {
            result.append(call.chosenCallee)
        }
        if let callableBinding = sema.bindings.callableValueCallBinding(for: id) {
            if let paramSym = sema.bindings.identifierSymbol(for: callableBinding.implicitInvokeReceiverExpr ?? id),
               sema.composableFunctionParameters.contains(paramSym)
            {
                result.append(paramSym)
            } else if let expr = ast.arena.expr(id),
                      case let .call(calleeExpr, _, _, _) = expr,
                      let paramSym = sema.bindings.identifierSymbol(for: calleeExpr),
                      sema.composableFunctionParameters.contains(paramSym)
            {
                result.append(paramSym)
            }
        }
        if let identSym = sema.bindings.identifierSymbol(for: id),
           sema.symbols.symbol(identSym)?.kind != .object,
           sema.composableFunctions.contains(identSym)
        {
            result.append(identSym)
        }
        return result
    }

    func validateComposableContexts(
        inlineLambdaArguments: Set<ExprID>,
        inlineAnonymousFunctionArguments: Set<ExprID>
    ) {
        guard sema.composePluginEnabled,
              !callComposableContexts.isEmpty
        else { return }

        let (composableLambdaArguments, disallowedLambdaArguments) = collectComposableLambdaArguments()
        sema.composableLambdaExprs.formUnion(composableLambdaArguments)

        func isSuppressedInFunction(_ functionSymbol: SymbolID?) -> Bool {
            guard let functionSymbol,
                  sema.symbols.annotations(for: functionSymbol).contains(where: { annotation in
                      annotation.annotationFQName == KnownCompilerAnnotation.suppress.qualifiedName
                          && annotation.arguments.contains {
                              $0 == "COMPOSABLE_INVOCATION" || $0 == "\"COMPOSABLE_INVOCATION\""
                          }
                  }),
                  let marker = sema.symbols.lookup(fqName: [
                      interner.intern("kotlin"), interner.intern(KnownCompilerAnnotation.suppress.simpleName),
                  ]),
                  let declaration = sema.symbols.symbol(marker), declaration.kind == .annotationClass
            else { return false }
            let file = sema.symbols.sourceFileID(for: marker) ?? declaration.declSite?.start.file
            return sema.symbols.isImportedStdlibSymbol(marker)
                || file.flatMap { sourceManager?.origin(of: $0)?.isBundledStdlib } == true
        }

        func expandInlineAnonymousFunctions(in context: SuspensionContext) -> SuspensionContext {
            var expanded = context
            var visited: Set<SymbolID> = []
            while let function = expanded.function,
                  let anonymous = anonymousFunctionOuterSuspensionContexts[function],
                  inlineAnonymousFunctionArguments.contains(anonymous.exprID),
                  visited.insert(function).inserted
            {
                expanded = SuspensionContext(
                    function: anonymous.context.function,
                    lambdas: anonymous.context.lambdas + [anonymous.exprID] + expanded.lambdas
                )
            }
            return expanded
        }

        func allowsComposition(in context: SuspensionContext) -> (allowed: Bool, isReadOnly: Bool) {
            let expandedContext = expandInlineAnonymousFunctions(in: context)
            let lambdaFacts = expandedContext.lambdas.map { lambda in
                LeanParser.composableLambdaFacts(
                    isDisallowed: disallowedLambdaArguments.contains(lambda),
                    isComposable: composableLambdaArguments.contains(lambda),
                    isInlineLambda: inlineLambdaArguments.contains(lambda),
                    isInlineAnonymousFunction: inlineAnonymousFunctionArguments.contains(lambda)
                )
            }
            let enclosingFunction = expandedContext.function
            let functionIsComposable = enclosingFunction.map { sema.composableFunctions.contains($0) } ?? false
            let status = requireLeanResult(LeanParser.composableContextStatus(
                lambdaFacts: lambdaFacts,
                hasFunction: enclosingFunction != nil,
                isComposable: functionIsComposable,
                isReadOnly: enclosingFunction.map { sema.readonlyComposableFunctions.contains($0) } ?? false,
                isSuppressed: !functionIsComposable && isSuppressedInFunction(enclosingFunction)
            ))
            return (status.allowed, status.isReadOnly)
        }

        for (id, context) in callComposableContexts.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            let targets = composableCallTargets(for: id)
            guard !targets.isEmpty else { continue }

            let status = allowsComposition(in: context)
            if !status.allowed {
                for target in targets {
                    let targetName = sema.symbols.symbol(target).map { interner.resolve($0.name) } ?? "composable"
                    diagnostics.error(
                        "KSWIFTK-SEMA-0493",
                        "@Composable invocations (such as '\(targetName)') can only happen from the context of a @Composable function.",
                        range: ast.arena.exprRange(id)
                    )
                }
            } else if status.isReadOnly {
                for target in targets where sema.composableFunctions.contains(target) && !sema.readonlyComposableFunctions.contains(target) {
                    let targetName = sema.symbols.symbol(target).map { interner.resolve($0.name) } ?? "composable"
                    diagnostics.error(
                        "KSWIFTK-SEMA-0494",
                        "Calls to '@Composable' function '\(targetName)' that are not '@ReadOnlyComposable' are not allowed inside a '@ReadOnlyComposable' function.",
                        range: ast.arena.exprRange(id)
                    )
                }
            }
        }
    }

    private func collectComposableLambdaArguments() -> (
        composableLambdas: Set<ExprID>,
        disallowedLambdas: Set<ExprID>
    ) {
        var composableLambdas: Set<ExprID> = []
        var disallowedLambdas: Set<ExprID> = []
        let hasComposableDef = sema.symbols.lookup(
            fqName: ["androidx", "compose", "runtime", "Composable"].map { interner.intern($0) }
        ) != nil

        for context in callComposableContexts.values {
            for lambdaID in context.lambdas {
                if ast.arena.expressionAnnotations(for: lambdaID).contains(where: {
                    ComposePlugin.isComposableAnnotation($0.name, allowShort: hasComposableDef)
                }) {
                    composableLambdas.insert(lambdaID)
                }
            }
        }

        for (callExprID, binding) in sema.bindings.callBindings {
            guard let signature = sema.symbols.functionSignature(for: binding.chosenCallee) else { continue }
            let argExprs: [ExprID]
            switch ast.arena.expr(callExprID) {
            case let .call(_, _, args, _), let .memberCall(_, _, _, args, _),
                 let .safeMemberCall(_, _, _, args, _):
                argExprs = args.map(\.expr)
            default:
                continue
            }

            for (index, argExpr) in argExprs.enumerated() {
                let paramIdx = binding.parameterMapping[index] ?? index
                guard signature.valueParameterSymbols.indices.contains(paramIdx) else { continue }
                let paramSym = signature.valueParameterSymbols[paramIdx]

                var candidateExpr = argExpr
                if ast.arena.isAnonymousFunction(argExpr),
                   case let .blockExpr(stmts, _, _) = ast.arena.expr(argExpr),
                   let anon = stmts.first(where: ast.arena.isAnonymousFunction)
                {
                    candidateExpr = anon
                }

                if sema.disallowComposableCallsParameters.contains(paramSym) {
                    disallowedLambdas.insert(candidateExpr)
                } else if sema.composableFunctionParameters.contains(paramSym) {
                    composableLambdas.insert(candidateExpr)
                }
            }
        }
        return (composableLambdas, disallowedLambdas)
    }
}
