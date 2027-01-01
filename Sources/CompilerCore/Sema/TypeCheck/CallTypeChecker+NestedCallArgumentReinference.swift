struct CandidateSpecificNestedCallArgumentTypes {
    let argumentTypesByCandidate: [SymbolID: [Int: TypeID]]
    let expectedTypesByCandidate: [SymbolID: [Int: TypeID]]
    let inapplicableCandidates: Set<SymbolID>
    let deferredNominalExpectedTypesByCandidate: [SymbolID: [Int: TypeID]]
}

extension CallTypeChecker {
    func typeContainsNothingType(_ type: TypeID, sema: SemaModule, depth: Int = 0) -> Bool {
        LeanParser.nestedCallTypeContains(.nothing, in: type, types: sema.types, depth: depth)
    }

    func typeContainsErrorType(_ type: TypeID, sema: SemaModule, depth: Int = 0) -> Bool {
        LeanParser.nestedCallTypeContains(.error, in: type, types: sema.types, depth: depth)
    }

    func containsUnresolvedMemberDiagnostic(
        in expressions: [ExprID],
        ast: ASTModule,
        sema: SemaModule
    ) -> Bool {
        let unresolvedMemberRanges = sema.diagnostics.diagnostics.compactMap { diagnostic -> SourceRange? in
            guard diagnostic.code == "KSWIFTK-SEMA-0024",
                  diagnostic.severity == .error
            else {
                return nil
            }
            return diagnostic.primaryRange
        }
        return expressions.contains { expression in
            guard let expressionRange = ast.arena.exprRange(expression) else {
                return false
            }
            return unresolvedMemberRanges.contains { expressionRange.contains($0) }
        }
    }

    func typeContainsLeakedTypeParameterArgument(_ type: TypeID, sema: SemaModule) -> Bool {
        guard case let .classType(classType) = sema.types.kind(of: type) else {
            return false
        }
        return classType.args.contains { arg in
            switch arg {
            case let .invariant(inner), let .out(inner), let .in(inner):
                if case .typeParam = sema.types.kind(of: inner) { return true }
                return false
            case .star:
                return false
            }
        }
    }

    func nestedCallExpectedTypeRefinesAnyArgument(
        inferred: TypeID,
        expected: TypeID,
        sema: SemaModule
    ) -> Bool {
        guard let refines = LeanParser.nestedCallRefinesAnyArgument(
            inferred: inferred, expected: expected, types: sema.types
        ) else {
            LeanParser.reportUnavailable(sema.diagnostics, at: nil)
            return false
        }
        return refines
    }

    func isInferableNestedCallExpr(_ expr: ExprID, ast: ASTModule) -> Bool {
        guard let argumentExpr = ast.arena.expr(expr) else {
            return false
        }
        switch argumentExpr {
        case let .call(_, typeArgs, _, _):
            return typeArgs.isEmpty
        case let .memberCall(_, _, typeArgs, _, _):
            return typeArgs.isEmpty
        case let .safeMemberCall(_, _, typeArgs, _, _):
            return typeArgs.isEmpty
        default:
            return false
        }
    }

    func isReinferableCallableReferenceExpr(_ expr: ExprID, ast: ASTModule) -> Bool {
        guard case .callableRef = ast.arena.expr(expr) else {
            return false
        }
        return true
    }

    func nestedCallExpectedTypeErasingTypeParameters(
        _ type: TypeID,
        typeVarBySymbol: [SymbolID: TypeVarID],
        ctx: TypeInferenceContext
    ) -> TypeID? {
        guard case let .classType(classType) = ctx.sema.types.kind(of: type) else {
            return nil
        }
        var changed = false
        let erasedArgs = classType.args.map { argument -> TypeArg in
            switch argument {
            case let .invariant(inner), let .out(inner), let .in(inner):
                if ctx.resolver.containsTypeVariable(
                    inner,
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: ctx.sema.types
                ) {
                    changed = true
                    return .star
                }
                return argument
            case .star:
                return argument
            }
        }
        guard changed else { return nil }
        return ctx.sema.types.make(.classType(ClassType(
            classSymbol: classType.classSymbol,
            args: erasedArgs,
            enclosingTypeArgs: classType.enclosingTypeArgs,
            nullability: classType.nullability
        )))
    }

    func isReinferableLinkedHashMapConstructor(_ expr: ExprID, ctx: TypeInferenceContext) -> Bool {
        let knownNames = KnownCompilerNames(interner: ctx.interner)
        guard case let .call(calleeID, typeArgs, arguments, _) = ctx.ast.arena.expr(expr),
              typeArgs.isEmpty,
              arguments.isEmpty,
              case let .nameRef(calleeName, _) = ctx.ast.arena.expr(calleeID),
              calleeName == knownNames.linkedHashMap
        else {
            return false
        }
        let linkedHashMapFQName = ["kotlin", "collections", "LinkedHashMap"].map(ctx.interner.intern)
        guard let linkedHashMapSymbol = ctx.sema.symbols.lookup(fqName: linkedHashMapFQName) else {
            return false
        }
        let scopeClass = ctx.cachedScopeLookup(calleeName).first(where: {
            ctx.cachedSymbol($0)?.kind == .class
        })
        guard scopeClass == linkedHashMapSymbol else {
            return false
        }
        return true
    }

    func parameterIndexForCallArgument(
        at index: Int,
        label: InternedString?,
        in signature: FunctionSignature,
        sema: SemaModule
    ) -> Int? {
        if let label {
            for (parameterIndex, parameterSymbol) in signature.valueParameterSymbols.enumerated()
            where sema.symbols.symbol(parameterSymbol)?.name == label {
                return parameterIndex
            }
            return nil
        }
        // A vararg claims every positional argument from its own index on:
        // parameters declared after it are reachable only by name, so an
        // index that still falls inside `parameterTypes` belongs to the
        // vararg, not to that later parameter (KUU-4449).
        if let varargIndex = signature.valueParameterIsVararg.firstIndex(of: true),
           index >= varargIndex,
           varargIndex < signature.parameterTypes.count
        {
            return varargIndex
        }
        if index >= 0, index < signature.parameterTypes.count {
            return index
        }
        return nil
    }

