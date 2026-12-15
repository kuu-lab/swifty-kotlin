
extension ControlFlowTypeChecker {
    func inferWhenExpr(
        _ id: ExprID,
        subjectID: ExprID?,
        branches: [WhenBranch],
        elseExpr: ExprID?,
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        isStatementContext: Bool = false
    ) -> TypeID {
        let ast = ctx.ast
        let sema = ctx.sema
        let interner = ctx.interner
        let boolType = sema.types.booleanType

        func retriableBranchBody(_ expr: ExprID) -> Bool {
            var candidate = expr
            while case let .blockExpr(_, trailingExpr, _) = ast.arena.expr(candidate),
                  let trailingExpr
            {
                candidate = trailingExpr
            }
            switch ast.arena.expr(candidate) {
            case .call, .memberCall, .ifExpr, .whenExpr, .tryExpr:
                return true
            default:
                return false
            }
        }

        func retryFailedBranchesAgainstSiblings(
            _ retries: [(body: ExprID, ctx: TypeInferenceContext, locals: LocalBindings)],
            branchTypes: inout [TypeID],
            allBranchLocals: inout [LocalBindings]
        ) {
            guard !retries.isEmpty, LeanParser.allowsWhenSiblingRetry(hasExpectedType: expectedType != nil) else {
                return
            }
            let types = sema.types
            let diagnostics = sema.diagnostics
            let plan = LeanParser.planWhenSiblingRetry(
                types: branchTypes, errorType: types.errorType, nothingType: types.nothingType
            ) { index in
                retriableBranchBody(retries[index].body)
            }
            guard !plan.retries.isEmpty, !plan.siblings.isEmpty else { return }
            var siblings = plan.siblings
            let initialExpected = types.lub(siblings.map { branchTypes[$0] })
            guard initialExpected != types.errorType else { return }
            var cachedAllSiblingJoin: TypeID? = initialExpected

            func keepsOrWidensFirstPass(_ original: TypeID, _ retried: TypeID) -> Bool {
                // Contextual inference can coerce a call into an unrelated nominal
                // (for example emptyList() into Set<Int>) while leaving its error behind.
                guard case let .classType(retriedClass) = types.kind(of: retried),
                      case let .classType(originalClass) = types.kind(of: original)
                else { return true }
                return retriedClass.classSymbol == originalClass.classSymbol || types.isSubtype(original, retried)
            }

            for index in plan.retries {
                let retry = retries[index]
                let original = branchTypes[index]
                let wasError = original == types.errorType
                let retryExpected: TypeID
                switch LeanParser.whenSiblingExpectation(siblingCount: siblings.count, includesCurrent: siblings.contains(index)) {
                case .initial:
                    retryExpected = initialExpected
                case .allCurrent:
                    retryExpected = cachedAllSiblingJoin ?? types.lub(siblings.map { branchTypes[$0] })
                    cachedAllSiblingJoin = retryExpected
                case .excludingCurrent:
                    retryExpected = types.lub(siblings.compactMap { $0 == index ? nil : branchTypes[$0] })
                }
                guard retryExpected != types.errorType else { continue }
                let removedDiagnostics = ast.arena.exprRange(retry.body).map {
                    diagnostics.removeErrorDiagnostics(containedIn: $0)
                } ?? []
                let conforms = !wasError && (original == retryExpected || types.isSubtype(original, retryExpected))
                let attempts = LeanParser.whenSiblingAttempts(
                    wasError: wasError, conforms: conforms, hasErrors: !removedDiagnostics.isEmpty
                )
                guard attempts != .skip else { continue }
                var expectedCandidates = [retryExpected]
                if attempts == .primaryThenJoined {
                    let joined = types.lub([original, retryExpected])
                    if joined != types.errorType, joined != retryExpected {
                        expectedCandidates.append(joined)
                    }
                }

                // Re-inference may register nominal information even when the attempt is rejected.
                cachedAllSiblingJoin = nil
                var adoptedType: TypeID?
                for expectedCandidate in expectedCandidates {
                    let checkpoint = diagnostics.checkpoint()
                    var retryLocals = retry.locals
                    var retried = driver.inferExpr(
                        retry.body,
                        ctx: retry.ctx,
                        locals: &retryLocals,
                        expectedType: expectedCandidate,
                        isStatementContext: isStatementContext
                    )
                    if let companionType = driver.helpers.retypeBranchClassObjectValue(
                        retry.body, currentType: retried, ast: ast, sema: sema
                    ) {
                        retried = companionType
                    }
                    let adopt = retried != types.errorType
                        && (wasError || (retried != original && keepsOrWidensFirstPass(original, retried)
                            && (retried == expectedCandidate || types.isSubtype(retried, expectedCandidate))))
                    guard adopt else {
                        diagnostics.rollback(to: checkpoint)
                        continue
                    }
                    branchTypes[index] = retried
                    allBranchLocals[index] = retryLocals
                    adoptedType = retried
                    break
                }
                let finish = LeanParser.finishWhenSiblingRetry(
                    adopted: adoptedType != nil,
                    hasErrors: !removedDiagnostics.isEmpty,
                    isNothing: adoptedType == types.nothingType
                )
                if adoptedType != nil {
                    if finish.addSibling {
                        siblings.insert(index)
                    } else {
                        siblings.remove(index)
                    }
                }
                if finish.restoreErrors {
                    for diagnostic in removedDiagnostics {
                        diagnostics.emit(diagnostic)
                    }
                }
            }
        }

        func finishWhen(
            isExhaustive: Bool, branchTypes: [TypeID], allBranchLocals: [LocalBindings],
            locals: inout LocalBindings
        ) -> TypeID {
            let localCandidates = locals.filter { !$0.value.isInitialized }
            let localInitializationEvidence = localCandidates.map { candidate in
                branchTypes.indices.map { branchIndex in
                    guard branchIndex < allBranchLocals.count,
                          let branchLocal = allBranchLocals[branchIndex][candidate.key]
                    else {
                        return false
                    }
                    return branchLocal.isInitialized && branchLocal.symbol == candidate.value.symbol
                }
            }
            let mergePlan = LeanWhenBranchMergePlanner.plan(
                isExhaustive: isExhaustive,
                isStatementContext: isStatementContext,
                branchIsNothing: branchTypes.map { $0 == sema.types.nothingType },
                localInitializationEvidence: localInitializationEvidence
            )
            let completingLocals = mergePlan.completingBranchIndices.compactMap { branchIndex in
                allBranchLocals.indices.contains(branchIndex) ? allBranchLocals[branchIndex] : nil
            }
            let initializationLocals = mergePlan.initializationBranchIndices.compactMap { branchIndex in
                allBranchLocals.indices.contains(branchIndex) ? allBranchLocals[branchIndex] : nil
            }
            for (candidateIndex, candidate) in localCandidates.enumerated()
                where mergePlan.initializedLocalCandidates[candidateIndex]
            {
                let joinedType = joinedInitializedLocalType(
                    name: candidate.key,
                    symbol: candidate.value.symbol,
                    from: initializationLocals,
                    fallback: candidate.value.type,
                    sema: sema
                )
                locals[candidate.key] = (joinedType, candidate.value.symbol, candidate.value.isMutable, true)
            }

            mergeNullableBranchAssignments(
                completingLocals + (mergePlan.includesIncomingState ? [locals] : []),
                sema: sema,
                locals: &locals
            )
            if subjectID == nil {
                locals.memberFlow = joinMemberFlow(
                    from: completingLocals + (mergePlan.includesIncomingState ? [locals] : []),
                    base: locals.memberFlow)
                let flowFactBranches = completingLocals + (mergePlan.includesIncomingState ? [locals] : [])
                locals.joinVariableFacts(from: flowFactBranches)
            }
            let contextualizedTypes = contextualizeLongBranchLiterals(
                expressions: branches.map(\.body) + (elseExpr.map { [$0] } ?? []),
                types: branchTypes, ctx: ctx
            )
            let inferredType = mergePlan.resultIsUnit
                ? sema.types.unitType
                : sema.types.lub(contextualizedTypes)
            let type = isExhaustive
                ? contextualizeBranchJoin(
                    inferredType,
                    branchTypes: contextualizedTypes,
                    expectedType: expectedType,
                    ctx: ctx
                )
                : inferredType
            adaptCallableReferenceBranches(
                expressions: branches.map(\.body) + (elseExpr.map { [$0] } ?? []),
                branchTypes: contextualizedTypes,
                resultType: type,
                ctx: ctx
            )
            sema.bindings.bindExprType(id, type: type)
            return type
        }

        if let subjectID {
            let declaredType = ast.arena.whenSubjectTypeRef(for: id).map {
                driver.helpers.resolveTypeRef(
                    $0, ast: ast, sema: sema, interner: interner,
                    scope: ctx.scope, diagnostics: ctx.sema.diagnostics,
                    inferenceContext: ctx, usageRange: range
                )
            }
            if declaredType != nil {
                sema.bindings.markSourceDeclaredExpectedType(subjectID)
            }
            let initializerType = driver.inferExpr(
                subjectID, ctx: ctx, locals: &locals, expectedType: declaredType
            )
            if let declaredType {
                driver.emitSubtypeConstraint(
                    left: initializerType, right: declaredType,
                    range: ast.arena.exprRange(subjectID), solver: ConstraintSolver(),
                    sema: sema, diagnostics: ctx.sema.diagnostics
                )
            }
            let subjectType = declaredType ?? initializerType
            var ctx = ctx
            if declaredType != nil {
                ctx.whenSubjectTypes[subjectID] = subjectType
            }

            if let subjectVarName = ast.arena.whenSubjectVarName(for: id) {
                let subjectVarSymbol = sema.symbols.define(
                    kind: .local,
                    name: subjectVarName,
                    fqName: [
                        interner.intern("__when_\(id.rawValue)"),
                        subjectVarName,
                    ],
                    declSite: range,
                    visibility: .private,
                    flags: []
                )
                sema.symbols.setPropertyType(subjectType, for: subjectVarSymbol)
                locals[subjectVarName] = (subjectType, subjectVarSymbol, false, true)
                sema.bindings.bindIdentifier(id, symbol: subjectVarSymbol)
            }

            let subjectLocalBinding: (name: InternedString, type: TypeID, symbol: DataFlowReference, isStable: Bool, isMutable: Bool)? = {
                if let subjectVarName = ast.arena.whenSubjectVarName(for: id),
                   let local = locals[subjectVarName]
                {
                    return (
                        subjectVarName, local.type, DataFlowReference(root: local.symbol),
                        driver.helpers.isStableLocalSymbol(local.symbol, sema: sema),
                        local.isMutable
                    )
                }
                guard let reference = ctx.dataFlow.resolveStableReference(
                    subjectID, locals: locals, ast: ast, sema: sema, interner: interner
                ) else { return nil }
                guard let name = locals.first(where: { $0.value.symbol == reference.symbol.root })?.key else { return nil }
                return (
                    name, reference.type, reference.symbol, reference.isStable,
                    locals[name]?.isMutable ?? false
                )
            }()
            let subjectValueFacts: DataFlowValueFacts? = if let subjectLocalBinding,
                                                               subjectLocalBinding.isStable
            {
                ctx.flowState.includingMembers(from: locals)[subjectLocalBinding.symbol]?.valueFacts
            } else {
                nil
            }
            let subjectIsImplicitReceiverThis: Bool = {
                guard let subjectExpr = ast.arena.expr(subjectID),
                      case let .thisRef(label, _) = subjectExpr
                else {
                    return false
                }
                return label == nil
            }()
            let hasExplicitNullBranch = branches.contains { branch in
                branch.conditions.contains { cond in
                    guard let conditionExpr = ast.arena.expr(cond),
                          case .nullLiteral = conditionExpr
                    else {
                        return false
                    }
                    return true
                }
            }
            var branchTypes: [TypeID] = []
            var pendingBranchRetries: [(body: ExprID, ctx: TypeInferenceContext, locals: LocalBindings)] = []
            var covered: Set<InternedString> = []
            var coveredTypeSymbols: Set<SymbolID> = []
            var coveredTypeCheckTypes: Set<TypeID> = []
            var negatedTypeCheckTypes: Set<TypeID> = []
            var hasNullCase = false
            var hasTrueCase = false
            var hasFalseCase = false
            var allBranchLocals: [LocalBindings] = []
            let subjectNominalSymbol = driver.helpers.nominalSymbol(of: subjectType, types: sema.types)
            var allSeenConditionKeys: Set<WhenConditionKey> = []
            var nextBranchFlowState = ctx.flowState.includingMembers(from: locals)

            func isNullCondition(_ conditionID: ExprID) -> Bool {
                guard let conditionExpr = ast.arena.expr(conditionID),
                      case .nullLiteral = conditionExpr
                else {
                    return false
                }
                return true
            }

            func recordCoverage(for conditionID: ExprID, conditionType: TypeID, isGuarded: Bool) {
                guard let conditionExpr = ast.arena.expr(conditionID) else {
                    return
                }

                var inputKind = WhenCoverageInputKind.other
                var valueIsTrue = false
                var checksSubject = false
                var isNegated = false
                var targetType: TypeID?

                switch conditionExpr {
                case let .boolLiteral(value, _):
                    inputKind = .booleanLiteral
                    valueIsTrue = value

                case .nullLiteral:
                    inputKind = .nullLiteral

                case .nameRef:
                    inputKind = .nameReference

                case let .memberCall(_, _, _, args, _):
                    if args.isEmpty {
                        inputKind = .zeroArgumentMemberCall
                    }

                case let .isCheck(checkedExprID, _, negated, _):
                    inputKind = .isCheck
                    checksSubject = checkedExprID == subjectID
                    isNegated = negated
                    targetType = sema.bindings.isCheckTargetType(for: conditionID)

                default:
                    break
                }

                let actions = requireLeanResult(LeanParser.whenCoverageInputActions(
                    kind: inputKind,
                    valueIsTrue: valueIsTrue,
                    conditionTypeIsBoolean: conditionType == boolType,
                    checksSubject: checksSubject,
                    hasTargetType: targetType != nil,
                    isNegated: isNegated,
                    isGuarded: isGuarded
                ))

                func recordResolvedConditionSymbol(_ conditionSymbolID: SymbolID, fallbackName: InternedString?) {
                    guard let conditionSymbol = sema.symbols.symbol(conditionSymbolID) else {
                        if let fallbackName {
                            covered.insert(fallbackName)
                        }
                        return
                    }
                    switch conditionSymbol.kind {
                    case .field:
                        if let ownerID = sema.symbols.enumOwnerSymbol(for: conditionSymbol),
                           ownerID == subjectNominalSymbol
                        {
                            covered.insert(conditionSymbol.name)
                        } else if let fallbackName {
                            covered.insert(fallbackName)
                        } else {
                            covered.insert(conditionSymbol.name)
                        }

                    case .class, .interface, .object, .enumClass, .annotationClass, .typeAlias:
                        if let subjectNominalSymbol,
                           driver.helpers.isNominalSubtype(conditionSymbolID, of: subjectNominalSymbol, symbols: sema.symbols)
                        {
                            covered.insert(conditionSymbol.name)
                        } else if let fallbackName {
                            covered.insert(fallbackName)
                        } else {
                            covered.insert(conditionSymbol.name)
                        }

                    default:
                        if let fallbackName {
                            covered.insert(fallbackName)
                        } else {
                            covered.insert(conditionSymbol.name)
                        }
                    }
                }

                if actions.contains(.trueCase) {
                    hasTrueCase = true
                }
                if actions.contains(.falseCase) {
                    hasFalseCase = true
                }
                if actions.contains(.nullCase) {
                    hasNullCase = true
                }

                if actions.contains(.symbolName) {
                    switch conditionExpr {
                    case let .boolLiteral(value, _):
                        covered.insert(interner.intern(value ? "true" : "false"))

                    case let .nameRef(name, _):
                        guard let conditionSymbolID = sema.bindings.identifierSymbols[conditionID] else {
                            covered.insert(name)
                            break
                        }
                        recordResolvedConditionSymbol(conditionSymbolID, fallbackName: name)

                    case let .memberCall(_, calleeName, _, args, _):
                        guard args.isEmpty else { break }
                        guard let conditionSymbolID = sema.bindings.identifierSymbols[conditionID] else {
                            covered.insert(calleeName)
                            break
                        }
                        recordResolvedConditionSymbol(conditionSymbolID, fallbackName: calleeName)

                    default:
                        break
                    }
                }

                if actions.contains(.positiveTypeCheck), let targetType {
                    coveredTypeCheckTypes.insert(targetType)
                    if let targetNominal = driver.helpers.nominalSymbol(of: targetType, types: sema.types) {
                        coveredTypeSymbols.insert(targetNominal)
                    }
                }

                if actions.contains(.negatedTypeCheck), let targetType {
                    negatedTypeCheckTypes.insert(targetType)
                }
            }

            for branch in branches {
                var isNullBranch = false
                var branchLocals = locals
                var branchCtx = ctx
                branchCtx.isConditionallyEvaluated = false
                var trueFlowStates: [DataFlowState] = []
                var cumulativeFalseState = nextBranchFlowState
                var branchConditionKeys: Set<WhenConditionKey> = []

                for cond in branch.conditions {
                    var conditionCtx = ctx.copying(flowState: cumulativeFalseState)
                    conditionCtx.isConditionallyEvaluated = false
                    conditionCtx.whenConditionSubject = subjectID
                    if let binding = subjectLocalBinding, binding.isStable,
                       let narrowed = ctx.dataFlow.resolvedTypeFromFlowState(cumulativeFalseState, reference: binding.symbol, types: sema.types) {
                        conditionCtx.whenSubjectTypes[subjectID] = narrowed
                    }
                    let condType = driver.inferExpr(cond, ctx: conditionCtx, locals: &branchLocals)
                    let isTypeOrMembershipCondition: Bool = switch ast.arena.expr(cond) {
                    case .isCheck, .inExpr, .notInExpr:
                        true
                    default:
                        false
                    }
                    if !isTypeOrMembershipCondition {
                        // `subject == cond` lowers to Intrinsics.areEqual on
                        // the JVM — the condition consumes the raw erased
                        // value, never a claim checkcast first (KUU-3893).
                        driver.recordGenericCallConsumer(cond, type: sema.types.nullableAnyType)
                    }
                    if !isTypeOrMembershipCondition,
                       subjectType != sema.types.errorType,
                       condType != sema.types.errorType
                    {
                        let equalitySubjectType = driver.exprChecker.equalityOperandType(
                            subjectID, inferred: subjectType, ctx: conditionCtx
                        )
                        let equalityConditionType = driver.exprChecker.equalityOperandType(
                            cond, inferred: condType, ctx: conditionCtx
                        )
                        if driver.exprChecker.equalityHasIncompatibleBuiltinTypes(
                            equalitySubjectType, equalityConditionType, sema: sema
                        ) {
                            ctx.sema.diagnostics.error(
                                "KSWIFTK-SEMA-0466",
                                "Incompatible types in when branch condition.",
                                range: ast.arena.exprRange(cond)
                            )
                        }
                    }
                    if branch.guard_ == nil, isNullCondition(cond) {
                        hasNullCase = true
                        isNullBranch = true
                    }
                    recordCoverage(for: cond, conditionType: condType, isGuarded: branch.guard_ != nil)

                    if let key = whenConditionKey(for: cond, subject: subjectID, ast: ast, sema: sema) {
                        if !branchConditionKeys.insert(key).inserted {
                            ctx.sema.diagnostics.warning(
                                "KSWIFTK-SEMA-0072",
                                "Duplicate condition in when branch.",
                                range: ast.arena.exprRange(cond)
                            )
                        } else if branch.guard_ == nil, !allSeenConditionKeys.insert(key).inserted {
                            ctx.sema.diagnostics.warning(
                                "KSWIFTK-SEMA-0073",
                                "Condition already covered by a previous when branch.",
                                range: ast.arena.exprRange(cond)
                            )
                        }
                    }

                    if let subjectLocalBinding, subjectLocalBinding.isStable {
                        let trueState = ctx.dataFlow.branchOnWhenSubject(
                            subjectSymbol: subjectLocalBinding.symbol,
                            subjectType: subjectType,
                            subjectID: subjectID,
                            conditionID: cond,
                            base: cumulativeFalseState,
                            ast: ast,
                            sema: sema,
                            interner: interner,
                            scope: ctx.scope
                        )
                        trueFlowStates.append(trueState)

                        if isNullCondition(cond) {
                            cumulativeFalseState = ctx.dataFlow.whenNonNullBranchState(
                                subjectSymbol: subjectLocalBinding.symbol,
                                subjectType: subjectLocalBinding.type,
                                base: cumulativeFalseState,
                                sema: sema
                            )
                        }
                    }
                }

                if branch.guard_ == nil { nextBranchFlowState = cumulativeFalseState }

                if let subjectLocalBinding, subjectLocalBinding.isStable {
                    if let firstTrueState = trueFlowStates.first {
                        var branchFlowState = firstTrueState
                        for trueState in trueFlowStates.dropFirst() {
                            branchFlowState = ctx.dataFlow.merge(branchFlowState, trueState)
                        }

                        if hasExplicitNullBranch, !isNullBranch,
                           ctx.dataFlow.resolvedTypeFromFlowState(
                               branchFlowState,
                               reference: subjectLocalBinding.symbol,
                               types: sema.types
                           ) == nil
                        {
                            branchFlowState = ctx.dataFlow.whenNonNullBranchState(
                                subjectSymbol: subjectLocalBinding.symbol,
                                subjectType: subjectLocalBinding.type,
                                base: branchFlowState,
                                sema: sema
                            )
                        }

                        branchCtx = ctx.copying(flowState: branchFlowState)
                        driver.exprChecker.applyFlowStateToLocals(
                            branchFlowState,
                            locals: &branchLocals,
                            sema: sema
                        )

                        if subjectLocalBinding.symbol.properties.isEmpty,
                           let narrowedType = ctx.dataFlow.resolvedTypeFromFlowState(
                            branchFlowState,
                               reference: subjectLocalBinding.symbol,
                               types: sema.types
                        ) {
                            branchLocals[subjectLocalBinding.name] = (
                                narrowedType,
                                subjectLocalBinding.symbol.root,
                                subjectLocalBinding.isMutable,
                                true
                            )
                            if subjectIsImplicitReceiverThis {
                                branchCtx = branchCtx.copying(implicitReceiverType: narrowedType)
                            }
                        }
                    } else if hasExplicitNullBranch, !isNullBranch {
                        let nonNullState = ctx.dataFlow.whenNonNullBranchState(
                            subjectSymbol: subjectLocalBinding.symbol,
                            subjectType: subjectLocalBinding.type,
                            base: ctx.flowState.includingMembers(from: locals),
                            sema: sema
                        )
                        branchCtx = ctx.copying(flowState: nonNullState)
                        driver.exprChecker.applyFlowStateToLocals(nonNullState, locals: &branchLocals, sema: sema)
                        if subjectIsImplicitReceiverThis,
                           let narrowedType = ctx.dataFlow.resolvedTypeFromFlowState(
                               nonNullState,
                               reference: subjectLocalBinding.symbol
                           )
                        {
                            branchCtx = branchCtx.copying(implicitReceiverType: narrowedType)
                        }
                    }
                }

                if let guardExpr = branch.guard_ {
                    if branch.conditions.count > 1 {
                        ctx.sema.diagnostics.error(
                            "KSWIFTK-SEMA-0447",
                            "A comma-separated list of conditions in a when branch cannot have a guard.",
                            range: ast.arena.exprRange(guardExpr)
                        )
                    }
                    let guardType = driver.inferExpr(guardExpr, ctx: branchCtx, locals: &branchLocals)
                    if !sema.types.isSubtype(guardType, boolType), guardType != sema.types.errorType {
                        ctx.sema.diagnostics.error(
                            "KSWIFTK-SEMA-0074",
                            "When branch guard condition must be a Boolean expression.",
                            range: ast.arena.exprRange(guardExpr)
                        )
                    }
                }

                let branchBodyCtx = branchCtx
                let branchBodyLocals = branchLocals
                var branchBodyType = driver.inferExpr(branch.body, ctx: branchCtx, locals: &branchLocals, expectedType: expectedType, isStatementContext: isStatementContext)
                if let companionType = driver.helpers.retypeBranchClassObjectValue(
                    branch.body, currentType: branchBodyType, ast: ctx.ast, sema: ctx.sema
                ) {
                    branchBodyType = companionType
                }
                branchTypes.append(branchBodyType)
                allBranchLocals.append(branchLocals)
                pendingBranchRetries.append((branch.body, branchBodyCtx, branchBodyLocals))
            }

            if let elseExpr {
                var elseLocals = locals
                var elseCtx = ctx
                if let subjectLocalBinding, subjectLocalBinding.isStable, hasExplicitNullBranch {
                    let elseFlowState = ctx.dataFlow.whenElseState(
                        subjectSymbol: subjectLocalBinding.symbol,
                        subjectType: subjectLocalBinding.type,
                        hasExplicitNullBranch: hasExplicitNullBranch,
                        base: ctx.flowState.includingMembers(from: locals), sema: sema
                    )
                    elseCtx = ctx.copying(flowState: elseFlowState)
                    driver.exprChecker.applyFlowStateToLocals(elseFlowState, locals: &elseLocals, sema: sema)
                    if subjectIsImplicitReceiverThis,
                       let narrowedType = ctx.dataFlow.resolvedTypeFromFlowState(
                           elseFlowState,
                           reference: subjectLocalBinding.symbol
                       )
                    {
                        elseCtx = elseCtx.copying(implicitReceiverType: narrowedType)
                    }
                }
                let elseBodyCtx = elseCtx
                let elseBodyLocals = elseLocals
                var elseBodyType = driver.inferExpr(elseExpr, ctx: elseCtx, locals: &elseLocals, expectedType: expectedType, isStatementContext: isStatementContext)
                if let companionType = driver.helpers.retypeBranchClassObjectValue(
                    elseExpr, currentType: elseBodyType, ast: ctx.ast, sema: ctx.sema
                ) {
                    elseBodyType = companionType
                }
                branchTypes.append(elseBodyType)
                allBranchLocals.append(elseLocals)
                pendingBranchRetries.append((elseExpr, elseBodyCtx, elseBodyLocals))
            }

            retryFailedBranchesAgainstSiblings(
                pendingBranchRetries,
                branchTypes: &branchTypes,
                allBranchLocals: &allBranchLocals
            )

            let summary = WhenBranchSummary(
                coveredSymbols: covered, hasElse: elseExpr != nil,
                hasNullCase: hasNullCase, hasTrueCase: hasTrueCase,
                hasFalseCase: hasFalseCase, coveredTypeSymbols: coveredTypeSymbols,
                coveredTypeCheckTypes: coveredTypeCheckTypes,
                negatedTypeCheckTypes: negatedTypeCheckTypes
            )
            let isExhaustive = ctx.dataFlow.isWhenExhaustive(
                subjectType: subjectType,
                branches: summary,
                sema: sema,
                valueFacts: subjectValueFacts
            )
            sema.bindings.bindWhenExhaustiveness(id, isExhaustive: isExhaustive)
            let allowsLegacyStatement = driver.compilationContext?.options.frontendFlags
                .contains(CompilerOptions.legacyNonExhaustiveWhenFlag) == true
            if !isExhaustive,
               isStatementContext,
               allowsLegacyStatement || !ctx.dataFlow.subjectRequiresStatementExhaustiveness(subjectType: subjectType, sema: sema)
            {
            } else if !isExhaustive {
                let hasQualifiedObjectCondition = branches.contains { branch in
                    branch.conditions.contains { conditionID in
                        guard let conditionExpr = ast.arena.expr(conditionID) else {
                            return false
                        }
                        if case .memberCall = conditionExpr {
                            return true
                        }
                        return false
                    }
                }
                if !hasQualifiedObjectCondition,
                   let missingBranches = ctx.dataFlow.missingSealedBranches(
                       subjectType: subjectType,
                       branches: summary,
                       sema: sema,
                       valueFacts: subjectValueFacts
                   )
                {
                    let missingNames = missingBranches.map { interner.resolve($0) }.sorted()
                    let missingList = missingNames.joined(separator: ", ")
                    ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0071",
                        "Non-exhaustive when expression on sealed type. Missing branches: \(missingList).",
                        range: range
                    )
                } else {
                    ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0004",
                        "Non-exhaustive when expression.",
                        range: range
                    )
                }
            }

