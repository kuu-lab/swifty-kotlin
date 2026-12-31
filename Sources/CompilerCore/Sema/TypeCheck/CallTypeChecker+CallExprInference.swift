// swiftlint:disable file_length

// swiftlint:disable type_body_length
extension CallTypeChecker {
    /// A bare type parameter that is not lexically in scope is an enclosing
    /// call's inference variable handed down as contextual evidence — for
    /// example the vararg element `T` the inner call sees in
    /// `arrayOf(arrayOf(1))`. Decomposition maps it through the callee's own
    /// symbol table, where a same-named variable collapses into a vacuous
    /// self-constraint and the KUU-3937 pin then binds it to the *symbol*,
    /// leaking `typeParam` into the substitution (`Array<T>` degrading to
    /// `Array<Any>`). A foreign variable carries no usable bound here, so the
    /// call is checked without an expected type instead. Lexical parameters
    /// (e.g. a recursive call's own `T`, or a class parameter like
    /// `POS(element, element)` inside `class POS<E>`) keep their pin.
    func dropForeignTypeParamExpectedType(_ expectedType: TypeID, ctx: TypeInferenceContext) -> TypeID? {
        guard case let .typeParam(parameter) = ctx.sema.types.kind(of: expectedType),
              parameter.capture == nil,
              !driver.helpers.lexicalTypeParameterSymbols(in: ctx).contains(parameter.symbol)
        else {
            return expectedType
        }
        return nil
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func inferCallExpr(
        _ id: ExprID,
        calleeID: ExprID,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID] = []
    ) -> TypeID {
        ctx.sema.types.attribution?.increment(.callSites)
        let ast = ctx.ast
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)

        var expectedType = expectedType
        if let expected = expectedType {
            expectedType = dropForeignTypeParamExpectedType(expected, ctx: ctx)
        }

        defer { recordFlowBuilderEmitAll(id, args: args, ctx: ctx) }

        let calleeExpr = ast.arena.expr(calleeID)
        let calleeName: InternedString? = if case let .nameRef(name, _) = calleeExpr {
            name
        } else {
            nil
        }
        // `(D::f)(x)` invokes the reference value; `D::f` is not the qualified
        // function name `D.f`, so it must not feed FQ-name candidate lookup.
        let calleePath: [InternedString]? = if case .callableRef = calleeExpr {
            nil
        } else {
            qualifiedCalleePath(for: calleeID, ast: ast)
        }

        // `G<Int>.member` wraps `G<Int>` in a marked `.call` so the type
        // arguments survive parsing. Resolve it as a classifier qualifier
        // before any callee-name-driven special case can claim the name.
        if ast.arena.isTypeQualifierCall(id),
           let qualifierType = inferTypeQualifierCallExpr(
               id, calleeID: calleeID, range: range, ctx: ctx
           )
        {
            return qualifierType
        }

        if calleeName == knownNames.annotationArrayLiteralMarker {
            if expectedType == nil, let boundType = sema.bindings.exprTypes[id],
               sema.bindings.callBindings[id] != nil { return boundType }
            var factoryName = "arrayOf"
            if let expectedType,
               case let .classType(array) = sema.types.kind(of: sema.types.makeNonNullable(expectedType)),
               let name = sema.symbols.symbol(array.classSymbol)?.name,
               primitiveArrayElementType(className: name, sema: sema, interner: interner) != nil {
                let text = interner.resolve(name)
                factoryName = text.prefix(1).lowercased() + text.dropFirst() + "Of"
            }
            let kotlin = ast.arena.appendExpr(.nameRef(interner.intern("kotlin"), range))
            let factory = ast.arena.appendExpr(.memberCall(receiver: kotlin, callee: interner.intern(factoryName),
                                                           typeArgs: [], args: [], range: range))
            return inferCallExpr(id, calleeID: factory, args: args, range: range,
                                 ctx: ctx, locals: &locals, expectedType: expectedType)
        }