    func candidateSpecificNestedCallArgumentTypes(
        candidates: [SymbolID],
        args: [CallArgument],
        originalArgumentTypes: [TypeID],
        fixedFunctionArguments: [Int: FixedFunctionArgument] = [:],
        originalExpectedTypeOverrides: [Int: TypeID],
        explicitTypeArgs: [TypeID],
        implicitReceiverType: TypeID?,
        callRange: SourceRange,
        lambdaLiteralIndices: Set<Int>,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> CandidateSpecificNestedCallArgumentTypes? {
        guard !candidates.isEmpty else {
            return nil
        }
        let callableReferenceIndices = Set(args.indices.filter { index in
            !lambdaLiteralIndices.contains(index)
                && !args[index].isSpread
                && isReinferableCallableReferenceExpr(args[index].expr, ast: ctx.ast)
        })
        let ordinaryNestedArgumentIndices = args.indices.filter { index in
            !lambdaLiteralIndices.contains(index)
                && !args[index].isSpread
                && (isInferableNestedCallExpr(args[index].expr, ast: ctx.ast)
                    || callableReferenceIndices.contains(index))
        }
        // Numeric retries retain the ordinary multi-candidate applicability
        // path; mixed function branches remain confined to a single candidate.
        let multiCandidateLiteralConditional = candidates.count > 1
            && implicitReceiverType == nil && ctx.implicitReceiverType == nil
            && ctx.builderInference == nil && explicitTypeArgs.isEmpty
            && !args.contains(where: \.isTrailingLambda)
        enum ConditionalRetryShape {
            case integerLiterals(ExprID, ExprID)
            case functionBranch(fixedType: TypeID, lambdaArity: Int)
        }
        func conditionalRetryShape(at index: Int) -> ConditionalRetryShape? {
            guard originalArgumentTypes.indices.contains(index),
                  case let .ifExpr(condition, thenExpr, elseExpr?, _) = ctx.ast.arena.expr(args[index].expr),
                  ctx.sema.bindings.exprType(for: condition) == ctx.sema.types.booleanType
            else { return nil }
            if originalArgumentTypes[index] == ctx.sema.types.intType,
               isContextualizableIntegerLiteral(thenExpr, ast: ctx.ast),
               isContextualizableIntegerLiteral(elseExpr, ast: ctx.ast) {
                return .integerLiterals(thenExpr, elseExpr)
            }
            // The mixed callback retry must not run a provisional body in
            // a live builder inference session.
            guard candidates.count == 1, ctx.builderInference == nil else { return nil }
            for (fixed, lambda) in [(thenExpr, elseExpr), (elseExpr, thenExpr)] {
                guard case let .nameRef(name, _) = ctx.ast.arena.expr(fixed),
                      let local = locals[name], local.isInitialized, !local.isMutable,
                      ctx.sema.bindings.identifierSymbol(for: fixed) == local.symbol,
                      ctx.sema.bindings.exprType(for: fixed) == local.type,
                      case let .functionType(function) = ctx.sema.types.kind(of: local.type),
                      function.receiver == nil, function.contextReceivers.isEmpty,
                      !function.isSuspend, function.nullability == .nonNull,
                      !ctx.sema.types.typeContainsAnyTypeParam(local.type),
                      case let .lambdaLiteral(parameters, _, _, _) = ctx.ast.arena.expr(lambda),
                      !parameters.isEmpty,
                      ctx.ast.arena.lambdaParamTypeRefs(for: lambda)?.contains(where: { $0 != nil }) != true
                else { continue }
                return .functionBranch(fixedType: local.type, lambdaArity: parameters.count)
            }
            return nil
        }
        let conditionalRetries: [(index: Int, shape: ConditionalRetryShape)] = {
            guard (candidates.count == 1 || multiCandidateLiteralConditional),
                  ordinaryNestedArgumentIndices.isEmpty, lambdaLiteralIndices.isEmpty,
                  !args.contains(where: \.isSpread) else { return [] }
            return args.indices.compactMap { index in
                conditionalRetryShape(at: index).map { (index, $0) }
            }
        }()
        // Preserve the existing numeric retry when a call also contains a
        // mixed callback conditional; do not make the new shape compete.
        let literalRetries = conditionalRetries.filter {
            if case .integerLiterals = $0.shape { return true }
            return false
        }
        let selectedRetries = literalRetries.isEmpty ? conditionalRetries : literalRetries
        let conditionalRetry = selectedRetries.count == 1 ? selectedRetries.first : nil
        let conditionalIndex = conditionalRetry?.index
        let nestedArgumentIndices = ordinaryNestedArgumentIndices + (conditionalIndex.map { [$0] } ?? [])
        guard !nestedArgumentIndices.isEmpty else {
            return nil
        }
        // Some recovery paths return a concrete-looking type while reporting
        // an error in a nested argument (for example, a generic factory whose
        // callback lacks context). Such a result is not evidence for solving
        // the enclosing call's type variables. Retry it using the receiver,
        // explicit type arguments and the other, successfully inferred slots.
        let provisionalErrorRanges = ctx.sema.diagnostics.diagnostics.compactMap { diagnostic -> SourceRange? in
            diagnostic.severity == .error ? diagnostic.primaryRange : nil
        }
        let erroneousNestedArgumentIndices = Set(nestedArgumentIndices.filter { index in
            guard let range = ctx.ast.arena.exprRange(args[index].expr) else { return false }
            return provisionalErrorRanges.contains(where: range.contains)
        })
        if let conditionalIndex, erroneousNestedArgumentIndices.contains(conditionalIndex) {
            return nil
        }
        // Even an unresolved generic result can prove its nominal family.
        // Only use a uniquely identified nested declaration: conflicting
        // contextual expectations must not choose an arbitrary nested callee.
        var nominalNestedResults: [Int: SymbolID] = [:]
        for index in erroneousNestedArgumentIndices.sorted() {
            if let evidence = partiallyInferredNestedCallType(
                args[index].expr, ctx: ctx, requireUniqueCandidate: true
            ), !evidence.unboundTypeVarBySymbol.isEmpty,
               let nominal = resolveClassType(evidence.type, sema: ctx.sema) {
                nominalNestedResults[index] = nominal.classSymbol
            }
        }
        func isUnusableEvidence(_ type: TypeID) -> Bool {
            type == ctx.sema.types.errorType
                || typeContainsErrorType(type, sema: ctx.sema)
                || typeContainsNothingType(type, sema: ctx.sema)
                || typeContainsLeakedTypeParameterArgument(type, sema: ctx.sema)
        }
        var expectedTypesByCandidate: [SymbolID: [Int: TypeID]] = [:]
        var erasedExpectedIndicesByCandidate: [SymbolID: Set<Int>] = [:]
        var inapplicableCandidates: Set<SymbolID> = []
        var familyFilteredArgumentIndices: Set<Int> = []
        for candidate in candidates {
            guard let signature = ctx.sema.symbols.functionSignature(for: candidate) else {
                return nil
            }
            // Keep the provisional slot lookup for incomplete/error recovery, but
            // when the whole call maps, contextual inference must use the same
            // value slots as resolution (in particular after a named vararg).
            let callMapping = signature.contextParameterSymbols.isEmpty
                ? parameterMappingForCallArguments(args, in: signature, callRange: callRange, ctx: ctx)
                : nil
            if conditionalIndex != nil, multiCandidateLiteralConditional {
                guard ctx.sema.symbols.symbol(candidate)?.kind == .function,
                      signature.receiverType == nil,
                      signature.classTypeParameterCount == 0,
                      signature.contextParameterSymbols.isEmpty,
                      !signature.valueParameterIsVararg.contains(true),
                      callMapping?.count == args.count
                else { return nil }
            }
            func provisionalParameterIndex(at index: Int) -> Int? {
                parameterIndexForCallArgument(at: index, label: args[index].label, in: signature, sema: ctx.sema)
            }
            func candidateParameterIndex(at index: Int) -> Int? {
                if let callMapping { return callMapping[index] }
                return provisionalParameterIndex(at: index)
            }
            let typeVarBySymbol = ctx.sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            func containsOpenTypeVariable(_ type: TypeID) -> Bool {
                ctx.resolver.containsTypeVariable(
                    type, typeVarBySymbol: typeVarBySymbol, typeSystem: ctx.sema.types
                )
            }

            var knownArgumentTypes: [Int: TypeID] = [:]
            var parameterIndexByArgumentIndex: [Int: Int] = [:]
            for index in args.indices
            where !lambdaLiteralIndices.contains(index) && !callableReferenceIndices.contains(index)
                && index != conditionalIndex {
                guard !erroneousNestedArgumentIndices.contains(index),
                      originalArgumentTypes.indices.contains(index),
                      let parameterIndex = candidateParameterIndex(at: index)
                else {
                    continue
                }
                let argumentType = originalArgumentTypes[index]
                guard !isUnusableEvidence(argumentType) else {
                    continue
                }
                knownArgumentTypes[parameterIndex] = argumentType
                parameterIndexByArgumentIndex[index] = parameterIndex
            }
            let explicitOffset = ctx.sema.symbols.symbol(candidate)?.kind == .constructor
                ? 0 : signature.classTypeParameterCount
            let explicitSubstitution = explicitTypeArgs.enumerated().reduce(into: [TypeVarID: TypeID]()) { result, entry in
                let (index, typeArgument) = entry
                let signatureIndex = explicitOffset + index
                guard typeArgument != TypeID.invalid,
                      signature.typeParameterSymbols.indices.contains(signatureIndex),
                      let variable = typeVarBySymbol[signature.typeParameterSymbols[signatureIndex]]
                else {
                    return
                }
                result[variable] = typeArgument
            }
            func candidateSubstitution(using arguments: [Int: TypeID]) -> [TypeVarID: TypeID] {
                ctx.resolver.probeArgumentTypeSubstitution(
                    signature: signature,
                    typeVarBySymbol: typeVarBySymbol,
                    knownArgumentTypes: arguments,
                    typeSystem: ctx.sema.types,
                    implicitReceiverType: implicitReceiverType
                ).merging(explicitSubstitution) { _, explicit in explicit }
            }
            let substitution = candidateSubstitution(using: knownArgumentTypes)

            var candidateExpectedTypes: [Int: TypeID] = [:]
            var candidateCannotMapArgument = false
            for index in nestedArgumentIndices {
                guard let parameterIndex = candidateParameterIndex(at: index), parameterIndex < signature.parameterTypes.count else {
                    // The argument binds no parameter of this overload —
                    // e.g. a `maxOf(a, b)` overload next to
                    // `maxOf(a, b, comparator)`, where the trailing
                    // `compareBy` argument has no slot. That makes only the
                    // candidate inapplicable; abandoning the whole
                    // reinference would keep sibling overloads that do take
                    // the argument from ever seeing their expected type
                    // (KUU-4449).
                    candidateCannotMapArgument = true
                    break
                }
                let expectedType: TypeID
                let rawParameterType = contextualCallArgumentType(
                    args[index], parameterIndex: parameterIndex, in: signature, ctx: ctx
                )
                if index == conditionalIndex, let conditionalRetry {
                    guard let rawParameterType, containsOpenTypeVariable(rawParameterType),
                          callMapping?[index] == parameterIndex,
                          !signature.valueParameterIsVararg.indices.contains(parameterIndex)
                              || !signature.valueParameterIsVararg[parameterIndex]
                    else { return nil }
                    let expected: TypeID
                    switch conditionalRetry.shape {
                    case let .integerLiterals(thenExpr, elseExpr):
                        guard case let .typeParam(parameter) = ctx.sema.types.kind(of: rawParameterType),
                              knownArgumentTypes.keys.contains(where: { sibling in
                                  ctx.sema.types.typeContainsTypeParam(
                                      signature.parameterTypes[sibling], symbol: parameter.symbol
                                  )
                              })
                        else { return nil }
                        if multiCandidateLiteralConditional {
                            guard let callMapping, parameter.capture == nil,
                                  parameter.nullability == .nonNull,
                                  let fixed = fixedSiblingNumericConditionalType(
                                      index: index, args: args, signature: signature,
                                      mapping: callMapping, conditionalParameterType: rawParameterType,
                                      parameter: parameter,
                                      inferredNonLambdaArgTypes: Dictionary(
                                          uniqueKeysWithValues: originalArgumentTypes.enumerated().map { ($0.offset, $0.element) }
                                      ),
                                      fixedFunctionArguments: fixedFunctionArguments,
                                      callRange: callRange, ctx: ctx
                                  )
                            else { return nil }
                            expected = fixed
                        } else {
                            expected = ctx.sema.types.substituteTypeParameters(
                                in: rawParameterType, substitution: substitution, typeVarBySymbol: typeVarBySymbol
                            )
                        }
                        // Keep the original numeric fit and concrete expectation checks.
                        guard !containsOpenTypeVariable(expected),
                              integerLiteralFitsParameter(thenExpr, parameterType: expected, ctx: ctx),
                              integerLiteralFitsParameter(elseExpr, parameterType: expected, ctx: ctx)
                        else { return nil }
                    case let .functionBranch(fixedType, lambdaArity):
                        expected = ctx.sema.types.substituteTypeParameters(
                            in: rawParameterType, substitution: substitution, typeVarBySymbol: typeVarBySymbol
                        )
                        guard !containsOpenTypeVariable(expected) else { return nil }
                        // The sibling slots (not the under-contextualized
                        // conditional itself) must determine the callback.
                        // A fixed local branch must already conform, so a
                        // retry cannot coerce an incompatible value branch.
                        guard case .functionType = ctx.sema.types.kind(of: rawParameterType),
                              case let .functionType(function) = ctx.sema.types.kind(of: expected),
                              expected != originalArgumentTypes[index],
                              function.receiver == nil, function.contextReceivers.isEmpty,
                              !function.isSuspend, function.nullability == .nonNull,
                              function.params.count == lambdaArity,
                              function.returnType != ctx.sema.types.unitType,
                              !isUnusableEvidence(expected),
                              !ctx.sema.types.typeContainsAnyTypeParam(expected),
                              ctx.sema.types.isSubtype(fixedType, expected),
                              parameterIndexByArgumentIndex.count == args.count - 1,
                              parameterIndexByArgumentIndex.contains(where: { argument, sibling in
                                  guard let type = knownArgumentTypes[sibling],
                                        !ctx.sema.types.typeContainsAnyTypeParam(type),
                                        !isContextualizableIntegerLiteral(args[argument].expr, ast: ctx.ast),
                                        !isContextualizableUnsignedIntegerLiteral(args[argument].expr, ast: ctx.ast)
                                  else { return false }
                                  if case .nullLiteral = ctx.ast.arena.expr(args[argument].expr) {
                                      return false
                                  }
                                  return signature.typeParameterSymbols.contains(where: { parameter in
                                      ctx.sema.types.typeContainsTypeParam(rawParameterType, symbol: parameter)
                                          && ctx.sema.types.typeContainsTypeParam(
                                              signature.parameterTypes[sibling], symbol: parameter
                                          )
                                  })
                              })
                        else { return nil }
                    }
                    candidateExpectedTypes[index] = expected
                    continue
                }
                if let resultNominal = nominalNestedResults[index],
                   let rawParameterType, ctx.sema.types.makeNonNullable(rawParameterType) != ctx.sema.types.anyType,
                   let parameterNominal = resolveClassType(rawParameterType, sema: ctx.sema),
                   resultNominal != parameterNominal.classSymbol,
                   !ctx.sema.types.isNominalSubtypeSymbol(resultNominal, of: parameterNominal.classSymbol)
                {
                    // No substitution of the nested call's type arguments
                    // can turn this nominal result into an unrelated family.
                    // Do not let the later erased-probe recovery keep it viable.
                    familyFilteredArgumentIndices.insert(index)
                    candidateCannotMapArgument = true
                    break
                }
                // First-pass contextual hints can still contain the
                // candidate's uninferred variables. If that attempt emitted
                // an error, prefer the selected candidate's actual parameter
                // specialized from the successfully inferred sibling slots.
                if !erroneousNestedArgumentIndices.contains(index),
                   parameterIndex == provisionalParameterIndex(at: index),
                   let existingOverride = originalExpectedTypeOverrides[index] {
                    expectedType = existingOverride
                } else if let parameterType = rawParameterType {
                    expectedType = ctx.sema.types.substituteTypeParameters(
                        in: parameterType,
                        substitution: substitution,
                        typeVarBySymbol: typeVarBySymbol
                    )
                } else {
                    return nil
                }
                guard expectedType != ctx.sema.types.errorType else {
                    return nil
                }
                var candidateExpectedType = expectedType
                var expectedTypeWasErased = false
                // The argument's own provisional type can poison the shared
                // substitution: `Comparator<Any> <: Comparator<in T>` only
                // proves `T <: Any`, which conflicts once a sibling argument
                // binds T to a nullable element — the whole substitution then
                // comes back empty and the expected type keeps the variable.
                // A nested call's expected type should come from the enclosing
                // context, not from the result it is about to replace, so
                // re-derive it without that self-evidence before resorting to
                // erasure or a bail-out.
                if containsOpenTypeVariable(candidateExpectedType),
                   let ownParameterIndex = parameterIndexByArgumentIndex[index],
                    knownArgumentTypes[ownParameterIndex] != nil,
                    let parameterType = contextualCallArgumentType(
                        args[index], parameterIndex: parameterIndex, in: signature, ctx: ctx
                    )
                {
                    var reducedKnownArgumentTypes = knownArgumentTypes
                    reducedKnownArgumentTypes[ownParameterIndex] = nil
                    let reducedSubstitution = candidateSubstitution(using: reducedKnownArgumentTypes)
                    let reducedExpectedType = ctx.sema.types.substituteTypeParameters(
                        in: parameterType,
                        substitution: reducedSubstitution,
                        typeVarBySymbol: typeVarBySymbol
                    )
                    if !containsOpenTypeVariable(reducedExpectedType) {
                        candidateExpectedType = reducedExpectedType
                    }
                }
                let functionTypeVarBySymbol = ctx.sema.types.makeTypeVarBySymbol(
                    Array(signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount))
                )
                if ctx.resolver.containsTypeVariable(
                    candidateExpectedType,
                    typeVarBySymbol: functionTypeVarBySymbol,
                    typeSystem: ctx.sema.types
                ), let erasedExpectedType = nestedCallExpectedTypeErasingTypeParameters(
                    candidateExpectedType,
                    typeVarBySymbol: functionTypeVarBySymbol,
                    ctx: ctx
                ) {
                    candidateExpectedType = erasedExpectedType
                    expectedTypeWasErased = true
                }
                let expectedTypeNeedsBound = containsOpenTypeVariable(candidateExpectedType)
                    || candidateExpectedType == ctx.sema.types.anyType
                    || candidateExpectedType == ctx.sema.types.nullableAnyType
                if expectedTypeNeedsBound, let rawParameterType,
                   let boundExpectedType = deferredArgumentExpectedType(
                       parameterType: rawParameterType,
                       argumentType: originalArgumentTypes[index],
                       argumentExpr: args[index].expr,
                       signature: signature,
                       partialSubstitution: substitution,
                       typeVarBySymbol: typeVarBySymbol,
                       allowPrimitiveErrorContext: false,
                       ctx: ctx
                   ),
                   !containsOpenTypeVariable(boundExpectedType)
                {
                    candidateExpectedType = boundExpectedType
                }
                guard !containsOpenTypeVariable(candidateExpectedType) else {
                    if callableReferenceIndices.contains(index) {
                        continue
                    }
                    return nil
                }
                candidateExpectedTypes[index] = candidateExpectedType
                if expectedTypeWasErased {
                    erasedExpectedIndicesByCandidate[candidate, default: []].insert(index)
                }
            }
            if candidateCannotMapArgument {
                inapplicableCandidates.insert(candidate)
                continue
            }
            expectedTypesByCandidate[candidate] = candidateExpectedTypes
        }

        let unresolvedNestedArgumentIndices = Set(nestedArgumentIndices.filter { index in
            guard originalArgumentTypes.indices.contains(index) else { return false }
            let argumentType = originalArgumentTypes[index]
            return erroneousNestedArgumentIndices.contains(index) || isUnusableEvidence(argumentType)
        })
        let distinctExpectationIndices = Set(nestedArgumentIndices.filter { index in
            var firstType: TypeID?
            for candidate in candidates {
                guard let type = expectedTypesByCandidate[candidate]?[index] else { continue }
                if let firstType {
                    if firstType != type { return true }
                } else {
                    firstType = type
                }
            }
            return false
        })
        // A nested call can also *resolve too loosely*: `compareBy { -it }`'s
        // selector is the only use of its `T`, so with no expected type the
        // argument collapses to `Comparator<Any>` — still a valid substitution
        // for the parameter's `Comparator<in Int>`, but materializing a
        // comparator over `Any` traps at runtime. A candidate parameter that
        // proves the same slot concretely therefore joins the probe below as a
        // retry-only hint: a failed refined probe keeps the first-pass result
        // instead of disqualifying the candidate.
        if let conditionalIndex, multiCandidateLiteralConditional,
           !distinctExpectationIndices.contains(conditionalIndex) {
            return nil
        }
        var degradedExpectedIndicesByCandidate: [SymbolID: Set<Int>] = [:]
        for index in nestedArgumentIndices
        where !unresolvedNestedArgumentIndices.contains(index)
            && !distinctExpectationIndices.contains(index)
        {
            guard originalArgumentTypes.indices.contains(index) else {
                continue
            }
            for candidate in candidates {
                guard let expectedType = expectedTypesByCandidate[candidate]?[index],
                      nestedCallExpectedTypeRefinesAnyArgument(
                          inferred: originalArgumentTypes[index],
                          expected: expectedType,
                          sema: ctx.sema
                      )
                else {
                    continue
                }
                degradedExpectedIndicesByCandidate[candidate, default: []].insert(index)
            }
        }
        if let conditionalIndex {
            // Each is a retry-only hint: if rechecking the conditional fails,
            // keep its original type and let ordinary resolution diagnose it.
            for candidate in candidates {
                degradedExpectedIndicesByCandidate[candidate, default: []].insert(conditionalIndex)
            }
        }
        guard !unresolvedNestedArgumentIndices.isEmpty
            || !distinctExpectationIndices.isEmpty
            || !degradedExpectedIndicesByCandidate.isEmpty
        else {
            return nil
        }

        var argumentTypesByCandidate: [SymbolID: [Int: TypeID]] = [:]
        var deferredNominalExpectedTypesByCandidate: [SymbolID: [Int: TypeID]] = [:]
        for candidate in candidates where !inapplicableCandidates.contains(candidate) {
            guard let candidateExpectedTypes = expectedTypesByCandidate[candidate] else {
                return nil
            }
            var candidateArgumentTypes: [Int: TypeID] = [:]
            var candidateIsInapplicable = false
            for index in nestedArgumentIndices {
                guard let expectedType = candidateExpectedTypes[index] else {
                    if callableReferenceIndices.contains(index) {
                        continue
                    }
                    return nil
                }
                // A family-filtered argument may still require the selected
                // outer declaration's solved type arguments rather than this
                // provisional star-erased contextual hint.
                if familyFilteredArgumentIndices.contains(index),
                   erasedExpectedIndicesByCandidate[candidate]?.contains(index) == true
                {
                    deferredNominalExpectedTypesByCandidate[candidate, default: [:]][index] = expectedType
                }
                // Remove the first-pass errors before measuring this
                // candidate: diagnostic deduplication otherwise hides an
                // identical error emitted by the speculative re-inference.
                // Restore them after rolling back the speculative diagnostics.
                let removedDiagnostics = ctx.ast.arena.exprRange(args[index].expr).map {
                    ctx.sema.diagnostics.removeErrorDiagnostics(containedIn: $0)
                } ?? []
                let checkpoint = ctx.sema.diagnostics.checkpoint()
                var candidateLocals = locals
                var probeContext = ctx
                probeContext.callArgumentExprBeingInferred = args[index].expr
                if callableReferenceIndices.contains(index) {
                    probeContext.isCallableReferenceArgument = true
                }
                let argumentType = driver.inferExpr(
                    args[index].expr,
                    ctx: probeContext,
                    locals: &candidateLocals,
                    expectedType: expectedType
                )
                let emittedError = ctx.sema.diagnostics.diagnostics.dropFirst(checkpoint).contains {
                    $0.severity == .error
                }
                ctx.sema.diagnostics.rollback(to: checkpoint)
                removedDiagnostics.forEach { ctx.sema.diagnostics.emit($0) }
                guard !emittedError,
                      argumentType != ctx.sema.types.errorType,
                      !typeContainsErrorType(argumentType, sema: ctx.sema)
                else {
                    if erasedExpectedIndicesByCandidate[candidate]?.contains(index) == true
                        || degradedExpectedIndicesByCandidate[candidate]?.contains(index) == true
                    {
                        expectedTypesByCandidate[candidate]?.removeValue(forKey: index)
                        continue
                    }
                    candidateIsInapplicable = true
                    break
                }
                candidateArgumentTypes[index] = argumentType
            }
            if candidateIsInapplicable {
                inapplicableCandidates.insert(candidate)
            } else {
                argumentTypesByCandidate[candidate] = candidateArgumentTypes
            }

            // Candidate probes mutate expression and call bindings. Restore the
            // first-pass state before probing another candidate; the selected
            // candidate is re-inferred with its own context after resolution.
            for restoreIndex in nestedArgumentIndices {
                let checkpoint = ctx.sema.diagnostics.checkpoint()
                var restoreLocals = locals
                var restoreContext = ctx
                restoreContext.callArgumentExprBeingInferred = args[restoreIndex].expr
                _ = driver.inferExpr(
                    args[restoreIndex].expr,
                    ctx: restoreContext,
                    locals: &restoreLocals,
                    expectedType: originalExpectedTypeOverrides[restoreIndex]
                )
                ctx.sema.diagnostics.rollback(to: checkpoint)
            }
        }

        return CandidateSpecificNestedCallArgumentTypes(
            argumentTypesByCandidate: argumentTypesByCandidate,
            expectedTypesByCandidate: expectedTypesByCandidate,
            inapplicableCandidates: inapplicableCandidates,
            deferredNominalExpectedTypesByCandidate: deferredNominalExpectedTypesByCandidate
        )
    }

