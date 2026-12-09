extension ExprTypeChecker {
    func contextualCompoundAssignmentValueType(
        op: CompoundAssignOp,
        receiverType: TypeID,
        valueExpr: ExprID,
        originalType: TypeID,
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID {
        let sema = ctx.sema
        let checker = driver.callChecker
        let originalIsError = originalType == sema.types.errorType
        let isInferableNestedCall = checker.isInferableNestedCallExpr(valueExpr, ast: ctx.ast)
        let originalContainsNothing = isInferableNestedCall && !originalIsError
            && checker.typeContainsNothingType(originalType, sema: sema)
        let initialGate = LeanCompoundContextualArgumentPlanner.gate(
            isInferableNestedCall: isInferableNestedCall,
            originalIsError: originalIsError,
            originalContainsNothing: originalContainsNothing,
            hasCandidates: false,
            originalResolutionClean: false
        )
        guard initialGate.eligible else { return originalType }

        let names = operatorFunctionNames(for: op, interner: ctx.interner)
        let call = CallExpr(
            range: range, calleeName: names[0], args: [CallArg(type: originalType)],
            dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type),
            isOperatorCall: true
        )
        let candidates = collectOperatorCandidates(
            names: names, receiverType: receiverType, call: call, locals: locals, ctx: ctx
        )
        guard !candidates.isEmpty else { return originalType }
        let originalResolution = ctx.resolver.resolveCall(
            candidates: candidates,
            call: call,
            expectedType: nil,
            implicitReceiverType: receiverType,
            ctx: sema
        )
        let originalResolutionClean = originalResolution.chosenCallee != nil && originalResolution.diagnostic == nil
        let retryGate = LeanCompoundContextualArgumentPlanner.gate(
            isInferableNestedCall: isInferableNestedCall,
            originalIsError: originalIsError,
            originalContainsNothing: originalContainsNothing,
            hasCandidates: true,
            originalResolutionClean: originalResolutionClean
        )
        guard retryGate.shouldRetry else { return originalType }

        let candidateFacts = contextualCompoundAssignmentCandidateFacts(
            candidates: candidates,
            valueExpr: valueExpr,
            originalType: originalType,
            originalIsError: originalIsError,
            receiverType: receiverType,
            range: range,
            ctx: ctx
        )
        let expectedPlan = LeanCompoundContextualArgumentPlanner.expectedPlan(
            originalIsError: originalIsError,
            candidates: candidateFacts
        )
        guard expectedPlan.hasUniqueExpected, let expectedType = expectedPlan.expectedType else {
            return originalType
        }
        let valueRange = ctx.ast.arena.exprRange(valueExpr)
        let removedDiagnostics = valueRange.map {
            sema.diagnostics.removeErrorDiagnostics(containedIn: $0)
        } ?? []
        let diagnosticsCheckpoint = sema.diagnostics.checkpoint()
        let recoveredType = driver.inferExpr(
            valueExpr, ctx: ctx, locals: &locals, expectedType: expectedType
        )
        let retryEmittedError = sema.diagnostics.diagnostics
            .dropFirst(diagnosticsCheckpoint)
            .contains { $0.severity == .error }
        let shouldRestore = LeanCompoundContextualArgumentPlanner.shouldRestoreDiagnostics(
            retryEmittedError: retryEmittedError,
            recoveredIsError: recoveredType == sema.types.errorType,
            recoveredContainsError: checker.typeContainsErrorType(recoveredType, sema: sema),
            hasRemovedDiagnostics: !removedDiagnostics.isEmpty
        )
        if shouldRestore {
            for diagnostic in removedDiagnostics {
                sema.diagnostics.emit(diagnostic)
            }
        }
        return recoveredType
    }

    /// Collects the Swift oracle facts consumed by Lean in candidate order.
    private func contextualCompoundAssignmentCandidateFacts(
        candidates: [SymbolID],
        valueExpr: ExprID,
        originalType: TypeID,
        originalIsError: Bool,
        receiverType: TypeID,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> [LeanCompoundContextualArgumentPlanner.CandidateFacts] {
        let sema = ctx.sema
        let checker = driver.callChecker
        return candidates.map { candidate in
            var hasUnarySignature = false
            var hasParameterType = false
            var typeVariableFree = false
            var hasConcreteExpectedType = false
            var hasClassTypePair = false
            var expectedType: TypeID?
            var projectionFacts: [LeanCompoundContextualArgumentPlanner.ProjectionFact] = []

            if let signature = sema.symbols.functionSignature(for: candidate),
               signature.parameterTypes.count == 1
            {
                hasUnarySignature = true
                if let parameterType = checker.lambdaLiteralExpectedType(
                    at: 0, args: [CallArgument(expr: valueExpr)], callRange: range,
                    candidates: [candidate], receiverType: receiverType,
                    resolver: ctx.resolver, sema: sema, ctx: ctx
                ).type {
                    hasParameterType = true
                    typeVariableFree = !ctx.resolver.containsTypeVariable(
                        parameterType,
                        typeVarBySymbol: sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols),
                        typeSystem: sema.types
                    )
                    if typeVariableFree {
                        if originalIsError {
                            expectedType = parameterType
                        } else if let concreteExpectedType = checker.concreteNestedCallExpectedType(
                            originalArgumentType: originalType, boundType: parameterType, sema: sema
                        ) {
                            hasConcreteExpectedType = true
                            expectedType = concreteExpectedType
                            if case let .classType(originalClass) = sema.types.kind(of: originalType),
                               case let .classType(expectedClass) = sema.types.kind(of: concreteExpectedType)
                            {
                                hasClassTypePair = true
                                for (original, expected) in zip(originalClass.args, expectedClass.args) {
                                    let originalKind = contextualCompoundAssignmentProjectionKind(original)
                                    let expectedKind = contextualCompoundAssignmentProjectionKind(expected)
                                    let payloadContainsNothing: Bool
                                    switch original {
                                    case let .invariant(type), let .out(type), let .in(type):
                                        payloadContainsNothing = checker.typeContainsNothingType(type, sema: sema)
                                    case .star:
                                        payloadContainsNothing = false
                                    }
                                    let projectionFact = LeanCompoundContextualArgumentPlanner.ProjectionFact(
                                        original: originalKind,
                                        expected: expectedKind,
                                        payloadContainsNothing: payloadContainsNothing,
                                        projectionsEqual: original == expected
                                    )
                                    projectionFacts.append(projectionFact)
                                    let prefixPlan = LeanCompoundContextualArgumentPlanner.expectedPlan(
                                        originalIsError: false,
                                        candidates: [LeanCompoundContextualArgumentPlanner.CandidateFacts(
                                            hasUnarySignature: true,
                                            hasParameterType: true,
                                            typeVariableFree: true,
                                            hasConcreteExpectedType: true,
                                            hasClassTypePair: true,
                                            expectedType: concreteExpectedType,
                                            projections: [projectionFact]
                                        )]
                                    )
                                    if !prefixPlan.hasUniqueExpected { break }
                                }
                            }
                        }
                    }
                }
            }

            return LeanCompoundContextualArgumentPlanner.CandidateFacts(
                hasUnarySignature: hasUnarySignature,
                hasParameterType: hasParameterType,
                typeVariableFree: typeVariableFree,
                hasConcreteExpectedType: hasConcreteExpectedType,
                hasClassTypePair: hasClassTypePair,
                expectedType: expectedType,
                projections: projectionFacts
            )
        }
    }

    private func contextualCompoundAssignmentProjectionKind(
        _ argument: TypeArg
    ) -> LeanCompoundContextualArgumentPlanner.ProjectionKind {
        switch argument {
        case .invariant: .invariant
        case .out: .out
        case .in: .in
        case .star: .star
        }
    }
}