        if let inferred = inferContextOfCall(
            id,
            args: args,
            range: range,
            ctx: ctx,
            locals: locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let builderType = inferReceiverBuilderCall(
            id, calleeName: calleeName, args: args, range: range,
            ctx: ctx, locals: &locals, expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs
        ) {
            return builderType
        }
        if let memberType = inferPostponedImplicitReceiverMemberCall(
            id, calleeName: calleeName, args: args, range: range,
            ctx: ctx, locals: &locals, expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs
        ) {
            return memberType
        }
        if let customBuilderType = inferExperimentalBuilderCallExpr(
            id,
            calleeName: calleeName,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs
        ) {
            return customBuilderType
        }

        if let inferred = inferContextHelperCall(
            id,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferBundledProduceCall(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferProduceCall(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferSuspendCoroutineIntrinsicCall(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName,
            calleePath: calleePath
        ) {
            return inferred
        }

        if let inferred = inferSuspendCoroutineCall(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferSuspendLambdaLiteralCall(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferFlowBuilderCall(
            id,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = postponeFlowEmitAsConstraint(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferEmitInFlowScopeCall(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferArrayConstructorCall(
            id,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferAtomicIntArrayCall(
            id,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferAtomicLongArrayCall(
            id,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferEnumStdlibSpecialCall(
            id,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferMinMaxOfCall(
            id,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferContractCall(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            calleeName: calleeName,
            calleePath: calleePath
        ) {
            return inferred
        }

        let compareBySelectorArguments = resolveCompareBySelectorArguments(
            calleeName: calleeName, args: args, ctx: ctx, locals: &locals
        )

        if let inferred = inferCompareBySelectorsCall(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName,
            compareBySelectorArguments: compareBySelectorArguments
        ) {
            return inferred
        }

        if let inferred = inferCompareByPairCall(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName,
            compareBySelectorArguments: compareBySelectorArguments
        ) {
            return inferred
        }

        if let inferred = inferCompareByVarargCall(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferCompareBySingleSelectorCall(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName
        ) {
            return inferred
        }

        if let inferred = inferNaturalOrderCall(
            id,
            args: args,
            ctx: ctx,
            locals: locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName
        ) {
            return inferred
        }

        var samFactoryCandidates: [SymbolID]?
        var preInferredSamSiblingTypes: [Int: TypeID] = [:]
        let samConstructorName = calleeName ?? calleePath?.last
        if let samConstructorName,
           let samCallType = inferSamConvertedCallExpr(
               id,
               calleeName: samConstructorName,
               qualifiedName: calleePath,
               args: args,
               range: range,
               ctx: ctx,
               locals: &locals,
               expectedType: expectedType,
               explicitTypeArgs: explicitTypeArgs,
               samFactoryCandidates: &samFactoryCandidates,
               inferredNonSamArgTypes: &preInferredSamSiblingTypes
           )
        {
            sema.bindings.bindExprType(id, type: samCallType)
            return samCallType
        }

        var candidates: [SymbolID] = []
        var constructorTypeAlias: SymbolID?
        var implicitReceiverScopeCandidates: [SymbolID] = []
        var callImplicitReceiverType = ctx.implicitReceiverType
        var memberExtensionReceiverMarks: [SymbolID: SymbolID] = [:]
        var mergedImplicitReceiverMembers: [SymbolID] = []
        var callInvisible: [SemanticSymbol] = []
        var knownApplicableImplicitMembers: Set<SymbolID> = []
        var typeNameCompanionInvokeCandidates: Set<SymbolID> = []
        var typeNameCompanionInvokeReceiverType: TypeID?
        var preferredInheritedNestedConstructors: Set<SymbolID> = []
        var outerNestedConstructorFallbacks: Set<SymbolID> = []
        var typeAliasConstructor: TypeAliasConstructorContext?

        if let inferred = collectCallExprCandidates(
            id,
            args: args,
            range: range,
            ctx: ctx,
            locals: locals,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName,
            calleePath: calleePath,
            candidates: &candidates,
            constructorTypeAlias: &constructorTypeAlias,
            typeAliasConstructor: &typeAliasConstructor,
            implicitReceiverScopeCandidates: &implicitReceiverScopeCandidates,
            callImplicitReceiverType: &callImplicitReceiverType,
            memberExtensionReceiverMarks: &memberExtensionReceiverMarks,
            mergedImplicitReceiverMembers: &mergedImplicitReceiverMembers,
            callInvisible: &callInvisible,
            knownApplicableImplicitMembers: &knownApplicableImplicitMembers,
            typeNameCompanionInvokeCandidates: &typeNameCompanionInvokeCandidates,
            typeNameCompanionInvokeReceiverType: &typeNameCompanionInvokeReceiverType,
            preferredInheritedNestedConstructors: &preferredInheritedNestedConstructors,
            outerNestedConstructorFallbacks: &outerNestedConstructorFallbacks
        ) {
            return inferred
        }

        if let samFactoryCandidates {
            candidates = candidates.filter { samFactoryCandidates.contains($0) }
        }

        driver.inferDelegatedForwardingMethodReturnTypesIfNeeded(for: candidates)

        if let inferred = inferCompareValuesByCall(
            id,
            args: args,
            ctx: ctx,
            locals: &locals,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName,
            candidates: candidates
        ) {
            return inferred
        }

        applyImplicitReceiverPredicateCandidatePreference(
            args: args,
            ctx: ctx,
            calleeName: calleeName,
            candidates: &candidates,
            implicitReceiverScopeCandidates: implicitReceiverScopeCandidates
        )

        if let calleeName,
           let implicitReceiverResult = tryBindImplicitReceiverCollectionMemberCall(
               id,
               calleeName: calleeName,
               args: args,
               range: range,
               ctx: ctx,
               locals: &locals,
               expectedType: expectedType,
               explicitTypeArgs: explicitTypeArgs
           )
        {
            return implicitReceiverResult
        }

        if let inferred = inferLocalInvokeOperatorCall(
            id,
            calleeID: calleeID,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName
        ) {
            return inferred
        }

        preferScopeCandidatesForInapplicableImplicitMembers(
            args: args,
            callRange: range,
            calleeName: calleeName,
            scopeCandidates: implicitReceiverScopeCandidates,
            candidates: &candidates,
            receiverType: &callImplicitReceiverType,
            ctx: ctx,
            locals: locals
        )

        if shouldFallThroughFromInapplicableLocalFunctionsToImplicitCallableProperty(
            candidates: candidates,
            args: args,
            calleeName: calleeName,
            locals: locals,
            ctx: ctx
        ) {
            candidates = []
            callImplicitReceiverType = nil
        }

        var argumentContextCandidates = implicitReceiverLambdaContextCandidates(
            candidates, args: args, explicitTypeArgs: explicitTypeArgs,
            receiverType: callImplicitReceiverType, ctx: ctx
        )
        var argumentContextReceiverType = callImplicitReceiverType
        var preInferredCallableCalleeType: TypeID?
        let localsBeforeCallee = locals
        var branchCalleeContextType: TypeID?
        // A call whose callee is another call or indexed access can be an
        // implicit `invoke` chain. Resolve its receiver type before checking
        // trailing lambdas so the selected operator's parameter supplies their
        // expected type (including a receiver function type's `this`). Keep
        // named calls on the ordinary candidate path so constructor and
        // companion `invoke` precedence remains unchanged.
        // Other nameless callees are inferred here too: Kotlin evaluates the
        // callee before the arguments, so a cast inside it — `(a as String)(a)`
        // — must already narrow the receiver for argument checking. Lambdas
        // and callable references still need the contextual type built from
        // the argument list, so they stay on the deferred path inside
        // `inferCallableValueCall`.
        if candidates.isEmpty, calleeName == nil,
           let calleeExpr, !calleeExpr.isLambdaOrCallableRef {
            let calleeCheckpoint = sema.diagnostics.checkpoint()
            var calleeCtx = ctx
            calleeCtx.isConditionallyEvaluated = ctx.receiverConditionallyEvaluated
            let calleeType = driver.inferExpr(calleeID, ctx: calleeCtx, locals: &locals)
            let needsCallableReferenceContext = sema.diagnostics.diagnostics
                .dropFirst(calleeCheckpoint)
                .contains { diagnostic in
                    diagnostic.severity == .error
                        && diagnostic.code == "KSWIFTK-TYPE-0001"
                        && diagnostic.message == "No unambiguous callable reference matches the expected function type."
                }
            if needsCallableReferenceContext,
               let branchContextType = callableReferenceBranchContext(
                   calleeID, ctx: ctx, expectedReturnType: expectedType
               )
            {
                sema.diagnostics.rollback(to: calleeCheckpoint)
                branchCalleeContextType = branchContextType
            } else {
                // The callee type is already known here. Keep it for the
                // callable-value fallback below even when no nominal `invoke`
                // candidate exists — function types expose none for ordinary
                // candidate collection — so `inferCallableValueCall` does not
                // re-infer, and re-pay for, the whole callee chain at every
                // call-spine level (KUU-4342).
                preInferredCallableCalleeType = calleeType
                // An unparenthesized call can continue a safe selector's
                // conditional evaluation. Only a selected ordinary member
                // with a non-null callable result proves that the nullable
                // expression type comes from the safe wrapper, not from the
                // callable declaration itself.
                if explicitTypeArgs.isEmpty,
                   !ast.arena.isParenthesized(calleeID),
                   case .safeMemberCall = calleeExpr,
                   let selected = sema.bindings.callBinding(for: calleeID)?.chosenCallee,
                   sema.symbols.symbol(selected)?.kind == .function,
                   sema.symbols.isSourceBackedSymbol(selected),
                   !sema.symbols.isSyntheticStubSymbol(selected),
                   let signature = sema.symbols.functionSignature(for: selected),
                   signature.typeParameterSymbols.isEmpty,
                   case let .functionType(function) = sema.types.kind(of: signature.returnType),
                   function.nullability == .nonNull, function.receiver == nil,
                   function.contextReceivers.isEmpty, !function.isSuspend,
                   sema.types.makeNullable(signature.returnType) == calleeType
                {
                    // Reuse safe invocation's conditional-argument flow and
                    // nullable result; the callee was already inferred above.
                    let result = inferMemberCallImpl(
                        id, receiverID: calleeID, calleeName: knownNames.invoke,
                        args: args, range: range, ctx: ctx, locals: &locals,
                        expectedType: expectedType, explicitTypeArgs: [], safeCall: true,
                        preInferredReceiverType: calleeType
                    )
                    if result != sema.types.errorType {
                        guard sema.bindings.callableValueCallBinding(for: id) != nil else {
                            sema.diagnostics.error(
                                "KSWIFTK-SEMA-0002", "No viable overload found for call.", range: range
                            )
                            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
                        }
                        sema.bindings.markImplicitSafeChainInvoke(id)
                    }
                    return result
                }
                let argumentLabels = args.map(\.label)
                let invokeCandidates = contextApplicableCallCandidates(
                    implicitInvokeOperatorCandidates(
                        for: calleeType,
                        ctx: ctx,
                        argumentLabels: argumentLabels
                    ),
                    ctx: ctx,
                    argumentLabels: argumentLabels
                )
                if !invokeCandidates.isEmpty {
                    argumentContextCandidates = invokeCandidates
                    argumentContextReceiverType = calleeType
                }
            }
        }

        // KUU-4310: on a function-typed implicit receiver, unqualified
        // `invoke(args)` is the implicit-receiver member `this.invoke`.
        // Kotlin's call tower resolves receiver members before every
        // lexical/import scope tier, so an applicable scope-level `invoke`
        // must not win merely by resolving — function types expose no
        // nominal `invoke` member for ordinary candidate collection to
        // rank. Probe `this.invoke` before arguments are prepared for the
        // ordinary candidates; a failed probe rolls its bindings back and
        // argument preparation below re-infers the arguments, while the
        // KUU-4271 post-failure fallback still covers scope candidates
        // that all fail. A same-named local function occupies a nearer
        // tower level and keeps its priority through the ordinary path
        // (`collectCallExprCandidates` reduces `candidates` to it), and a
        // same-named local *value* — parameter, property, variable —
        // shadows both the receiver member and the probe outright.
        if let calleeName,
           calleeName == knownNames.invoke,
           !ast.arena.isInfixCall(id),
           locals[calleeName].map({ local in
               ctx.cachedSymbol(local.symbol)?.flags.contains(.localFunction) == true
           }) ?? true,
           !candidates.contains(where: { candidate in
               ctx.cachedSymbol(candidate)?.flags.contains(.localFunction) == true
           }),
           let recovered = probeFunctionTypeReceiverInvoke(
               id,
               calleeName: calleeName,
               args: args,
               range: range,
               ctx: ctx,
               locals: &locals,
               explicitTypeArgs: explicitTypeArgs
           )
        {
            sema.bindings.bindExprType(id, type: recovered)
            return recovered
        }

        if !explicitTypeArgs.isEmpty, argumentContextCandidates.count > 1 {
            let matching = argumentContextCandidates.filter { candidate in
                guard ctx.cachedSymbol(candidate)?.kind == .function,
                      let signature = sema.symbols.functionSignature(for: candidate)
                else { return true }
                return LeanParser.extensionCallTypeArgumentsMatch(
                    hasExplicitTypeArgs: true,
                    isConstructor: false,
                    typeParameterCount: signature.typeParameterSymbols.count,
                    classTypeParameterCount: signature.classTypeParameterCount,
                    explicitTypeArgCount: explicitTypeArgs.count
                )
            }
            if !matching.isEmpty {
                argumentContextCandidates = matching
            }
        }

        var expectedTypeOverrides: [Int: TypeID] = [:]
        var lambdaContextOverrides: [Int: TypeInferenceContext] = [:]
        let argumentDiagnosticsCheckpoint = sema.diagnostics.checkpoint()
        let originalArgumentLocals = locals
        if let samConstructorIndex = args.indices.first(where: {
            driver.callChecker.samConstructorLambdaArgument(args[$0].expr, ctx: ctx) != nil
        }) {
            for index in args.indices where index != samConstructorIndex {
                guard preInferredSamSiblingTypes[index] == nil,
                      !args[index].isSpread,
                      !driver.callChecker.isInferableNestedCallExpr(args[index].expr, ast: ast)
                else {
                    continue
                }
                switch ast.arena.expr(args[index].expr) {
                case .lambdaLiteral, .callableRef:
                    continue
                case .blockExpr where ast.arena.isAnonymousFunction(args[index].expr):
                    continue
                default:
                    break
                }
                let numericExpectedType = uniformNumericLiteralParameterType(
                    at: index,
                    argumentLabel: args[index].label,
                    candidates: argumentContextCandidates,
                    sema: sema
                )
                preInferredSamSiblingTypes[index] = driver.inferExpr(
                    args[index].expr,
                    ctx: ctx,
                    locals: &locals,
                    expectedType: numericExpectedType
                )
            }
        }
        let argumentContextTypeArgs = typeAliasConstructor.map {
            aliasConstructorArgumentContextTypes($0, explicitTypeArgs: explicitTypeArgs, sema: sema)
        } ?? explicitTypeArgs
        let withContextExpectedLambdaType = resolveWithContextExpectedLambdaType(
            calleeName: calleeName, args: args, callRange: range, candidates: argumentContextCandidates,
            expectedType: expectedType, ctx: ctx
        )
        let expectedTypeHintIndices = prepareCallExprArgumentContexts(
            args: args,
            callRange: range,
            ctx: ctx,
            expectedType: expectedType,
            explicitTypeArgs: argumentContextTypeArgs,
            calleeName: calleeName,
            candidates: argumentContextCandidates,
            locals: locals,
            preInferredArgumentTypes: preInferredSamSiblingTypes,
            withContextExpectedLambdaType: withContextExpectedLambdaType,
            receiverType: argumentContextReceiverType,
            expectedTypeOverrides: &expectedTypeOverrides,
            lambdaContextOverrides: &lambdaContextOverrides
        )

        // A projected write's covariant lower bound is an argument
        // context, not the receiver's readable upper. Reuse the ordinary
        // nested hint/rollback path when all mapped member candidates agree.
        let projectedNestedExpectedTypes: [Int: TypeID]
        if calleeName != nil, let receiver = argumentContextReceiverType {
            projectedNestedExpectedTypes = projectedNestedWriteExpectedTypes(
                candidates: argumentContextCandidates, receiverType: receiver,
                args: args, range: range, ctx: ctx
            )
            expectedTypeOverrides.merge(projectedNestedExpectedTypes) { _, lower in lower }
        } else {
            projectedNestedExpectedTypes = [:]
        }

        let callableValueType: TypeID? = if candidates.isEmpty, let calleeName {
            if let local = locals[calleeName] {
                local.type
            } else {
                implicitReceiverFunctionProperty(named: calleeName, ctx: ctx)?.type
            }
        } else {
            nil
        }
        if let callableValueType,
           let calleeFunctionType = sema.types.uniqueStructuralFunctionType(
               for: sema.types.makeNonNullable(callableValueType)
           ) {
            let expectedArgumentTypes: [TypeID]?
            if let receiver = calleeFunctionType.receiver,
               args.count == calleeFunctionType.params.count + 1 {
                expectedArgumentTypes = [receiver] + calleeFunctionType.params
            } else if args.count == calleeFunctionType.params.count {
                expectedArgumentTypes = calleeFunctionType.params
            } else {
                expectedArgumentTypes = nil
            }
            if let expectedArgumentTypes {
                for (index, argument) in args.enumerated()
                    where !argument.isSpread && argument.label == nil && expectedTypeOverrides[index] == nil
                {
                    guard expectedArgumentTypes.indices.contains(index) else { continue }
                    if case .lambdaLiteral = ast.arena.expr(argument.expr) {
                        expectedTypeOverrides[index] = expectedArgumentTypes[index]
                    } else if isInferableNestedCallExpr(argument.expr, ast: ast) {
                        expectedTypeOverrides[index] = expectedArgumentTypes[index]
                    }
                }
            }
        }

        let preparedArgs = prepareCallArguments(
            args: args,
            callRange: range,
            candidates: argumentContextCandidates,
            preInferredNonLambdaArgTypes: preInferredSamSiblingTypes,
            reusePreInferredNumericArguments: true,
            expectedTypeOverrides: expectedTypeOverrides,
            expectedTypeHintIndices: expectedTypeHintIndices,
            contextualCallResultType: ctx.isCallResultDiscarded && ctx.isUnitCoercionContext
                ? sema.types.unitType : expectedType,
            explicitTypeArgs: argumentContextTypeArgs,
            receiverType: argumentContextReceiverType,
            boundObjectDispatchReceiverCandidates: importedObjectDispatchReceiverCandidates(
                named: calleeName, candidates: candidates, ctx: ctx
            ).union(typeNameCompanionInvokeCandidates),
            lambdaContextOverrides: lambdaContextOverrides,
            ctx: ctx,
            locals: &locals
        )
        let argTypes = preparedArgs.argTypes

        if let branchCalleeContextType {
            var retryLocals = localsBeforeCallee
            preInferredCallableCalleeType = driver.inferExpr(
                calleeID, ctx: ctx, locals: &retryLocals, expectedType: branchCalleeContextType
            )
        }

        if let inferred = inferSourceBackedCollectionFactoryCall(
            id,
            args: args,
            ctx: ctx,
            locals: locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName,
            candidates: candidates,
            argTypes: argTypes
        ) {
            return inferred
        }

        applyIndexOfReceiverPreference(
            ctx: ctx,
            calleeName: calleeName,
            candidates: &candidates
        )

        if let inferred = resolveCallExprCandidates(
            id,
            calleeID: calleeID,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName,
            candidates: candidates,
            constructorTypeAlias: constructorTypeAlias,
            typeAliasConstructor: typeAliasConstructor,
            typeNameCompanionInvokeCandidates: typeNameCompanionInvokeCandidates,
            typeNameCompanionInvokeReceiverType: typeNameCompanionInvokeReceiverType,
            callImplicitReceiverType: callImplicitReceiverType,
            memberExtensionReceiverMarks: memberExtensionReceiverMarks,
            mergedImplicitReceiverMembers: mergedImplicitReceiverMembers,
            knownApplicableImplicitMembers: knownApplicableImplicitMembers,
            preferredInheritedNestedConstructors: preferredInheritedNestedConstructors,
            outerNestedConstructorFallbacks: outerNestedConstructorFallbacks,
            expectedTypeOverrides: expectedTypeOverrides,
            projectedNestedExpectedTypes: projectedNestedExpectedTypes,
            preparedArgs: preparedArgs,
            argTypes: argTypes
        ) {
            if inferred == sema.types.errorType, ctx.allowsLiftedCallExpectedTypeHints, !expectedTypeHintIndices.isEmpty {
                sema.diagnostics.rollback(to: argumentDiagnosticsCheckpoint)
                locals = originalArgumentLocals
                var retryContext = ctx
                retryContext.allowsLiftedCallExpectedTypeHints = false
                return driver.inferExpr(id, ctx: retryContext, locals: &locals, expectedType: expectedType)
            }
            return inferred
        }

        if let inferred = inferCallableValueCall(
            id,
            calleeID: calleeID,
            preInferredCalleeType: preInferredCallableCalleeType,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName,
            argTypes: argTypes,
            calleeScopeLocals: originalArgumentLocals
        ) {
            return inferred
        }

        if let inferred = inferImplicitReceiverFallbackCall(
            id,
            args: args,
            range: range,
            ctx: ctx,
            locals: &locals,
            expectedType: expectedType,
            explicitTypeArgs: explicitTypeArgs,
            calleeName: calleeName,
            memberExtensionReceiverMarks: &memberExtensionReceiverMarks
        ) {
            return inferred
        }

        if let firstInvisible = callInvisible.first, let calleeName {
            driver.helpers.emitVisibilityError(for: firstInvisible, name: interner.resolve(calleeName), range: range, diagnostics: ctx.sema.diagnostics)
        } else if let calleeName,
                  let privateMember = driver.helpers.inaccessiblePrivateImplicitReceiverMember(
                      named: calleeName, ctx: ctx
                  )
        {
            driver.helpers.emitVisibilityError(
                for: privateMember,
                name: interner.resolve(calleeName),
                range: range,
                diagnostics: ctx.sema.diagnostics
            )
        } else if let calleeName,
                  let privateClassifier = driver.helpers.inaccessiblePrivateNestedClassifier(
                      named: calleeName, ctx: ctx
                  )
        {
            driver.helpers.emitVisibilityError(
                for: privateClassifier,
                name: interner.resolve(calleeName),
                range: range,
                diagnostics: ctx.sema.diagnostics
            )
        } else {
            let nameStr = calleeName.map { interner.resolve($0) } ?? "<unknown>"
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0023",
                "Unresolved function '\(nameStr)'.",
                range: range
            )
        }
        sema.bindings.bindExprType(id, type: sema.types.errorType)
        return sema.types.errorType
    }

    private func callableReferenceBranchContext(
        _ id: ExprID, ctx: TypeInferenceContext, expectedReturnType: TypeID?
    ) -> TypeID? {
        let ast = ctx.ast
        let sema = ctx.sema
        func referenceOrThrow(_ id: ExprID) -> [ExprID]? {
            switch ast.arena.expr(id) {
            case .callableRef:
                [id]
            case .throwExpr:
                []
            case let .blockExpr(statements, trailing?, _) where statements.isEmpty:
                referenceOrThrow(trailing)
            default:
                nil
            }
        }

        let branchExpressions: [ExprID]
        switch ast.arena.expr(id) {
        case let .whenExpr(_, branches, elseExpr, _):
            guard !branches.isEmpty else { return nil }
            branchExpressions = branches.map(\.body) + (elseExpr.map { [$0] } ?? [])
        case let .ifExpr(_, thenExpr, elseExpr?, _):
            branchExpressions = [thenExpr, elseExpr]
        default:
            return nil
        }

        var resolvedReferenceTypes: [TypeID] = []
        for expression in branchExpressions {
            guard let references = referenceOrThrow(expression) else { return nil }
            for reference in references {
                guard let type = sema.bindings.exprType(for: reference),
                      case .functionType = sema.types.kind(of: type) else { continue }
                resolvedReferenceTypes.append(type)
            }
        }
        guard !resolvedReferenceTypes.isEmpty,
              case let .functionType(function) = sema.types.kind(of: sema.types.lub(resolvedReferenceTypes))
        else { return nil }

        return sema.types.make(.functionType(FunctionType(
            contextReceivers: function.contextReceivers,
            receiver: function.receiver,
            params: function.params,
            returnType: expectedReturnType ?? sema.types.nullableAnyType,
            isSuspend: function.isSuspend,
            nullability: .nonNull,
            throws: function.throws
        )))
    }

    func isStdlibContextHelper(
        _ candidate: SymbolID,
        named name: InternedString,
        ctx: TypeInferenceContext,
        interner: StringInterner
    ) -> Bool {
        guard let symbol = ctx.cachedSymbol(candidate) else { return false }
        let knownNames = KnownCompilerNames(interner: interner)
        return symbol.fqName.count == 2
            && symbol.fqName[0] == knownNames.kotlin
            && symbol.fqName[1] == name
    }

    func shadowsStdlibContextHelper(
        _ candidate: SymbolID,
        named name: InternedString,
        argumentCount: Int,
        explicitTypeArgumentCount: Int,
        ctx: TypeInferenceContext,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard !isStdlibContextHelper(candidate, named: name, ctx: ctx, interner: interner) else {
            return false
        }
        guard let signature = sema.symbols.functionSignature(for: candidate) else {
            return true
        }
        return signature.parameterTypes.count == argumentCount
            && (explicitTypeArgumentCount == 0
                || signature.typeParameterSymbols.count == explicitTypeArgumentCount)
    }
}

// swiftlint:enable type_body_length