    /// Complete contextual expectations for a uniquely shaped nested argument
    /// from the already selected ordinary overload. An erased speculative
    /// failure must not leave an error-typed/unbound expression after the
    /// outer call succeeds. Reuse the resolver's actual substitution, not a
    /// separate inferred solution.
    func selectedNestedCallExpectedTypes(
        _ evidence: CandidateSpecificNestedCallArgumentTypes?,
        resolved: ResolvedCall,
        args: [CallArgument],
        ctx: TypeInferenceContext
    ) -> [Int: TypeID] {
        guard let chosen = resolved.chosenCallee else { return [:] }
        var expectedTypes = evidence?.expectedTypesByCandidate[chosen] ?? [:]
        guard let deferred = evidence?.deferredNominalExpectedTypesByCandidate[chosen],
              let signature = ctx.sema.symbols.functionSignature(for: chosen)
        else { return expectedTypes }
        let variables = ctx.sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        for (index, provisionalType) in deferred {
            // If context remains unavailable, recheck the original failed
            // erased hint so that its diagnostic cannot be silently discarded.
            expectedTypes[index] = provisionalType
            guard args.indices.contains(index),
                  let parameterIndex = resolved.parameterMapping[index],
                  let raw = contextualCallArgumentType(
                      args[index], parameterIndex: parameterIndex, in: signature, ctx: ctx
                  )
            else { continue }
            let specialized = ctx.sema.types.substituteTypeParameters(
                in: raw, substitution: resolved.substitutedTypeArguments, typeVarBySymbol: variables
            )
            guard !typeContainsErrorType(specialized, sema: ctx.sema),
                  !ctx.resolver.containsTypeVariable(specialized, typeVarBySymbol: variables, typeSystem: ctx.sema.types)
            else { continue }
            expectedTypes[index] = specialized
        }
        return expectedTypes
    }

