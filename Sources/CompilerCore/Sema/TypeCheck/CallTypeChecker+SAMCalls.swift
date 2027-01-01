
extension CallTypeChecker {
    private func visibleSamScopeCallables(
        named calleeName: InternedString,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        ctx.filterByVisibility(
            ctx.cachedScopeLookup(calleeName).filter { candidate in
                guard let symbol = ctx.cachedSymbol(candidate) else { return false }
                return symbol.kind == .function || symbol.kind == .constructor
            }
        ).visible
    }

    func inferableSamConstructorSymbol(_ exprID: ExprID, ctx: TypeInferenceContext) -> SymbolID? {
        guard let expr = ctx.ast.arena.expr(exprID),
              case let .call(callee, typeArgs, args, _) = expr,
              typeArgs.isEmpty,
              args.count == 1,
              isLambdaOrCallableRefArg(args[0].expr, ast: ctx.ast),
              let qualifiedName = qualifiedCalleePath(for: callee, ast: ctx.ast),
              let calleeName = qualifiedName.last
        else {
            return nil
        }
        var visibleCallables = visibleSamScopeCallables(named: calleeName, ctx: ctx)
        if visibleCallables.isEmpty {
            visibleCallables = ctx.sema.symbols.lookupAll(fqName: [calleeName]).filter { candidate in
                guard let symbol = ctx.sema.symbols.symbol(candidate) else { return false }
                return symbol.kind == .function || symbol.kind == .constructor
            }
        }
        guard visibleCallables.isEmpty else { return nil }
        return samConstructorTarget(named: calleeName, qualifiedName: qualifiedName, ctx: ctx)?.interfaceSymbol
    }

    func samConstructorLambdaArgument(_ exprID: ExprID, ctx: TypeInferenceContext) -> ExprID? {
        guard let expr = ctx.ast.arena.expr(exprID),
              case let .call(_, typeArgs, args, _) = expr,
              typeArgs.isEmpty,
              args.count == 1,
              isLambdaOrCallableRefArg(args[0].expr, ast: ctx.ast),
              inferableSamConstructorSymbol(exprID, ctx: ctx) != nil
        else {
            return nil
        }
        return args[0].expr
    }