            return finishWhen(
                isExhaustive: isExhaustive, branchTypes: branchTypes,
                allBranchLocals: allBranchLocals, locals: &locals
            )
        } else {
            var branchTypes: [TypeID] = []
            var pendingBranchRetries: [(body: ExprID, ctx: TypeInferenceContext, locals: LocalBindings)] = []
            var allBranchLocals: [LocalBindings] = []
            var hasTrueCase = false
            var hasFalseCase = false
            var cumulativeFalseState = ctx.flowState.includingMembers(from: locals)
            for branch in branches {
                var branchLocals = locals
                var condCtx = ctx.copying(flowState: cumulativeFalseState)
                condCtx.isConditionallyEvaluated = false
                driver.exprChecker.applyFlowStateToLocals(cumulativeFalseState, locals: &branchLocals, sema: sema)
                var branchCtx = condCtx
                var trueStates: [DataFlowState] = []
                for cond in branch.conditions {
                    let condType = driver.inferExpr(cond, ctx: condCtx, locals: &branchLocals, expectedType: boolType)
                    if !sema.types.isSubtype(condType, boolType), condType != sema.types.errorType {
                        ctx.sema.diagnostics.error(
                            "KSWIFTK-SEMA-0032",
                            "Subject-less when branch condition must be a Boolean expression.",
                            range: branch.range
                        )
                    }
                    let condBranch = ctx.dataFlow.branchOnCondition(
                        cond, base: cumulativeFalseState, locals: branchLocals,
                        ast: ast, sema: sema, interner: interner, scope: ctx.scope
                    )
                    trueStates.append(condBranch.trueState)
                    cumulativeFalseState = condBranch.falseState
                    condCtx = ctx.copying(flowState: cumulativeFalseState)
                    driver.exprChecker.applyFlowStateToLocals(cumulativeFalseState, locals: &branchLocals, sema: sema)
                    if let condExpr = ast.arena.expr(cond) {
                        switch condExpr {
                        case .boolLiteral(true, _) where branch.guard_ == nil:
                            hasTrueCase = true
                        case .boolLiteral(false, _) where branch.guard_ == nil:
                            hasFalseCase = true
                        default:
                            break
                        }
                    }
                }
                if let firstTrue = trueStates.first {
                    var joinedState = firstTrue
                    for state in trueStates.dropFirst() {
                        joinedState = ctx.dataFlow.merge(joinedState, state)
                    }
                    branchCtx = ctx.copying(flowState: joinedState)
                    branchLocals = locals
                    driver.exprChecker.applyFlowStateToLocals(joinedState, locals: &branchLocals, sema: sema)
                }

                if let guardExpr = branch.guard_ {
                    ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0448",
                        "When branch guards are only allowed in 'when' with a subject.",
                        range: ast.arena.exprRange(guardExpr)
                    )
                    _ = driver.inferExpr(guardExpr, ctx: branchCtx, locals: &branchLocals)
                }

                let branchBodyCtx = branchCtx
                let branchBodyLocals = branchLocals
                var branchBodyType = driver.inferExpr(branch.body, ctx: branchCtx, locals: &branchLocals, expectedType: expectedType, isStatementContext: isStatementContext)
                if let companionType = driver.helpers.retypeBranchClassObjectValue(
                    branch.body, currentType: branchBodyType, ast: ctx.ast, sema: ctx.sema
                ) {
                    branchBodyType = companionType
                }
                branchTypes.append(branchBodyType)
                allBranchLocals.append(branchLocals)
                pendingBranchRetries.append((branch.body, branchBodyCtx, branchBodyLocals))
            }

            if let elseExpr {
                var elseLocals = locals
                let elseCtx = ctx.copying(flowState: cumulativeFalseState)
                driver.exprChecker.applyFlowStateToLocals(cumulativeFalseState, locals: &elseLocals, sema: sema)
                let elseBodyCtx = elseCtx
                let elseBodyLocals = elseLocals
                var elseBodyType = driver.inferExpr(elseExpr, ctx: elseCtx, locals: &elseLocals, expectedType: expectedType, isStatementContext: isStatementContext)
                if let companionType = driver.helpers.retypeBranchClassObjectValue(
                    elseExpr, currentType: elseBodyType, ast: ctx.ast, sema: ctx.sema
                ) {
                    elseBodyType = companionType
                }
                branchTypes.append(elseBodyType)
                allBranchLocals.append(elseLocals)
                pendingBranchRetries.append((elseExpr, elseBodyCtx, elseBodyLocals))
            }

            retryFailedBranchesAgainstSiblings(
                pendingBranchRetries,
                branchTypes: &branchTypes,
                allBranchLocals: &allBranchLocals
            )

            let summary = WhenBranchSummary(
                coveredSymbols: [], hasElse: elseExpr != nil,
                hasNullCase: false, hasTrueCase: hasTrueCase,
                hasFalseCase: hasFalseCase
            )
            let isExhaustive = ctx.dataFlow.isWhenExhaustive(subjectType: boolType, branches: summary, sema: sema)
            sema.bindings.bindWhenExhaustiveness(id, isExhaustive: isExhaustive)
            if !isExhaustive, !isStatementContext {
                ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0004",
                    "Non-exhaustive when expression.",
                    range: range
                )
            }

            return finishWhen(
                isExhaustive: isExhaustive, branchTypes: branchTypes,
                allBranchLocals: allBranchLocals, locals: &locals
            )
        }
    }
}