    /// First-pass errors are owned by the selected candidate's recheck,
    /// not by merely viable probes. Remove them before recording the baseline:
    /// deduplication would otherwise hide a repeated error, and counting
    /// diagnostics before removal can hide even a distinct newly emitted error.
    func recheckSelectedNestedArgumentDiagnostics(
        in argumentRange: SourceRange?,
        sema: SemaModule,
        firstPassErrors: Set<Diagnostic>? = nil,
        infer: () -> TypeID
    ) {
        let rangeErrors = argumentRange.map { sema.diagnostics.removeErrorDiagnostics(containedIn: $0) } ?? []
        let removed = rangeErrors.filter { diagnostic in
            guard let firstPassErrors else { return true }
            guard firstPassErrors.contains(diagnostic) else {
                sema.diagnostics.emit(diagnostic)
                return false
            }
            return true
        }
        let baselineErrors = Set(sema.diagnostics.diagnostics.filter { $0.severity == .error })
        let type = infer()
        let emittedError = sema.diagnostics.diagnostics.contains {
            $0.severity == .error && !baselineErrors.contains($0)
        }
        if type == sema.types.errorType || typeContainsErrorType(type, sema: sema) || emittedError {
            removed.forEach { sema.diagnostics.emit($0) }
        }
    }

    func concreteNestedCallExpectedType(
        originalArgumentType: TypeID,
        boundType: TypeID,
        sema: SemaModule,
        nestedCallExpr: ExprID? = nil,
        ctx: TypeInferenceContext? = nil
    ) -> TypeID? {
        let plan = LeanParser.concreteNestedCallExpectedTypePlan(
            original: originalArgumentType, bound: boundType, types: sema.types
        ) {
            guard let nestedCallExpr, let ctx else { return false }
            return isReinferableLinkedHashMapConstructor(nestedCallExpr, ctx: ctx)
        }
        let originalClassSymbol: SymbolID
        let originalNullability: Nullability
        let candidateArgs: [TypeArg]
        switch plan {
        case let .original(arguments):
            guard case let .classType(originalClassType) = sema.types.kind(of: originalArgumentType) else {
                preconditionFailure("Lean selected a non-nominal original nested call type")
            }
            originalClassSymbol = originalClassType.classSymbol
            originalNullability = originalClassType.nullability
            candidateArgs = arguments
        case let .linkedHashMap(arguments):
            guard let ctx,
                  let linkedHashMapSymbol = sema.symbols.lookup(fqName: [
                      ctx.interner.intern("kotlin"),
                      ctx.interner.intern("collections"),
                      ctx.interner.intern("LinkedHashMap"),
                  ])
            else { return nil }
            originalClassSymbol = linkedHashMapSymbol
            originalNullability = .nonNull
            candidateArgs = arguments
        case .noCandidate:
            // An unresolved constructor has no concrete result for the normal
            // refinement plan to specialize. A visible generic constructor
            // that can produce a subtype of the known bound can try that
            // bound directly; its arguments are still checked during retry.
            if let nestedCallExpr, let ctx,
               nestedConstructorCanUseNominalBound(
                   nestedCallExpr, originalType: originalArgumentType, boundType: boundType, ctx: ctx
               ) {
                return boundType
            }
            return nil
        case .unavailable:
            LeanParser.reportUnavailable(sema.diagnostics, at: nil)
            return nil
        }
        let candidate = sema.types.make(.classType(ClassType(
            classSymbol: originalClassSymbol,
            args: candidateArgs,
            nullability: originalNullability
        )))
        guard sema.types.isSubtype(candidate, boundType) else {
            return nil
        }
        return candidate
    }