    func inferSamConvertedCallExpr(
        _ id: ExprID,
        calleeName: InternedString,
        qualifiedName: [InternedString]? = nil,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID],
        samFactoryCandidates: inout [SymbolID]?,
        inferredNonSamArgTypes: inout [Int: TypeID]
    ) -> TypeID? {
        let samArgIndices = args.enumerated().compactMap { index, argument in
            isLambdaOrCallableRefArg(argument.expr, ast: ctx.ast) ? index : nil
        }
        if samArgIndices.isEmpty {
            return inferSamConstructorFromFunctionValue(
                id, calleeName: calleeName, qualifiedName: qualifiedName, args: args, ctx: ctx, locals: &locals,
                expectedType: expectedType, explicitTypeArgs: explicitTypeArgs
            )
        }
        guard samArgIndices.count == 1 else {
            return nil
        }
        let samArgIndex = samArgIndices[0]
        let samArgExpr = args[samArgIndex].expr

        // Implicit-receiver members take precedence over same-named scope
        // functions and extensions during Kotlin overload resolution. This
        // SAM path only collects scope candidates, so it would let a bundled
        // `Flow<T>.collect(collector: FlowCollector<T>)` extension shadow the
        // source `Flow.collect` member when compiling kotlinx-coroutines
        // (KUU-4265). Abstain whenever a receiver in the implicit tower
        // declares `calleeName`; the ordinary call path merges members first
        // and only retries extensions once every member proves inapplicable.
        let towerHasMember = ctx.implicitReceiverMemberLookupEntries().contains { entry in
            !driver.helpers.collectMemberFunctionCandidates(
                named: calleeName,
                receiverType: ctx.sema.types.makeNonNullable(entry.type),
                sema: ctx.sema,
                interner: ctx.interner
            ).isEmpty
        }
        if towerHasMember {
            return nil
        }

        var visibleCandidates = visibleSamScopeCallables(named: calleeName, ctx: ctx)
        if visibleCandidates.isEmpty {
            visibleCandidates = ctx.filterByVisibility(ctx.sema.symbols.lookupAll(fqName: [calleeName]).filter { candidate in
                guard let symbol = ctx.sema.symbols.symbol(candidate) else {
                    return false
                }
                return symbol.kind == .function || symbol.kind == .constructor
            }).visible
        }
        let hasSamConstructor = samConstructorTarget(
            named: calleeName, qualifiedName: qualifiedName, ctx: ctx
        ) != nil
        if hasSamConstructor {
            let shapes = samFactoryShapes(
                visibleCandidates, calleeName: calleeName, args: args, range: range,
                ctx: ctx, locals: locals, explicitTypeArgs: explicitTypeArgs
            )
            let applicable = visibleCandidates.filter { shapes[$0] != nil }
            if let first = applicable.first, let firstShape = shapes[first] {
                let resolution = ctx.resolver.resolveCall(
                    candidates: applicable,
                    call: CallExpr(
                        range: range, calleeName: calleeName,
                        args: [CallArg.source(args[0], type: firstShape.argumentType, callRange: range, ast: ctx.ast)],
                        explicitTypeArgs: explicitTypeArgs
                    ),
                    expectedType: nil, implicitReceiverType: ctx.implicitReceiverType,
                    candidateArgumentTypes: shapes.mapValues { [0: $0.argumentType] },
                    preferInferredArguments: false, ctx: ctx.sema
                )
                if let diagnostic = resolution.diagnostic {
                    let canRefineReturnType: Bool
                    if diagnostic.code == "KSWIFTK-SEMA-0003",
                       case .lambdaLiteral = ctx.ast.arena.expr(args[0].expr)
                    {
                        canRefineReturnType = samFactoryAllowsReturnTypeRefinement(applicable, shapes: shapes, sema: ctx.sema)
                    } else {
                        canRefineReturnType = false
                    }
                    if !canRefineReturnType {
                        ctx.sema.diagnostics.emit(diagnostic)
                        return ctx.sema.types.errorType
                    }
                }
                samFactoryCandidates = resolution.chosenCallee.map { [$0] } ?? applicable
                return nil
            }
        }
        let samCompatibleCandidates = visibleCandidates.filter { candidate in
            guard !hasSamConstructor,
                  let signature = ctx.sema.symbols.functionSignature(for: candidate),
                  isCallableArityCompatible(signature: signature, argCount: args.count),
                  LeanParser.positionalParameterIndex(samArgIndex, signature: signature) == samArgIndex
            else {
                return false
            }
            return driver.helpers.samFunctionType(for: signature.parameterTypes[samArgIndex], sema: ctx.sema) != nil
        }
        if !samCompatibleCandidates.isEmpty,
           visibleCandidates.contains(where: { candidate in
               guard let signature = ctx.sema.symbols.functionSignature(for: candidate),
                     let parameter = lambdaParameterTypeForArgument(
                         at: samArgIndex, args: args, callRange: range, in: signature, ctx: ctx
                     ),
                     case .functionType = ctx.sema.types.kind(of: parameter)
               else { return false }
               return true
           })
        {
            return nil
        }
        let soleSignature = samCompatibleCandidates.count == 1
            ? ctx.sema.symbols.functionSignature(for: samCompatibleCandidates[0])
            : nil
        if !samCompatibleCandidates.isEmpty {
            for (index, argument) in args.enumerated() where index != samArgIndex {
                let parameterType = soleSignature.flatMap {
                    $0.parameterTypes.indices.contains(index) ? $0.parameterTypes[index] : nil
                }
                inferredNonSamArgTypes[index] = driver.inferExpr(
                    argument.expr, ctx: ctx, locals: &locals, expectedType: parameterType
                )
            }
        }
        let narrowedSamCandidates = narrowSamCandidates(
            samCompatibleCandidates,
            argumentIndices: args.indices,
            inferredNonSamArgTypes: inferredNonSamArgTypes,
            sema: ctx.sema
        )

        if narrowedSamCandidates.count == 1,
           let signature = ctx.sema.symbols.functionSignature(for: narrowedSamCandidates[0])
        {
            let contextualSamExpectedType: TypeID? = {
                guard case .lambdaLiteral = ctx.ast.arena.expr(samArgExpr) else { return nil }
                return lambdaLiteralExpectedType(
                    at: samArgIndex,
                    args: args,
                    callRange: range,
                    candidates: narrowedSamCandidates,
                    explicitTypeArgs: explicitTypeArgs,
                    inferredNonLambdaArgTypes: inferredNonSamArgTypes,
                    resolver: ctx.resolver,
                    sema: ctx.sema,
                    ctx: ctx
                ).type
            }()
            var argTypes: [CallArg] = []
            argTypes.reserveCapacity(args.count)
            for (index, argument) in args.enumerated() {
                let parameterExpectedType = index < signature.parameterTypes.count ? signature.parameterTypes[index] : nil
                let inferredType: TypeID
                if let cachedType = inferredNonSamArgTypes[index] {
                    inferredType = cachedType
                    if soleSignature == nil, let parameterExpectedType {
                        driver.recordExpectedTypeBindings(
                            argument.expr, inferredType: cachedType, expectedType: parameterExpectedType
                        )
                    }
                } else {
                    let isSamArgument = index == samArgIndex && lambdaParameterTypeForArgument(
                        at: index, args: args, callRange: range, in: signature, ctx: ctx
                    ) == parameterExpectedType
                    inferredType = driver.inferExpr(
                        argument.expr, ctx: ctx, locals: &locals,
                        expectedType: contextualSamExpectedType ?? parameterExpectedType,
                        isSamConversionArgument: isSamArgument
                    )
                }
                let resolutionType = ctx.sema.bindings.isSamConversion(argument.expr)
                    ? ctx.sema.bindings.samUnderlyingFunctionType(for: argument.expr) ?? inferredType
                    : inferredType
                argTypes.append(CallArg.source(argument, type: resolutionType, callRange: range, ast: ctx.ast))
            }
            let resolved = ctx.resolver.resolveCall(
                candidates: narrowedSamCandidates,
                call: CallExpr(
                    range: range,
                    calleeName: calleeName,
                    args: argTypes,
                    explicitTypeArgs: explicitTypeArgs
                ),
                expectedType: expectedType,
                implicitReceiverType: ctx.implicitReceiverType,
                ctx: ctx.sema
            )
            if let diagnostic = resolved.diagnostic {
                ctx.sema.diagnostics.emit(diagnostic)
                ctx.sema.bindings.bindExprType(id, type: ctx.sema.types.errorType)
                return ctx.sema.types.errorType
            }
            guard let chosen = resolved.chosenCallee else {
                return nil
            }
            driver.helpers.checkDeprecation(
                for: chosen,
                sema: ctx.sema,
                interner: ctx.interner,
                range: range,
                diagnostics: ctx.sema.diagnostics
            )
            driver.helpers.checkOptIn(
                for: chosen,
                ctx: ctx,
                range: range,
                diagnostics: ctx.sema.diagnostics
            )
            bindResolvedSamLambdaArguments(
                args, chosen: chosen, resolved: resolved, ast: ctx.ast, sema: ctx.sema
            )
            return bindCallAndResolveReturnType(id, chosen: chosen, resolved: resolved, sema: ctx.sema)
        }

        guard args.count == 1 else { return nil }
        return inferSamConstructorCallExpr(
            id,
            calleeName: calleeName,
            qualifiedName: qualifiedName,
            argExpr: samArgExpr,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs
        )
    }

    private func bindResolvedSamLambdaArguments(
        _ args: [CallArgument],
        chosen: SymbolID,
        resolved: ResolvedCall,
        ast: ASTModule,
        sema: SemaModule
    ) {
        guard let signature = sema.symbols.functionSignature(for: chosen) else { return }
        let typeVars = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        for (argumentIndex, argument) in args.enumerated() {
            guard case .lambdaLiteral = ast.arena.expr(argument.expr),
                  sema.bindings.isSamConversion(argument.expr),
                  let parameterIndex = resolved.parameterMapping[argumentIndex],
                  signature.parameterTypes.indices.contains(parameterIndex)
            else {
                continue
            }
            let interfaceType = sema.types.substituteTypeParameters(
                in: signature.parameterTypes[parameterIndex],
                substitution: resolved.substitutedTypeArguments,
                typeVarBySymbol: typeVars
            )
            guard let samFunction = driver.helpers.samFunctionType(for: interfaceType, sema: sema) else {
                continue
            }
            let functionType = sema.types.make(.functionType(samFunction))
            sema.bindings.bindExprType(argument.expr, type: interfaceType)
            sema.bindings.bindSamInterfaceType(argument.expr, type: interfaceType)
            sema.bindings.bindSamUnderlyingFunctionType(argument.expr, type: functionType)
        }
    }

    private func inferSamConstructorFromFunctionValue(
        _ id: ExprID,
        calleeName: InternedString,
        qualifiedName: [InternedString]?,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID]
    ) -> TypeID? {
        guard args.count == 1,
              args[0].label == nil, !args[0].isSpread,
              let target = samConstructorTarget(
                  named: calleeName, qualifiedName: qualifiedName, ctx: ctx
              )
        else { return nil }
        let hasCallable = !visibleSamScopeCallables(named: calleeName, ctx: ctx).isEmpty
        guard !hasCallable else { return nil }

        let argExpr = args[0].expr
        let argType = driver.inferExpr(argExpr, ctx: ctx, locals: &locals)
        guard functionValueMatchesSamInterface(
            argType, interfaceSymbol: target.interfaceSymbol,
            expectedType: expectedType, explicitTypeArgs: explicitTypeArgs, ctx: ctx
        ) else { return nil }
        return inferSamConstructorCallExpr(
            id, calleeName: calleeName, qualifiedName: qualifiedName,
            argExpr: argExpr, ctx: ctx, locals: &locals,
            expectedType: expectedType, explicitTypeArgs: explicitTypeArgs
        )
    }

    private func functionValueMatchesSamInterface(
        _ argType: TypeID,
        interfaceSymbol: SymbolID,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID],
        ctx: TypeInferenceContext
    ) -> Bool {
        guard let probeInterfaceType = samFunctionValueProbeInterfaceType(
            interfaceSymbol, expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs, ctx: ctx
        ), let samFunction = driver.helpers.samFunctionType(
            for: probeInterfaceType, sema: ctx.sema
        ) else {
            return false
        }
        return ctx.sema.types.functionTypeWitness(
            from: argType,
            compatibleWith: ctx.sema.types.make(.functionType(samFunction))
        ) != nil
    }

    private func samFunctionValueProbeInterfaceType(
        _ interfaceSymbol: SymbolID,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID],
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        if let expectedType,
           let expectedClassType = resolveClassType(expectedType, sema: sema),
           expectedClassType.classSymbol == interfaceSymbol
        {
            return expectedType
        }
        let typeParameters = sema.types.nominalTypeParameterSymbols(for: interfaceSymbol)
        guard typeParameters.isEmpty || explicitTypeArgs.count == typeParameters.count else { return nil }
        return sema.types.make(.classType(ClassType(
            classSymbol: interfaceSymbol,
            args: typeParameters.isEmpty ? [] : explicitTypeArgs.map { .invariant($0) },
            nullability: .nonNull
        )))
    }

    private func narrowSamCandidates(
        _ candidates: [SymbolID],
        argumentIndices: Range<Int>,
        inferredNonSamArgTypes: [Int: TypeID],
        sema: SemaModule
    ) -> [SymbolID] {
        guard candidates.count > 1, !inferredNonSamArgTypes.isEmpty else { return candidates }
        let inferredTypes = argumentIndices.compactMap { index in
            inferredNonSamArgTypes[index].map { (index: index, type: $0) }
        }
        var argumentMatches = [UInt8](repeating: 0, count: candidates.count * inferredTypes.count)
        for (candidateIndex, candidate) in candidates.enumerated() {
            guard let signature = sema.symbols.functionSignature(for: candidate) else { continue }
            let rowStart = candidateIndex * inferredTypes.count
            for (argumentOffset, argument) in inferredTypes.enumerated() {
                guard let parameterType = parameterTypeForArgument(at: argument.index, in: signature),
                      sema.types.isSubtype(argument.type, parameterType)
                else { break }
                argumentMatches[rowStart + argumentOffset] = 1
            }
        }
        return LeanParser.narrowedSamCandidateIndices(
            argumentMatches: argumentMatches,
            candidateCount: candidates.count,
            checkedArgumentCount: inferredTypes.count
        ).map { candidates[$0] }
    }

    func isCallableArityCompatible(signature: FunctionSignature, argCount: Int) -> Bool {
        guard argCount >= 0 else { return false }
        return LeanParser.acceptsCallArity(argCount, signature: signature)
    }

    func parameterTypeForArgument(
        at index: Int,
        in signature: FunctionSignature
    ) -> TypeID? {
        LeanParser.positionalParameterIndex(index, signature: signature).map { signature.parameterTypes[$0] }
    }

    func samConstructorTarget(
        named name: InternedString,
        qualifiedName: [InternedString]? = nil,
        ctx: TypeInferenceContext
    ) -> (interfaceSymbol: SymbolID, typeAliasSymbol: SymbolID?)? {
        let sema = ctx.sema
        let isFunInterface: (SymbolID) -> Bool = { candidate in
            guard let symbol = ctx.cachedSymbol(candidate) else { return false }
            return symbol.kind == .interface && symbol.flags.contains(.funInterface)
        }
        func target(in candidates: [SymbolID]) -> (interfaceSymbol: SymbolID, typeAliasSymbol: SymbolID?)? {
            if let interface = candidates.first(where: isFunInterface) {
                return (interface, nil)
            }
            for alias in candidates where ctx.cachedSymbol(alias)?.kind == .typeAlias {
                let typeParameters = sema.symbols.typeAliasTypeParameters(for: alias)
                let typeArgs = typeParameters.map { parameter in
                    TypeArg.invariant(sema.types.make(.typeParam(TypeParamType(symbol: parameter))))
                }
                guard let expanded = driver.helpers.expandTypeAlias(
                    alias,
                    typeArgs: typeArgs,
                    sema: sema,
                    visited: [],
                    depth: 0
                ),
                   case let .classType(classType) = sema.types.kind(of: expanded),
                   classType.nullability == .nonNull,
                   isFunInterface(classType.classSymbol)
                else {
                    continue
                }
                return (classType.classSymbol, alias)
            }
            return nil
        }

        if let qualifiedName, qualifiedName.count > 1 {
            let qualifiedCandidates = ctx.filterByVisibility(sema.symbols.lookupAll(fqName: qualifiedName)).visible
            if let target = target(in: qualifiedCandidates) {
                return target
            }
        }

        let scoped = ctx.filterByVisibility(ctx.cachedScopeLookup(name)).visible
        if let target = target(in: scoped) {
            return target
        }

        let kotlinFQName = [ctx.interner.intern("kotlin"), name]
        let kotlinCandidates = ctx.filterByVisibility(sema.symbols.lookupAll(fqName: kotlinFQName)).visible
        return target(in: kotlinCandidates)
    }

    func inferQualifiedNestedClassifierSamConstruction(
        _ id: ExprID,
        calleeName: InternedString,
        classifierSymbol: SymbolID,
        args: [CallArgument],
        argTypes: [TypeID] = [],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID]
    ) -> TypeID? {
        let argIsFunctionValue = args.count == 1
            && !isLambdaOrCallableRefArg(args[0].expr, ast: ctx.ast)
            && (argTypes.first.map { argType in
                if case .functionType = ctx.sema.types.kind(of: ctx.sema.types.makeNonNullable(argType)) {
                    return true
                }
                return functionValueMatchesSamInterface(
                    argType, interfaceSymbol: classifierSymbol,
                    expectedType: expectedType, explicitTypeArgs: explicitTypeArgs, ctx: ctx
                )
            } ?? false)
        guard args.count == 1,
              args[0].label == nil,
              !args[0].isSpread,
              isLambdaOrCallableRefArg(args[0].expr, ast: ctx.ast) || argIsFunctionValue,
              let classifier = ctx.cachedSymbol(classifierSymbol),
              classifier.kind == .interface,
              classifier.flags.contains(.funInterface),
              samConstructorTarget(
                  named: calleeName,
                  qualifiedName: classifier.fqName,
                  ctx: ctx
              )?.interfaceSymbol == classifierSymbol
        else {
            return nil
        }

        return inferSamConstructorCallExpr(
            id,
            calleeName: calleeName,
            qualifiedName: classifier.fqName,
            argExpr: args[0].expr,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs
        )
    }

    private func inferSamConstructorCallExpr(
        _ id: ExprID,
        calleeName: InternedString,
        qualifiedName: [InternedString]?,
        argExpr: ExprID,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID]
    ) -> TypeID? {
        guard let target = samConstructorTarget(
            named: calleeName, qualifiedName: qualifiedName, ctx: ctx
        ) else {
            return nil
        }
        let interfaceSymID = target.interfaceSymbol
        let sema = ctx.sema
        let interfaceTypeParameters = sema.types.nominalTypeParameterSymbols(for: interfaceSymID)
        let interfaceType: TypeID
        if let aliasSymbol = target.typeAliasSymbol {
            guard let aliasType = samAliasConstructorType(
                aliasSymbol,
                interfaceSymbol: interfaceSymID,
                interfaceTypeParameters: interfaceTypeParameters,
                argExpr: argExpr,
                expectedType: expectedType,
                explicitTypeArgs: explicitTypeArgs,
                ctx: ctx,
                locals: locals
            ) else {
                return nil
            }
            interfaceType = aliasType
        } else {
            // Explicit type arguments that resolve for every interface type
            // parameter leave nothing for lambda-derived inference to fill.
            // Skipping it also keeps the speculative body check inside
            // `inferInterfaceArgsFromLambdaReturnType` from caching error
            // bindings that the real inference pass would then reuse
            // (KUU-4332).
            let explicitArgsFullyDetermineInterface = !explicitTypeArgs.isEmpty
                && explicitTypeArgs.count == interfaceTypeParameters.count
                && interfaceTypeParameters.indices.allSatisfy {
                    resolvedExplicitTypeArgument(at: $0, in: explicitTypeArgs) != nil
                }
            let inferredInterfaceArgs: [TypeArg]
            if explicitArgsFullyDetermineInterface {
                inferredInterfaceArgs = []
            } else if let expectedType,
               let expectedClassType = resolveClassType(expectedType, sema: sema),
               expectedClassType.classSymbol == interfaceSymID
            {
                inferredInterfaceArgs = completeSamInterfaceArguments(
                    expectedClassType.args,
                    interfaceSymbol: interfaceSymID,
                    typeParameters: interfaceTypeParameters,
                    argExpr: argExpr,
                    ctx: ctx,
                    locals: locals
                )
            } else {
                let annotationArgs = inferInterfaceArgsFromLambdaAnnotations(
                    interfaceSymID,
                    typeParameters: interfaceTypeParameters,
                    argExpr: argExpr,
                    ctx: ctx
                )
                if annotationArgs.count == interfaceTypeParameters.count {
                    inferredInterfaceArgs = annotationArgs
                } else if let partialArgs = inferInterfaceArgsFromLambdaReturnType(
                    interfaceSymID,
                    typeParameters: interfaceTypeParameters,
                    argExpr: argExpr,
                    ctx: ctx,
                    locals: locals
                ) {
                    inferredInterfaceArgs = partialArgs.map { $0 ?? .star }
                } else {
                    inferredInterfaceArgs = annotationArgs
                }
            }

            let interfaceArgs: [TypeArg]
            if explicitTypeArgs.isEmpty {
                interfaceArgs = inferredInterfaceArgs
            } else {
                guard explicitTypeArgs.count == interfaceTypeParameters.count else {
                    return nil
                }
                var mergedArgs: [TypeArg] = []
                for index in interfaceTypeParameters.indices {
                    if let explicit = resolvedExplicitTypeArgument(at: index, in: explicitTypeArgs) {
                        mergedArgs.append(.invariant(explicit))
                    } else if inferredInterfaceArgs.indices.contains(index) {
                        mergedArgs.append(inferredInterfaceArgs[index])
                    } else {
                        return nil
                    }
                }
                interfaceArgs = mergedArgs
            }
            interfaceType = sema.types.make(.classType(ClassType(
                classSymbol: interfaceSymID,
                args: interfaceArgs,
                nullability: .nonNull
            )))
        }
        guard let samFT = driver.helpers.samFunctionType(for: interfaceType, sema: sema) else {
            return nil
        }
        let samFTTypeID = sema.types.make(.functionType(samFT))

        // Literals (lambda / callable reference) are checked directly against
        // the interface so their SAM conversion resolves. Produced function
        // values — calls like `::foo.get()` or `(::A)()` — must instead see
        // the SAM member's function type: the interface itself is not their
        // type and would inject an unsatisfiable constraint (KUU-3203).
        let argExpectedType: TypeID = switch ctx.ast.arena.expr(argExpr) {
        case .lambdaLiteral, .callableRef:
            interfaceType
        default:
            samFTTypeID
        }
        // Preserve the nominal expected type and SAM conversion bindings. The
        // explicit adaptation intent is local to this argument inference, not
        // the general call-argument marker shared by the overload solver.
        let actualArgumentType = driver.inferExpr(
            argExpr,
            ctx: ctx,
            locals: &locals,
            expectedType: argExpectedType,
            isSamConversionArgument: true
        )
        // A property reference keeps its actual reflective type when it cannot
        // match the contextual SAM signature. Do not mark a failed adaptation
        // as successful or hide the mismatch behind the constructor's type.
        if sema.bindings.callableRefKind(for: argExpr) == .propertyRef,
           actualArgumentType != sema.types.errorType,
           !sema.types.typeContainsAnyTypeParam(interfaceType),
           !sema.types.typeContainsAnyTypeParam(actualArgumentType),
           actualArgumentType != interfaceType,
           !sema.types.isSubtype(actualArgumentType, samFTTypeID),
           !sema.types.isSubtype(
               actualArgumentType,
               driver.helpers.contextFlattenedFunctionType(samFTTypeID, sema: sema)
           )
        {
            sema.diagnostics.error(
                "KSWIFTK-SEMA-0473", "Argument type mismatch.",
                range: ctx.ast.arena.exprRange(argExpr)
            )
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }

        sema.bindings.markSamConversion(argExpr)
        sema.bindings.bindSamUnderlyingFunctionType(
            argExpr,
            type: sema.bindings.samUnderlyingFunctionType(for: argExpr) ?? samFTTypeID
        )
        sema.bindings.bindSamInterfaceType(argExpr, type: interfaceType)

        sema.bindings.bindExprType(id, type: interfaceType)
        return interfaceType
    }

    private func samAliasConstructorType(
        _ aliasSymbol: SymbolID,
        interfaceSymbol: SymbolID,
        interfaceTypeParameters: [SymbolID],
        argExpr: ExprID,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID],
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let aliasTypeParameters = sema.symbols.typeAliasTypeParameters(for: aliasSymbol)
        guard explicitTypeArgs.isEmpty || explicitTypeArgs.count == aliasTypeParameters.count else {
            return nil
        }
        let aliasTypeArgs: [TypeArg] = if explicitTypeArgs.isEmpty {
            aliasTypeParameters.map { parameter in
                .invariant(sema.types.make(.typeParam(TypeParamType(symbol: parameter))))
            }
        } else {
            explicitTypeArgs.map(TypeArg.invariant)
        }
        guard let expanded = driver.helpers.expandTypeAlias(
            aliasSymbol,
            typeArgs: aliasTypeArgs,
            sema: sema,
            visited: [],
            depth: 0,
            diagnostics: sema.diagnostics
        ),
           case let .classType(templateType) = sema.types.kind(of: expanded),
           templateType.classSymbol == interfaceSymbol,
           templateType.nullability == .nonNull
        else {
            return nil
        }
        if !explicitTypeArgs.isEmpty || aliasTypeParameters.isEmpty {
            return expanded
        }

        var inferredAliasArguments: [TypeID]?
        if let expectedType,
           let expectedClassType = resolveClassType(expectedType, sema: sema),
           expectedClassType.classSymbol == interfaceSymbol
        {
            inferredAliasArguments = inferSamAliasTypeArguments(
                aliasTypeParameters,
                templateArguments: templateType.args,
                actualArguments: expectedClassType.args,
                ctx: ctx
            )
        }
        if inferredAliasArguments == nil {
            let annotationArguments = inferInterfaceArgsFromLambdaAnnotations(
                interfaceSymbol,
                typeParameters: interfaceTypeParameters,
                argExpr: argExpr,
                ctx: ctx
            )
            if annotationArguments.count == interfaceTypeParameters.count {
                inferredAliasArguments = inferSamAliasTypeArguments(
                    aliasTypeParameters,
                    templateArguments: templateType.args,
                    actualArguments: annotationArguments,
                    ctx: ctx
                )
            }
        }
        if inferredAliasArguments == nil,
           let samFunction = driver.helpers.samFunctionType(for: expanded, sema: sema),
           let partialArguments = inferTypeArgumentsFromLambdaReturnType(
               aliasTypeParameters,
               functionType: samFunction,
               argExpr: argExpr,
               ctx: ctx,
               locals: locals
           ),
           partialArguments.allSatisfy({ $0 != nil })
        {
            inferredAliasArguments = partialArguments.compactMap { $0 }
        }
        guard let inferredAliasArguments,
              inferredAliasArguments.count == aliasTypeParameters.count
        else {
            return nil
        }
        return driver.helpers.expandTypeAlias(
            aliasSymbol,
            typeArgs: inferredAliasArguments.map(TypeArg.invariant),
            sema: sema,
            visited: [],
            depth: 0,
            diagnostics: sema.diagnostics
        )
    }

    private func inferSamAliasTypeArguments(
        _ aliasTypeParameters: [SymbolID],
        templateArguments: [TypeArg],
        actualArguments: [TypeArg],
        ctx: TypeInferenceContext
    ) -> [TypeID]? {
        let sema = ctx.sema
        guard !aliasTypeParameters.isEmpty,
              templateArguments.count == actualArguments.count
        else {
            return nil
        }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(aliasTypeParameters)
        let variables = aliasTypeParameters.compactMap { typeVarBySymbol[$0] }
        var constraints: [VariableConstraint] = []
        for (templateArgument, actualArgument) in zip(templateArguments, actualArguments) {
            let templateType: TypeID
            let actualType: TypeID
            switch (templateArgument, actualArgument) {
            case let (.invariant(template), .invariant(actual)),
                 let (.invariant(template), .out(actual)),
                 let (.invariant(template), .in(actual)),
                 let (.out(template), .invariant(actual)),
                 let (.in(template), .invariant(actual)),
                 let (.out(template), .out(actual)),
                 let (.in(template), .in(actual)):
                templateType = template
                actualType = actual
            default:
                return nil
            }
            constraints.append(contentsOf: ctx.resolver.decomposeSubtypeConstraint(
                subtype: templateType,
                supertype: actualType,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: sema.types,
                blameRange: nil
            ))
            constraints.append(contentsOf: ctx.resolver.decomposeSubtypeConstraint(
                subtype: actualType,
                supertype: templateType,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: sema.types,
                blameRange: nil
            ))
        }
        let solution = ConstraintSolver().solve(
            vars: variables,
            constraints: constraints,
            typeSystem: sema.types
        )
        guard solution.isSuccess else {
            return nil
        }
        let inferredArguments = aliasTypeParameters.compactMap { parameter in
            typeVarBySymbol[parameter].flatMap { solution.substitution[$0] }
        }
        guard inferredArguments.count == aliasTypeParameters.count else {
            return nil
        }
        return inferredArguments
    }

    private func completeSamInterfaceArguments(
        _ expectedArgs: [TypeArg],
        interfaceSymbol: SymbolID,
        typeParameters: [SymbolID],
        argExpr: ExprID,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> [TypeArg] {
        guard expectedArgs.contains(where: { arg in
            if case .star = arg { return true }
            return false
        }) else {
            return expectedArgs
        }
        let returnInferred = inferInterfaceArgsFromLambdaReturnType(
            interfaceSymbol,
            typeParameters: typeParameters,
            argExpr: argExpr,
            ctx: ctx,
            locals: locals
        )
        let annotationArgs = inferInterfaceArgsFromLambdaAnnotations(
            interfaceSymbol,
            typeParameters: typeParameters,
            argExpr: argExpr,
            ctx: ctx
        )
        var completed = expectedArgs
        for index in typeParameters.indices where completed.indices.contains(index) {
            guard case .star = completed[index] else { continue }
            if let inferred = returnInferred?[index] {
                completed[index] = inferred
            } else if annotationArgs.indices.contains(index) {
                completed[index] = annotationArgs[index]
            }
        }
        return completed
    }

    private func inferInterfaceArgsFromLambdaAnnotations(
        _ interfaceSymID: SymbolID,
        typeParameters: [SymbolID],
        argExpr: ExprID,
        ctx: TypeInferenceContext
    ) -> [TypeArg] {
        let sema = ctx.sema
        guard !typeParameters.isEmpty,
              let signature = driver.helpers.samMethodSignature(for: interfaceSymID, sema: sema),
              let annotations = driver.exprChecker.resolveLambdaParamAnnotations(
                  argExpr,
                  ctx: ctx,
                  paramCount: signature.parameterTypes.count
              )
        else {
            return []
        }
        var bindings: [SymbolID: TypeID] = [:]
        for (index, parameterType) in signature.parameterTypes.enumerated() {
            guard let annotated = annotations[index],
                  case let .typeParam(typeParam) = sema.types.kind(of: parameterType),
                  bindings[typeParam.symbol] == nil
            else {
                continue
            }
            bindings[typeParam.symbol] = annotated
        }
        let inferredArgs: [TypeArg] = typeParameters.compactMap { bindings[$0].map { .invariant($0) } }
        return inferredArgs.count == typeParameters.count ? inferredArgs : []
    }

    private func inferInterfaceArgsFromLambdaReturnType(
        _ interfaceSymID: SymbolID,
        typeParameters: [SymbolID],
        argExpr: ExprID,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> [TypeArg?]? {
        let sema = ctx.sema
        guard !typeParameters.isEmpty,
              case .lambdaLiteral = ctx.ast.arena.expr(argExpr),
              let signature = driver.helpers.samMethodSignature(for: interfaceSymID, sema: sema),
              typeParameters.contains(where: { sema.types.typeContainsTypeParam(signature.returnType, symbol: $0) })
        else {
            return nil
        }

        let provisionalType = sema.types.make(.classType(ClassType(
            classSymbol: interfaceSymID,
            args: typeParameters.map {
                .invariant(sema.types.make(.typeParam(TypeParamType(symbol: $0))))
            },
            nullability: .nonNull
        )))
        guard let samFunctionType = driver.helpers.samFunctionType(for: provisionalType, sema: sema) else {
            return nil
        }

        return inferTypeArgumentsFromLambdaReturnType(
            typeParameters,
            functionType: samFunctionType,
            argExpr: argExpr,
            ctx: ctx,
            locals: locals
        )?.map { $0.map(TypeArg.invariant) }
    }

    private func inferTypeArgumentsFromLambdaReturnType(
        _ typeParameters: [SymbolID],
        functionType: FunctionType,
        argExpr: ExprID,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> [TypeID?]? {
        let sema = ctx.sema
        guard case let .lambdaLiteral(_, bodyExpr, _, _) = ctx.ast.arena.expr(argExpr) else {
            return nil
        }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(typeParameters)

        let returnProbeType = sema.types.make(.functionType(FunctionType(
            contextReceivers: functionType.contextReceivers,
            receiver: functionType.receiver,
            params: functionType.params,
            returnType: sema.types.nullableAnyType,
            isSuspend: functionType.isSuspend,
            isCallableReference: functionType.isCallableReference,
            nullability: functionType.nullability,
            throws: functionType.throws
        )))
        let checkpoint = sema.diagnostics.checkpoint()
        var probeLocals = locals
        _ = driver.inferExpr(argExpr, ctx: ctx, locals: &probeLocals, expectedType: returnProbeType)
        let bodyType = sema.bindings.exprType(for: bodyExpr)
        sema.diagnostics.rollback(to: checkpoint)
        guard let bodyType, bodyType != sema.types.errorType else {
            return nil
        }

        let constraints = ctx.resolver.decomposeSubtypeConstraint(
            subtype: bodyType,
            supertype: functionType.returnType,
            typeVarBySymbol: typeVarBySymbol,
            typeSystem: sema.types,
            blameRange: ctx.ast.arena.exprRange(bodyExpr)
        )
        let variables = ctx.resolver.usedTypeVariables(from: constraints)
        guard !variables.isEmpty else {
            return nil
        }
        let solution = ConstraintSolver().solve(
            vars: variables,
            constraints: constraints,
            typeSystem: sema.types
        )
        guard solution.isSuccess else {
            return nil
        }

        return typeParameters.map { typeParameter -> TypeID? in
            guard let variable = typeVarBySymbol[typeParameter],
                  let type = solution.substitution[variable],
                  type != sema.types.errorType
            else { return nil }
            return type
        }
    }

}