    private func nestedConstructorCanUseNominalBound(
        _ expr: ExprID,
        originalType: TypeID,
        boundType: TypeID,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        guard case let .classType(bound) = sema.types.kind(of: boundType),
              !bound.args.isEmpty,
              case let .call(callee, explicitTypes, arguments, range) = ctx.ast.arena.expr(expr),
              explicitTypes.isEmpty,
              case let .nameRef(name, _) = ctx.ast.arena.expr(callee)
        else { return false }
        let scopeMatches = ctx.filterByVisibility(ctx.cachedScopeLookup(name)).visible
        let nominalTypes = scopeMatches.filter { ctx.cachedSymbol($0)?.kind == .class }
        guard nominalTypes.count == 1, let nominal = nominalTypes.first,
              let symbol = ctx.cachedSymbol(nominal), !symbol.flags.contains(.abstractType),
              !scopeMatches.contains(where: { ctx.cachedSymbol($0)?.kind == .function }),
              sema.types.isNominalSubtypeSymbol(nominal, of: bound.classSymbol)
        else { return false }

        let initializers = ctx.filterByVisibility(
            sema.symbols.lookupAll(fqName: symbol.fqName + [ctx.interner.intern("<init>")])
        ).visible
        return initializers.contains { initializer in
            guard let signature = sema.symbols.functionSignature(for: initializer),
                  signature.classTypeParameterCount > 0
            else { return false }
            let nestedVariables = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            guard originalType == sema.types.errorType
                || typeContainsErrorType(originalType, sema: sema)
                || ctx.resolver.containsTypeVariable(
                    originalType, typeVarBySymbol: nestedVariables, typeSystem: sema.types
                )
            else { return false }
            return parameterMappingForCallArguments(arguments, in: signature, callRange: range, ctx: ctx) != nil
        }
    }

    func deferredArgumentExpectedType(
        parameterType: TypeID,
        argumentType: TypeID,
        argumentExpr: ExprID,
        signature: FunctionSignature,
        partialSubstitution: [TypeVarID: TypeID],
        typeVarBySymbol: [SymbolID: TypeVarID],
        allowPrimitiveErrorContext: Bool,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let substitutedParameter = sema.types.substituteTypeParameters(
            in: parameterType,
            substitution: partialSubstitution,
            typeVarBySymbol: typeVarBySymbol
        )
        func combinedUpperBounds(of parameter: SymbolID, at index: Int) -> [TypeID] {
            let signatureBounds = index < signature.typeParameterUpperBoundsList.count
                ? signature.typeParameterUpperBoundsList[index]
                : []
            let symbolBounds = sema.symbols.typeParameterUpperBounds(for: parameter)
                .filter { !signatureBounds.contains($0) }
            return signatureBounds + symbolBounds
        }
        func closedSubstitutedBound(_ upperBound: TypeID) -> TypeID? {
            let substitutedBound = sema.types.substituteTypeParameters(
                in: upperBound,
                substitution: partialSubstitution,
                typeVarBySymbol: typeVarBySymbol
            )
            guard !ctx.resolver.containsTypeVariable(
                substitutedBound,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: sema.types
            ) else { return nil }
            return substitutedBound
        }
        if isReinferableLinkedHashMapConstructor(argumentExpr, ctx: ctx),
           case let .typeParam(parameterTypeParam) = sema.types.kind(of: parameterType),
           let typeParameterIndex = signature.typeParameterSymbols.firstIndex(of: parameterTypeParam.symbol)
        {
            for upperBound in combinedUpperBounds(of: parameterTypeParam.symbol, at: typeParameterIndex) {
                guard let substitutedBound = closedSubstitutedBound(upperBound),
                      let expectedType = concreteNestedCallExpectedType(
                          originalArgumentType: argumentType,
                          boundType: substitutedBound,
                          sema: sema,
                          nestedCallExpr: argumentExpr,
                          ctx: ctx
                      )
                else {
                    continue
                }
                let parameterStillUninferred: Bool
                if case let .typeParam(substitutedTypeParam) = sema.types.kind(of: substitutedParameter) {
                    parameterStillUninferred = substitutedTypeParam.symbol == parameterTypeParam.symbol
                } else {
                    parameterStillUninferred = false
                }
                guard parameterStillUninferred || sema.types.isSubtype(expectedType, substitutedParameter) else {
                    continue
                }
                return expectedType
            }
        }
        if !ctx.resolver.containsTypeVariable(
            substitutedParameter,
            typeVarBySymbol: typeVarBySymbol,
            typeSystem: sema.types
        ) {
            if allowPrimitiveErrorContext,
               argumentType == sema.types.errorType,
               case .primitive = sema.types.kind(of: substitutedParameter)
            {
                return substitutedParameter
            }
            return concreteNestedCallExpectedType(
                originalArgumentType: argumentType,
                boundType: substitutedParameter,
                sema: sema,
                nestedCallExpr: argumentExpr,
                ctx: ctx
            )
        }
        guard case let .typeParam(typeParam) = sema.types.kind(of: substitutedParameter),
              let typeParameterIndex = signature.typeParameterSymbols.firstIndex(of: typeParam.symbol)
        else {
            return nil
        }
        for upperBound in combinedUpperBounds(of: typeParam.symbol, at: typeParameterIndex) {
            guard let substitutedBound = closedSubstitutedBound(upperBound) else { continue }
            return concreteNestedCallExpectedType(
                originalArgumentType: argumentType,
                boundType: substitutedBound,
                sema: sema,
                nestedCallExpr: argumentExpr,
                ctx: ctx
            )
        }
        return nil
    }

    func partiallyInferredNestedCallType(
        _ expr: ExprID,
        ctx: TypeInferenceContext,
        requireUniqueCandidate: Bool = false
    ) -> (type: TypeID, unboundTypeVarBySymbol: [SymbolID: TypeVarID])? {
        let sema = ctx.sema
        let ast = ctx.ast
        guard case let .call(calleeID, _, nestedArgs, range) = ast.arena.expr(expr),
              case let .nameRef(calleeName, _) = ast.arena.expr(calleeID)
        else {
            return nil
        }
        let nameMatches = ctx.cachedScopeLookup(calleeName)
        var nestedCandidates = ctx.filterByVisibility(
            nameMatches.filter { candidate in
                let kind = ctx.cachedSymbol(candidate)?.kind
                return kind == .function || kind == .constructor
            }
        ).visible
        for symbolID in nameMatches {
            guard let symbol = ctx.cachedSymbol(symbolID),
                  symbol.kind == .class || symbol.kind == .enumClass,
                  !symbol.flags.contains(.abstractType)
            else {
                continue
            }
            let initName = ctx.interner.intern("<init>")
            nestedCandidates += ctx.filterByVisibility(
                sema.symbols.lookupAll(fqName: symbol.fqName + [initName])
            ).visible
        }
        if requireUniqueCandidate {
            // A callable value, receiver-dependent declaration, or multiple
            // viable lexical candidates do not supply unique shape evidence.
            guard ctx.filterByVisibility(nameMatches).visible.allSatisfy({ symbolID in
                guard let symbol = ctx.cachedSymbol(symbolID) else { return false }
                return symbol.kind == .function || symbol.kind == .constructor
                    || symbol.kind == .class || symbol.kind == .enumClass
            }) else { return nil }
            let mapped = Set(nestedCandidates.filter { candidate in
                guard !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                      !ctx.isCandidateBlockedByDslMarker(candidate),
                      let signature = sema.symbols.functionSignature(for: candidate)
                else { return false }
                return parameterMappingForCallArguments(
                    nestedArgs, in: signature, callRange: range, ctx: ctx
                ) != nil
            })
            guard mapped.count == 1, let unique = mapped.first,
                  sema.symbols.functionSignature(for: unique)?.receiverType == nil
            else { return nil }
            nestedCandidates = [unique]
        }
        for candidate in nestedCandidates {
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  !signature.typeParameterSymbols.isEmpty
            else {
                continue
            }
            let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            var knownArgumentTypes: [Int: TypeID] = [:]
            for (index, nestedArg) in nestedArgs.enumerated() {
                guard let parameterIndex = parameterIndexForCallArgument(
                    at: index,
                    label: nestedArg.label,
                    in: signature,
                    sema: sema
                ),
                    let argumentType = sema.bindings.exprType(for: nestedArg.expr),
                    argumentType != sema.types.errorType
                else {
                    continue
                }
                knownArgumentTypes[parameterIndex] = argumentType
            }
            let partialSubstitution = ctx.resolver.probeArgumentTypeSubstitution(
                signature: signature,
                typeVarBySymbol: typeVarBySymbol,
                knownArgumentTypes: knownArgumentTypes,
                typeSystem: sema.types,
                blameRange: ast.arena.exprRange(expr)
            )
            let partialType = sema.types.substituteTypeParameters(
                in: signature.returnType,
                substitution: partialSubstitution,
                typeVarBySymbol: typeVarBySymbol
            )
            var unboundTypeVarBySymbol: [SymbolID: TypeVarID] = [:]
            for symbol in signature.typeParameterSymbols {
                guard let variable = typeVarBySymbol[symbol] else { continue }
                if partialSubstitution[variable] == nil {
                    unboundTypeVarBySymbol[symbol] = variable
                }
            }
            return (partialType, unboundTypeVarBySymbol)
        }
        return nil
    }

    private func constraintMentionsUnboundNestedParameters(
        _ constraint: VariableConstraint,
        unboundTypeVarBySymbol: [SymbolID: TypeVarID],
        ctx: TypeInferenceContext
    ) -> Bool {
        func mentions(_ operand: ConstraintOperand) -> Bool {
            guard case let .type(type) = operand else { return false }
            return ctx.resolver.containsTypeVariable(
                type,
                typeVarBySymbol: unboundTypeVarBySymbol,
                typeSystem: ctx.sema.types
            )
        }
        return mentions(constraint.left) || mentions(constraint.right)
    }

    func retryResolutionReinferringNestedCallArguments(
        candidates: [SymbolID],
        args: [CallArgument],
        argTypes: [TypeID],
        range: SourceRange,
        calleeName: InternedString,
        explicitTypeArgs: [TypeID],
        expectedType: TypeID?,
        implicitReceiverType: TypeID?,
        bindsObjectDispatchReceiver: Bool = false,
        additionalDispatchReceiverTypes: [TypeID] = [],
        additionalBoundObjectDispatchReceiverCandidates: Set<SymbolID> = [],
        lambdaLiteralIndices: Set<Int>,
        inputOnlyLambdaIndices: Set<Int>,
        blockedLambdaRefinement: Bool,
        hasUnresolvableImplicitLambdaParameter: Bool,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> ResolvedCall? {
        let sema = ctx.sema
        let ast = ctx.ast
        var deferredIndices: [Int] = []
        for (index, argument) in args.enumerated() {
            guard !lambdaLiteralIndices.contains(index),
                  index < argTypes.count,
                  typeContainsNothingType(argTypes[index], sema: sema)
                      || typeContainsErrorType(argTypes[index], sema: sema)
                      || typeContainsLeakedTypeParameterArgument(argTypes[index], sema: sema)
                      || isReinferableLinkedHashMapConstructor(argument.expr, ctx: ctx),
                  isInferableNestedCallExpr(argument.expr, ast: ast)
            else {
                continue
            }
            deferredIndices.append(index)
        }
        guard !deferredIndices.isEmpty else {
            return nil
        }
        let contextualCandidates = candidates.filter { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate) else { return false }
            return parameterMappingForCallArguments(args, in: signature, callRange: range, ctx: ctx) != nil
        }
        let allowPrimitiveErrorContext = contextualCandidates.count == 1
        var nestedEvidence: [Int: (type: TypeID, unboundTypeVarBySymbol: [SymbolID: TypeVarID])] = [:]
        for index in deferredIndices where typeContainsErrorType(argTypes[index], sema: sema) {
            if let evidence = partiallyInferredNestedCallType(args[index].expr, ctx: ctx) {
                nestedEvidence[index] = evidence
            }
        }
        for candidate in candidates {
            guard let signature = sema.symbols.functionSignature(for: candidate) else {
                continue
            }
            let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            func parameterIndex(at index: Int) -> Int? {
                guard let mapped = parameterIndexForCallArgument(
                    at: index, label: args[index].label, in: signature, sema: sema
                ), mapped < signature.parameterTypes.count else { return nil }
                return mapped
            }
            var knownArgumentTypes: [Int: TypeID] = [:]
            for (index, type) in argTypes.enumerated() where !deferredIndices.contains(index) {
                guard let parameterIndex = parameterIndex(at: index) else {
                    continue
                }
                knownArgumentTypes[parameterIndex] = type
            }
            var partialSubstitution = ctx.resolver.probeArgumentTypeSubstitution(
                signature: signature,
                typeVarBySymbol: typeVarBySymbol,
                knownArgumentTypes: knownArgumentTypes,
                typeSystem: sema.types,
                blameRange: range,
                implicitReceiverType: implicitReceiverType
            )
            for (index, evidence) in nestedEvidence {
                guard let parameterIndex = parameterIndex(at: index) else {
                    continue
                }
                let evidenceConstraints = ctx.resolver.decomposeSubtypeConstraint(
                    subtype: evidence.type,
                    supertype: signature.parameterTypes[parameterIndex],
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: sema.types,
                    blameRange: range
                ).filter {
                    !constraintMentionsUnboundNestedParameters(
                        $0,
                        unboundTypeVarBySymbol: evidence.unboundTypeVarBySymbol,
                        ctx: ctx
                    )
                }
                guard !evidenceConstraints.isEmpty else {
                    continue
                }
                let evidenceSolution = ConstraintSolver().solve(
                    vars: ctx.resolver.usedTypeVariables(from: evidenceConstraints),
                    constraints: evidenceConstraints,
                    typeSystem: sema.types
                )
                guard evidenceSolution.isSuccess else {
                    continue
                }
                for (variable, boundType) in evidenceSolution.substitution
                where partialSubstitution[variable] == nil && boundType != sema.types.errorType {
                    partialSubstitution[variable] = boundType
                }
            }
            let diagnosticsCheckpoint = ctx.sema.diagnostics.checkpoint()
            var retryArgTypes = argTypes
            var reinferredIndices: [Int] = []
            for index in deferredIndices {
                guard let parameterIndex = parameterIndex(at: index) else {
                    continue
                }
                let expectedArgumentType = deferredArgumentExpectedType(
                    parameterType: signature.parameterTypes[parameterIndex],
                    argumentType: nestedEvidence[index]?.type ?? argTypes[index],
                    argumentExpr: args[index].expr,
                    signature: signature,
                    partialSubstitution: partialSubstitution,
                    typeVarBySymbol: typeVarBySymbol,
                    allowPrimitiveErrorContext: allowPrimitiveErrorContext,
                    ctx: ctx
                )
                guard let expectedArgumentType else {
                    continue
                }
                retryArgTypes[index] = driver.inferExpr(
                    args[index].expr,
                    ctx: ctx,
                    locals: &locals,
                    expectedType: expectedArgumentType
                )
                reinferredIndices.append(index)
            }
            guard !reinferredIndices.isEmpty else {
                ctx.sema.diagnostics.rollback(to: diagnosticsCheckpoint)
                continue
            }
            guard !reinferredIndices.contains(where: {
                typeContainsErrorType(retryArgTypes[$0], sema: sema)
            }), !ctx.sema.diagnostics.diagnostics.dropFirst(diagnosticsCheckpoint).contains(where: {
                $0.severity == .error
            }) else {
                ctx.sema.diagnostics.rollback(to: diagnosticsCheckpoint)
                continue
            }
            let retried = resolveCallRespectingLambdaReturnType(
                candidates: candidates,
                args: args,
                argTypes: retryArgTypes,
                range: range,
                calleeName: calleeName,
                explicitTypeArgs: explicitTypeArgs,
                expectedType: expectedType,
                implicitReceiverType: implicitReceiverType,
                bindsObjectDispatchReceiver: bindsObjectDispatchReceiver,
                additionalDispatchReceiverTypes: additionalDispatchReceiverTypes,
                additionalBoundObjectDispatchReceiverCandidates: additionalBoundObjectDispatchReceiverCandidates,
                lambdaLiteralIndices: lambdaLiteralIndices,
                inputOnlyLambdaIndices: inputOnlyLambdaIndices,
                blockedLambdaRefinement: blockedLambdaRefinement,
                hasUnresolvableImplicitLambdaParameter: hasUnresolvableImplicitLambdaParameter,
                ctx: ctx
            )
            if retried.diagnostic == nil {
                for index in reinferredIndices {
                    if let argumentRange = ast.arena.exprRange(args[index].expr) {
                        ctx.sema.diagnostics.removeErrorDiagnostics(containedIn: argumentRange)
                    }
                }
                return retried
            }
            ctx.sema.diagnostics.rollback(to: diagnosticsCheckpoint)
        }
        return nil
    }

    func discardRescuedNestedCallArgumentDiagnostics(
        resolved: ResolvedCall,
        args: [CallArgument],
        ctx: TypeInferenceContext
    ) {
        guard resolved.diagnostic == nil,
              let chosen = resolved.chosenCallee,
              let signature = ctx.sema.symbols.functionSignature(for: chosen)
        else {
            return
        }
        let sema = ctx.sema
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        for (index, argument) in args.enumerated() {
            guard isInferableNestedCallExpr(argument.expr, ast: ctx.ast),
                  let parameterIndex = parameterIndexForCallArgument(
                      at: index,
                      label: argument.label,
                      in: signature,
                      sema: sema
                  ),
                  parameterIndex < signature.parameterTypes.count,
                  let argumentRange = ctx.ast.arena.exprRange(argument.expr)
            else {
                continue
            }
            guard resolvedNestedCallParameterPinsInference(
                parameterIndex: parameterIndex,
                signature: signature,
                resolved: resolved,
                typeVarBySymbol: typeVarBySymbol,
                ctx: ctx
            ) else {
                continue
            }
            for diagnostic in sema.diagnostics.removeErrorDiagnostics(containedIn: argumentRange)
            where diagnostic.code != "KSWIFTK-SEMA-INFER" || diagnostic.primaryRange != argumentRange {
                sema.diagnostics.emit(diagnostic)
            }
        }
    }

    func reportUnpinnedBareFactoryArgumentDiagnostics(
        resolved: ResolvedCall,
        args: [CallArgument],
        argTypes: [TypeID],
        ctx: TypeInferenceContext
    ) {
        guard resolved.diagnostic == nil,
              let chosen = resolved.chosenCallee,
              let signature = ctx.sema.symbols.functionSignature(for: chosen)
        else {
            return
        }
        let sema = ctx.sema
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        for (index, argument) in args.enumerated() {
            guard index < argTypes.count,
                  isBareCollectionFactoryCallExpr(argument.expr, ctx: ctx),
                  typeContainsNothingType(argTypes[index], sema: sema),
                  let parameterIndex = parameterIndexForCallArgument(
                      at: index,
                      label: argument.label,
                      in: signature,
                      sema: sema
                  ),
                  parameterIndex < signature.parameterTypes.count,
                  let argumentRange = ctx.ast.arena.exprRange(argument.expr)
            else {
                continue
            }
            guard !resolvedNestedCallParameterPinsInference(
                parameterIndex: parameterIndex,
                signature: signature,
                resolved: resolved,
                typeVarBySymbol: typeVarBySymbol,
                ctx: ctx
            ) else {
                continue
            }
            let alreadyReported = sema.diagnostics.diagnostics.contains { diagnostic in
                diagnostic.severity == .error
                    && diagnostic.primaryRange.map { argumentRange.contains($0) } == true
            }
            guard !alreadyReported else {
                continue
            }
            sema.diagnostics.error(
                "KSWIFTK-SEMA-INFER",
                "Cannot infer type argument from the call arguments and expected type; provide explicit type arguments or an explicit expected type.",
                range: argumentRange
            )
        }
    }

    func isBareCollectionFactoryCallExpr(_ expr: ExprID, ctx: TypeInferenceContext) -> Bool {
        guard case let .call(calleeID, typeArgs, arguments, _) = ctx.ast.arena.expr(expr),
              typeArgs.isEmpty,
              arguments.isEmpty,
              case let .nameRef(calleeName, _) = ctx.ast.arena.expr(calleeID)
        else {
            return false
        }
        let knownNames = KnownCompilerNames(interner: ctx.interner)
        switch calleeName {
        case knownNames.emptyListFn, knownNames.listOf, knownNames.listOfNotNull, knownNames.mutableListOf, knownNames.arrayListOf,
             knownNames.emptySet, knownNames.setOf, knownNames.setOfNotNull, knownNames.mutableSetOf, knownNames.hashSetOf, knownNames.linkedSetOf,
             knownNames.emptyMap, knownNames.mapOf, knownNames.mutableMapOf, knownNames.hashMapOf, knownNames.linkedMapOf,
             knownNames.emptyArray:
            return true
        default:
            return false
        }
    }

    private func resolvedNestedCallParameterPinsInference(
        parameterIndex: Int,
        signature: FunctionSignature,
        resolved: ResolvedCall,
        typeVarBySymbol: [SymbolID: TypeVarID],
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        var parameterType = signature.parameterTypes[parameterIndex]
        if parameterIndex < signature.valueParameterIsVararg.count,
           signature.valueParameterIsVararg[parameterIndex],
           let elementType = driver.helpers.arrayElementType(
               for: parameterType,
               sema: sema,
               interner: ctx.interner
           )
        {
            parameterType = elementType
        }
        let substituted = sema.types.substituteTypeParameters(
            in: parameterType,
            substitution: resolved.substitutedTypeArguments,
            typeVarBySymbol: typeVarBySymbol
        )
        return nestedCallParameterTypePinsInference(
            substituted,
            rawParameterType: parameterType,
            ctx: ctx
        )
    }

    private func nestedCallParameterTypePinsInference(
        _ type: TypeID,
        rawParameterType: TypeID,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        guard case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(type)),
              !classType.args.isEmpty
        else {
            return false
        }
        if typeContainsNothingType(type, sema: sema),
           !typeContainsNothingType(rawParameterType, sema: sema)
        {
            return false
        }
        return classType.args.allSatisfy { argument in
            switch argument {
            case let .invariant(inner), let .out(inner), let .in(inner):
                if case let .typeParam(parameter) = sema.types.kind(of: inner),
                   parameter.capture != nil
                {
                    return false
                }
                return true
            case .star:
                return false
            }
        }
    }
}
