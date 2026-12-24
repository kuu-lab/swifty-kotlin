import Foundation

// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {

    func inferRegularMemberCall(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        locals: inout LocalBindings
    ) -> TypeID {
        if request.calleeName == request.knownNames.async,
           isCoroutineScopeType(receiverType, sema: request.sema, interner: request.interner)
        {
            for argument in request.args {
                if case .lambdaLiteral = request.ast.arena.expr(argument.expr) {
                    request.sema.bindings.markCoroutineLauncherLambdaExpr(argument.expr)
                }
            }
        }
        let isFlowReceiver = if request.sema.bindings.isFlowExpr(request.receiverID) {
            true
        } else if case .nameRef = request.ast.arena.expr(request.receiverID),
                  let receiverSymbol = request.sema.bindings.identifierSymbol(for: request.receiverID),
                  request.sema.bindings.isFlowSymbol(receiverSymbol)
        {
            true
        } else {
            false
        }
        let flowElementType: TypeID = if let elementType = request.sema.bindings.flowElementType(forExpr: request.receiverID) {
            elementType
        } else if case .nameRef = request.ast.arena.expr(request.receiverID),
                  let receiverSymbol = request.sema.bindings.identifierSymbol(for: request.receiverID),
                  let elementType = request.sema.bindings.flowElementType(forSymbol: receiverSymbol)
        {
            elementType
        } else {
            request.sema.types.anyType
        }
        let isLongRangeLiteralContainsCall = request.calleeName == request.knownNames.contains
            && request.args.count == 1
            && MemberRuntimeDispatch.rangeReceiverKind(
                receiverExpr: request.receiverID,
                receiverType: receiverType,
                sema: request.sema,
                interner: request.interner
            ) == .longRange
            && driver.callChecker.isContextualizableIntegerLiteral(request.args[0].expr, ast: request.ast)
        let isULongRangeLiteralContainsCall = request.calleeName == request.knownNames.contains
            && request.args.count == 1
            && MemberRuntimeDispatch.rangeReceiverKind(
                receiverExpr: request.receiverID,
                receiverType: receiverType,
                sema: request.sema,
                interner: request.interner
            ) == .ulongRange
            && driver.callChecker.isContextualizableUnsignedIntegerLiteral(request.args[0].expr, ast: request.ast)
        let isLongBitwiseOperator: Bool = switch request.calleeName {
        case request.knownNames.and, request.knownNames.or, request.knownNames.xor: true
        default: false
        }
        let isLongBitwiseLiteralCall = isLongBitwiseOperator
            && request.args.count == 1
            && request.sema.types.makeNonNullable(receiverType) == request.sema.types.longType
            && driver.callChecker.isContextualizableIntegerLiteral(request.args[0].expr, ast: request.ast)
        let longRangeLiteralMember = isLongRangeLiteralContainsCall
            ? applicableWideRangeContainsMember(request, receiverType: receiverType, kind: .longRange) : nil
        let ulongRangeLiteralMember = isULongRangeLiteralContainsCall
            ? applicableWideRangeContainsMember(request, receiverType: receiverType, kind: .ulongRange) : nil
        // Skip lambda literals and callable refs so that their first inference
        // happens inside prepareCallArguments with a contextual expected type,
        // preventing a stale no-expectedType binding from poisoning the cache.
        // Arguments inferred here sit in a call-argument position: a bare
        // `emptyList()` keeps its Nothing-shaped intermediate so the chosen
        // member parameter can pin it afterwards (KUU-4002).
        // The source-backed comparator sort no longer visits the collection
        // HOF binder. Its nested SAM constructor needs the ordinary receiver-
        // derived parameter context before the initial argument inference.
        // Do not infer an arbitrary SAM against a guessed overload.
        var nestedSAMExpectedTypes: [Int: TypeID] = [:]
        if request.ctx.builderInference == nil,
           request.calleeName == request.knownNames.sortedWith,
           request.args.count == 1, request.explicitTypeArgs.isEmpty,
           samConstructorLambdaArgument(request.args[0].expr, ctx: request.ctx) != nil,
           prefersDeclaredSort(
               named: request.calleeName, receiverID: request.receiverID, receiverType: receiverType,
               ctx: request.ctx, locals: locals
           ) {
            let lookupType = request.sema.types.makeNonNullable(receiverType)
            let members = driver.helpers.collectMemberFunctionCandidates(
                named: request.calleeName, receiverType: lookupType,
                sema: request.sema, interner: request.interner
            )
            let extensions = members.isEmpty ? collectExtensionCallCandidates(
                named: request.calleeName, memberLookupType: lookupType,
                isSuperCall: false, supertypeSymbols: [], ctx: request.ctx, locals: locals,
                sema: request.sema, interner: request.interner
            ) : []
            let candidates = request.ctx.filterByVisibility(members.isEmpty ? extensions : members).visible
            if candidates.count == 1, let candidate = candidates.first,
               request.sema.symbols.symbol(candidate)?.fqName == request.knownNames.kotlinSequencesPackage + [request.calleeName] {
                var hints: Set<Int> = []
                prepareUnambiguousNestedCallExpectedTypes(
                    args: request.args, callRange: request.range, candidates: candidates,
                    ctx: request.ctx, locals: locals, receiverType: lookupType,
                    expectedTypeOverrides: &nestedSAMExpectedTypes, expectedTypeHintIndices: &hints
                )
            }
        }
        var memberArgumentCtx = request.ctx
        var conditionalProbeErrors: [ExprID: Set<Diagnostic>] = [:]
        let argTypes = request.args.enumerated().map { index, arg -> TypeID in
            memberArgumentCtx.callArgumentExprBeingInferred = arg.expr
            // Nested retries can remove earlier diagnostics, so use identity
            // rather than their ordinal position to isolate this probe's errors.
            let preProbeErrors: Set<Diagnostic>? = if case .ifExpr = request.ast.arena.expr(arg.expr) {
                Set(request.sema.diagnostics.diagnostics.filter { $0.severity == .error })
            } else {
                nil
            }
            defer {
                if let preProbeErrors {
                    let errors = Set(request.sema.diagnostics.diagnostics.filter { $0.severity == .error })
                        .subtracting(preProbeErrors)
                    if !errors.isEmpty {
                        conditionalProbeErrors[arg.expr] = errors
                    }
                }
            }
            if let expected = nestedSAMExpectedTypes[index],
               samConstructorLambdaArgument(arg.expr, ctx: request.ctx) != nil {
                let checkpoint = request.sema.diagnostics.checkpoint()
                var probeLocals = locals
                let inferred = driver.inferExpr(arg.expr, ctx: memberArgumentCtx, locals: &probeLocals, expectedType: expected)
                if !request.sema.diagnostics.diagnostics.dropFirst(checkpoint).contains(where: { $0.severity == .error }),
                   !typeContainsErrorType(inferred, sema: request.sema) {
                    locals = probeLocals
                    return inferred
                }
                request.sema.diagnostics.rollback(to: checkpoint)
                // A speculative context is not authority to accept an invalid
                // lambda. Restore the ordinary inference and diagnostics.
                return driver.inferExpr(arg.expr, ctx: memberArgumentCtx, locals: &locals)
            }
            if let expr = request.ast.arena.expr(arg.expr) {
                switch expr {
                case .lambdaLiteral, .callableRef:
                    return request.sema.bindings.exprType(for: arg.expr) ?? request.sema.types.anyType
                default:
                    break
                }
            }
            if longRangeLiteralMember != nil {
                return driver.inferExpr(
                    arg.expr,
                    ctx: memberArgumentCtx,
                    locals: &locals,
                    expectedType: request.sema.types.longType
                )
            }
            if ulongRangeLiteralMember != nil {
                return driver.inferExpr(
                    arg.expr,
                    ctx: memberArgumentCtx,
                    locals: &locals,
                    expectedType: request.sema.types.ulongType
                )
            }
            if isLongBitwiseLiteralCall {
                return driver.inferExpr(
                    arg.expr,
                    ctx: memberArgumentCtx,
                    locals: &locals,
                    expectedType: request.sema.types.longType
                )
            }
            let inferredType: TypeID
            if request.ctx.builderInference != nil || {
                if case .nameRef = request.ast.arena.expr(arg.expr) { return true }
                return false
            }() {
                inferredType = driver.inferExpr(arg.expr, ctx: memberArgumentCtx, locals: &locals)
            } else if let boundType = request.sema.bindings.exprType(for: arg.expr) {
                if typeContainsErrorType(boundType, sema: request.sema),
                   isInferableNestedCallExpr(arg.expr, ast: request.ast)
                {
                    inferredType = driver.inferExpr(arg.expr, ctx: memberArgumentCtx, locals: &locals)
                } else {
                    inferredType = boundType
                }
            } else {
                inferredType = driver.inferExpr(arg.expr, ctx: memberArgumentCtx, locals: &locals)
            }
            if request.calleeName == request.knownNames.coerceIn,
               let rangeType = floatingPointRangeArgumentType(
                   arg.expr,
                   ast: request.ast,
                   sema: request.sema,
                   interner: request.interner
               )
            {
                return rangeType
            }
            return inferredType
        }

        let hasLeadingLocaleArgument = request.calleeName == request.knownNames.format
            && argTypes.first.map { isJavaUtilLocaleType($0, sema: request.sema, interner: request.interner) } == true
        let baseLookupReceiverType = request.safeCall ? request.sema.types.makeNonNullable(receiverType) : receiverType
        let callableReferenceFunctionType: TypeID? = {
            guard case let .functionType(functionType) = request.sema.types.kind(of: baseLookupReceiverType),
                  functionType.isCallableReference
            else {
                return nil
            }
            return baseLookupReceiverType
        }()
        let lookupReceiverType: TypeID
        if case let .functionType(functionType) = request.sema.types.kind(of: baseLookupReceiverType),
           functionType.isCallableReference
        {
            if let kFunctionSymbol = request.sema.types.kFunctionInterfaceSymbol {
                lookupReceiverType = request.sema.types.make(.classType(ClassType(
                    classSymbol: kFunctionSymbol,
                    args: [.out(functionType.returnType)],
                    nullability: functionType.nullability
                )))
            } else {
                lookupReceiverType = baseLookupReceiverType
            }
        } else if case let .kClassType(classReference) = request.sema.types.kind(of: baseLookupReceiverType),
                  let kClassSymbol = request.sema.types.kClassInterfaceSymbol
        {
            // Keep the structural class-literal type for lowering and use its
            // declared KClass<T> view for member and extension resolution.
            lookupReceiverType = request.sema.types.make(.classType(ClassType(
                classSymbol: kClassSymbol,
                args: [.invariant(classReference.argument)],
                nullability: classReference.nullability
            )))
        } else {
            lookupReceiverType = driver.helpers.actualImplementationType(
                of: baseLookupReceiverType,
                sema: request.sema
            ) ?? baseLookupReceiverType
        }
        // `f.invoke(...)` where `f`'s own type is a function type
        // (`(Int) -> Int`, `Int.(Int) -> Int`, ...) has no nominal owner at
        // all -- `allNominalSymbolsImpl` (Helpers+TypeArgsAndMemberLookup.swift)
        // has no `.functionType` case, so ordinary member-candidate lookup
        // would always end in "Unresolved member function 'invoke'"
        // (KSWIFTK-SEMA-0024). Intercept here, before any nominal lookup
        // runs, and delegate to the same invocation logic used for a bare
        // call (`f(3)`) or extension-receiver call sugar (`1.ef(2)`). Unlike
        // those two forms, an explicit `.invoke(...)` call has no
        // implicit-receiver shape: a receiver-typed callee must always
        // supply it positionally as argument 0 (`ef.invoke(5, 6)`, never
        // `ef.invoke(6)`).
        // A non-safe `x.invoke` on a nullable function value is rejected by
        // the callable-value arm itself (KUU-644, KUU-4138): `h?.f.invoke(3)`
        // stays illegal, while `h?.f?.invoke(3)` unwraps first via `safeCall`.
        // Callable references also retain their structural function type here.
        // The reflective KFunction lookup view above is for metadata/extensions;
        // it must not hide the parameter types needed for explicit invocation.
        // A smart-cast intersection (`f as KFunction<*>`) keeps its unique
        // structural function conjunct invocable the same way (KUU-3652).
        if request.calleeName == request.knownNames.invoke,
           request.explicitTypeArgs.isEmpty,
           request.sema.types.uniqueStructuralFunctionType(for: baseLookupReceiverType) != nil,
           let result = inferCallableValueInvocation(
               request.id,
               calleeType: baseLookupReceiverType,
               callableTarget: driver.helpers.callableTargetForCalleeExpr(request.receiverID, sema: request.sema),
               args: request.args,
               argTypes: argTypes,
               range: request.range,
               ctx: request.ctx,
               locals: &locals,
               expectedType: request.expectedType,
               arityPolicy: .receiverRequiredExplicit,
               safeCall: request.safeCall,
               calleeValueExpr: request.receiverID
           )
        {
            let finalType = request.safeCall ? request.sema.types.makeNullable(result) : result
            request.sema.bindings.bindExprType(request.id, type: finalType)
            return finalType
        }
        let isSyntacticRangeCollectionMember = (request.calleeName == request.knownNames.plus || request.calleeName == request.knownNames.minus)
            && ControlFlowTypeChecker.isRangeExpression(request.receiverID, ast: request.ast)
        let hasUserNumericMod = {
            guard request.calleeName == request.knownNames.mod, request.args.count == 1,
                  case .primitive = request.sema.types.kind(of: request.sema.types.makeNonNullable(lookupReceiverType))
            else { return false }
            let candidates = collectExtensionCallCandidates(
                named: request.calleeName,
                memberLookupType: lookupReceiverType,
                isSuperCall: false,
                supertypeSymbols: [],
                ctx: request.ctx,
                locals: locals,
                sema: request.sema,
                interner: request.interner,
                callShapeMatches: {
                    self.extensionCandidateMatchesCallShape(
                        $0, request: request, argumentTypes: argTypes, receiverType: lookupReceiverType
                    )
                },
                requiresInfix: request.ast.arena.isInfixCall(request.id)
            )
            return candidates.contains { candidate in
                guard let symbol = request.sema.symbols.symbol(candidate),
                      request.ctx.visibilityChecker.isAccessible(
                          symbol, fromFile: request.ctx.currentFileID, enclosingClass: request.ctx.enclosingClassSymbol
                      ),
                      extensionCandidateMatchesCallShape(
                          candidate, request: request, argumentTypes: argTypes, receiverType: lookupReceiverType
                      )
                else { return false }
                if let file = symbol.declSite?.start.file, let origin = driver.sourceManager?.origin(of: file) {
                    return origin == .user
                }
                return symbol.fqName.first != request.interner.intern("kotlin")
            }
        }()
        if hasUserNumericMod,
           let result = tryBindShadowedExtensionCallFallback(
               request,
               receiverType: receiverType,
               lookupReceiverType: lookupReceiverType,
               memberLookupType: lookupReceiverType,
               argTypes: argTypes,
               isClassNameReceiver: false,
               isSuperCall: false,
               locals: &locals
           )
        {
            return result
        }
        if !hasUserNumericMod, let result = tryInferRegularMemberCallPrimitiveSpecials(
            request,
            receiverType: receiverType,
            lookupReceiverType: lookupReceiverType,
            argTypes: argTypes,
            locals: &locals) {
            return result
        }

        var isSuperCall = false
        var supertypeSymbols: Set<SymbolID> = []
        if !request.safeCall, case .superRef = request.ast.arena.expr(request.receiverID) {
            isSuperCall = true
            if let selectedSupertype = driver.helpers.nominalSymbol(of: lookupReceiverType, types: request.sema.types) {
                var queue = [selectedSupertype]
                while !queue.isEmpty {
                    let next = queue.removeFirst()
                    if supertypeSymbols.insert(next).inserted {
                        queue.append(contentsOf: request.sema.symbols.directSupertypes(for: next))
                    }
                }
            }
        }

        let progressionExtremumLookupType = isSuperCall ? nil
            : progressionExtremumSourceLookupType(request, receiverType: lookupReceiverType)
        let declaredRangeSource = !isSuperCall && request.ast.arena.isExplicitCall(request.id)
            ? declaredRangeSourceLookup(
                named: request.calleeName, receiverExpr: request.receiverID,
                receiverType: lookupReceiverType, rangesPackage: request.knownNames.kotlinRangesPackage,
                ctx: request.ctx
            ) : nil
        let rangeSourceMemberLookupType: TypeID? = if let progressionExtremumLookupType {
            progressionExtremumLookupType
        } else if let declaredRangeSource {
            declaredRangeSource.receiverType
        } else if !isSuperCall,
                  isSyntacticRangeCollectionMember || request.calleeName == request.knownNames.contains
        {
            // Operator syntax and cross-width containment also need the
            // normalized range receiver when no ordinary declaration exists.
            sourceLevelRangeMemberLookupType(
                receiverExpr: request.receiverID,
                receiverType: lookupReceiverType,
                sema: request.sema,
                interner: request.interner,
                allowSyntacticRangeExpression: isSyntacticRangeCollectionMember
            )
        } else {
            nil
        }
        // The alternate extension receiver is only used after the concrete
        // source receiver lookup fails; do not classify that receiver again.
        let rangeExtensionLookupType: TypeID? = if rangeSourceMemberLookupType == nil, !isSuperCall,
                                                  case .primitive = request.sema.types.kind(of: lookupReceiverType)
        {
            floatingPointRangeArgumentType(
                request.receiverID,
                ast: request.ast,
                sema: request.sema,
                interner: request.interner
            ) ?? sourceLevelRangeMemberLookupType(
                receiverExpr: request.receiverID,
                receiverType: lookupReceiverType,
                sema: request.sema,
                interner: request.interner
            )
        } else {
            nil
        }
        let primitiveComparisonReceiver: TypeID? = {
            guard request.calleeName == request.knownNames.compareTo, argTypes.count == 1,
                  let receiver = resolvePrimitiveArithmeticUpperBound(
                      of: lookupReceiverType, types: request.sema.types, symbols: request.sema.symbols
                  ),
                  let argument = resolvePrimitiveArithmeticUpperBound(
                      of: argTypes[0], types: request.sema.types, symbols: request.sema.symbols
                  )
            else { return nil }
            let bothArithmetic = receiver != request.sema.types.charType && argument != request.sema.types.charType
                && request.sema.types.isBuiltinArithmeticOperand(receiver)
                && request.sema.types.isBuiltinArithmeticOperand(argument)
                && request.sema.types.isUnsigned(receiver) == request.sema.types.isUnsigned(argument)
            return bothArithmetic ? receiver : nil
        }()
        let channelBoundReceiverType = request.calleeName == request.knownNames.receive
            ? ReceiverClassifier(sema: request.sema, interner: request.interner).channelUpperBoundType(of: lookupReceiverType)
            : nil
        let memberLookupType = rangeSourceMemberLookupType
            ?? rangeExtensionLookupType
            ?? primitiveComparisonReceiver
            ?? channelBoundReceiverType
            ?? lookupReceiverType

        // A precompiled `UIntRange.contains(UInt)` can otherwise lose to the
        // inherited `ClosedRange<T>.contains(T)` member before the ordinary
        // range source fallback runs. Bind the exact bundled overload first,
        // while leaving a same-scope user extension to normal overload rules.
        let hasScopedExactUIntRangeContains = {
            guard !isSuperCall,
                  request.calleeName == request.knownNames.contains,
                  request.args.count == 1,
                  argTypes == [request.sema.types.uintType],
                  MemberRuntimeDispatch.rangeReceiverKind(
                      receiverExpr: request.receiverID,
                      receiverType: lookupReceiverType,
                      sema: request.sema,
                      interner: request.interner
                  ) == .uintRange,
                  let actualReceiver = driver.helpers.nominalSymbol(of: memberLookupType, types: request.sema.types),
                  let actualOwner = request.sema.symbols.symbol(actualReceiver)?.fqName
            else {
                return false
            }
            return collectScopedRangeUserExtensionCandidates(
                named: request.calleeName,
                receiverType: memberLookupType,
                ctx: request.ctx,
                sema: request.sema,
                interner: request.interner
            ).contains { candidate in
                guard let parentID = request.sema.symbols.parentSymbol(for: candidate),
                      let parent = request.sema.symbols.symbol(parentID),
                      !parent.fqName.starts(with: request.knownNames.kotlinRangesPackage),
                      let signature = request.sema.symbols.functionSignature(for: candidate),
                      signature.parameterTypes == [request.sema.types.uintType],
                      let declaredReceiver = signature.receiverType,
                      let declaredSymbol = driver.helpers.nominalSymbol(of: declaredReceiver, types: request.sema.types),
                      let declaredOwner = request.sema.symbols.symbol(declaredSymbol)?.fqName
                else {
                    return false
                }
                return declaredOwner == actualOwner
            }
        }()

        if !hasScopedExactUIntRangeContains,
           !isSuperCall,
           request.calleeName == request.knownNames.contains,
           request.args.count == 1,
           argTypes == [request.sema.types.uintType],
           MemberRuntimeDispatch.rangeReceiverKind(
               receiverExpr: request.receiverID,
               receiverType: lookupReceiverType,
               sema: request.sema,
               interner: request.interner
           ) == .uintRange,
           let sourceType = bindSourceRangeHOFCall(
               request.id,
               calleeName: request.calleeName,
               receiverID: request.receiverID,
               args: request.args,
               safeCall: request.safeCall,
               ctx: request.ctx,
               locals: &locals
           )
        {
            return sourceType
        }

        if !isSuperCall,
           request.calleeName == request.knownNames.isEmpty,
           request.args.isEmpty,
           sourceLevelRangeMemberReceiverKind(
               receiverExpr: request.receiverID,
               receiverType: lookupReceiverType,
               sema: request.sema,
               interner: request.interner,
               allowSyntacticRangeExpression: true
           ) == .ulongRange,
           let sourceType = bindSourceRangeHOFCall(
               request.id,
               calleeName: request.calleeName,
               receiverID: request.receiverID,
               args: request.args,
               safeCall: request.safeCall,
               ctx: request.ctx,
               locals: &locals
           )
        {
            return sourceType
        }

        let classNameReceiverNominalSymbol: SymbolID? = {
            func nominalSymbol(for symbolID: SymbolID) -> SymbolID? {
                guard let symbol = request.sema.symbols.symbol(symbolID) else { return nil }
                switch symbol.kind {
                case .class, .interface, .enumClass, .annotationClass:
                    return symbolID
                case .typeAlias:
                    let aliasParams = request.sema.symbols.typeAliasTypeParameters(for: symbolID)
                    let expanded = driver.helpers.expandTypeAlias(
                        symbolID,
                        typeArgs: [],
                        sema: request.sema,
                        visited: [],
                        depth: 0
                    )
                    guard aliasParams.isEmpty,
                          let expanded
                    else {
                        return nil
                    }
                    let targetID: SymbolID
                    switch request.sema.types.kind(of: expanded) {
                    case let .classType(aliasTarget):
                        targetID = request.sema.symbols.actualSymbol(for: aliasTarget.classSymbol)
                            ?? aliasTarget.classSymbol
                    case .stringStruct:
                        guard let stringClassSymbol = request.sema.types.stringClassSymbol else { return nil }
                        targetID = stringClassSymbol
                    default:
                        return nil
                    }
                    guard let target = request.sema.symbols.symbol(targetID) else { return nil }
                    switch target.kind {
                    case .class, .interface, .enumClass, .annotationClass:
                        return targetID
                    default:
                        return nil
                    }
                default:
                    return nil
                }
            }

            // BUG-inner-outer: a qualified `this@Label`/`super@Label` is by
            // definition an instance receiver, never a type/class-name
            // qualifier -- regardless of what symbol kind its
            // `identifierSymbol` carries. An object literal stashes an
            // ancestor `inner class`'s own class symbol there (see
            // `ObjectLiteralInference.swift`'s `objectOuterReceiverTypes`
            // fill) purely as a capture key for `CaptureAnalyzer`/
            // `resolveOuterChainValue`, not as a class-name-receiver marker;
            // without this guard `this@Outer.tag` misclassifies exactly like
            // `Outer.tag` and only resolves companion members.
            let receiverIsQualifiedThisOrSuper: Bool = switch request.ast.arena.expr(request.receiverID) {
            case .thisRef, .superRef: true
            default: false
            }
            if !receiverIsQualifiedThisOrSuper,
               let receiverSymbolID = request.sema.bindings.identifierSymbol(for: request.receiverID)
            {
                return nominalSymbol(for: receiverSymbolID)
            }
            if case let .nameRef(receiverName, _) = request.ast.arena.expr(request.receiverID) {
                return request.ctx.cachedScopeLookup(receiverName).first { candidate in
                    nominalSymbol(for: candidate) != nil
                }
                .flatMap(nominalSymbol)
            }
            return nil
        }()
        let isClassNameReceiver = classNameReceiverNominalSymbol != nil

        if let result = tryInferRegularMemberCallClassNameReceiver(
            request,
            isClassNameReceiver: isClassNameReceiver,
            classNameReceiverNominalSymbol: classNameReceiverNominalSymbol,
            argTypes: argTypes,
            locals: &locals
        ) {
            return result
        }

        if let result = tryInferRegularMemberCallPropertyAccess(
            request,
            isClassNameReceiver: isClassNameReceiver,
            isSuperCall: isSuperCall,
            lookupReceiverType: lookupReceiverType,
            memberLookupType: memberLookupType,
            callableReferenceFunctionType: callableReferenceFunctionType,
            locals: locals
        ) {
            return result
        }

        var typeAliasConstructor: TypeAliasConstructorContext?
        let collected = collectRegularMemberCallCandidates(
            request,
            argTypes: argTypes,
            isClassNameReceiver: isClassNameReceiver,
            classNameReceiverNominalSymbol: classNameReceiverNominalSymbol,
            isSuperCall: isSuperCall,
            supertypeSymbols: supertypeSymbols,
            lookupReceiverType: lookupReceiverType,
            memberLookupType: memberLookupType,
            rangeSourceMemberLookupType: rangeSourceMemberLookupType,
            declaredRangeCandidates: declaredRangeSource?.candidates,
            isSourceBackedProgressionExtremum: progressionExtremumLookupType != nil,
            isLongRangeLiteralContainsCall: longRangeLiteralMember != nil,
            wideRangeLiteralMember: longRangeLiteralMember ?? ulongRangeLiteralMember,
            callableReferenceFunctionType: callableReferenceFunctionType,
            locals: locals,
            typeAliasConstructor: &typeAliasConstructor
        )
        if let result = collected.earlyReturnType {
            return result
        }
        var allCandidates = collected.allCandidates
        if request.ast.arena.isInfixCall(request.id), allCandidates.isEmpty,
           let result = tryInferRegularMemberCallPrimitiveSpecials(
               request, receiverType: receiverType, lookupReceiverType: lookupReceiverType,
               argTypes: argTypes, locals: &locals, enforceInfixEligibility: false
           )
        {
            return result
        }
        let companionReceiverType = collected.companionReceiverType

        let isNullLiteralReceiver = if case .nullLiteral = request.ast.arena.expr(request.receiverID) {
            true
        } else {
            false
        }

        if let result = tryInferRegularMemberCallSpecialCases(
            request,
            receiverType: receiverType,
            lookupReceiverType: lookupReceiverType,
            memberLookupType: memberLookupType,
            argTypes: argTypes,
            isClassNameReceiver: isClassNameReceiver,
            isSuperCall: isSuperCall,
            allCandidates: &allCandidates,
            locals: &locals
        ) {
            return result
        }

        let filtered = filterRegularMemberCallCandidates(
            request,
            allCandidates: allCandidates,
            argTypes: argTypes,
            receiverType: receiverType,
            lookupReceiverType: lookupReceiverType,
            memberLookupType: memberLookupType,
            isClassNameReceiver: isClassNameReceiver,
            classNameReceiverNominalSymbol: classNameReceiverNominalSymbol,
            isNullLiteralReceiver: isNullLiteralReceiver,
            isFlowReceiver: isFlowReceiver,
            flowElementType: flowElementType,
            hasLeadingLocaleArgument: hasLeadingLocaleArgument,
            isSuperCall: isSuperCall,
            supertypeSymbols: supertypeSymbols,
            locals: &locals
        )
        if let result = filtered.earlyReturnType {
            return result
        }
        var candidates = filtered.candidates

        driver.inferDelegatedForwardingMethodReturnTypesIfNeeded(for: candidates)

        let receiverSelection = selectRegularMemberCallReceiverAndFallbacks(
            request,
            candidates: candidates,
            argTypes: argTypes,
            isClassNameReceiver: isClassNameReceiver,
            isSuperCall: isSuperCall,
            companionReceiverType: companionReceiverType,
            rangeSourceMemberLookupType: rangeSourceMemberLookupType,
            rangeExtensionLookupType: rangeExtensionLookupType,
            callableReferenceFunctionType: callableReferenceFunctionType,
            lookupReceiverType: lookupReceiverType,
            memberLookupType: memberLookupType,
            locals: &locals
        )
        if let result = receiverSelection.earlyReturnType {
            return result
        }
        let effectiveReceiverType = primitiveComparisonReceiver ?? receiverSelection.effectiveReceiverType

        let resolution = prepareAndResolveRegularMemberCall(
            request,
            candidates: candidates,
            argTypes: argTypes,
            conditionalProbeErrors: conditionalProbeErrors,
            effectiveReceiverType: effectiveReceiverType,
            callableReferenceFunctionType: callableReferenceFunctionType,
            isClassNameReceiver: isClassNameReceiver,
            isSuperCall: isSuperCall,
            companionReceiverType: companionReceiverType,
            isLongRangeLiteralContainsCall: longRangeLiteralMember != nil,
            isULongRangeLiteralContainsCall: ulongRangeLiteralMember != nil,
            typeAliasConstructor: typeAliasConstructor,
            locals: &locals
        )
        if let result = resolution.earlyReturnType {
            return result
        }
        candidates = resolution.candidates
        let preparedArgs = resolution.preparedArgs
        var resolved = resolution.resolved

        if let result = handleRegularMemberResolutionDiagnostic(
            request,
            candidates: candidates,
            preparedArgs: preparedArgs,
            resolved: &resolved,
            argTypes: argTypes,
            receiverType: receiverType,
            lookupReceiverType: lookupReceiverType,
            memberLookupType: memberLookupType,
            effectiveReceiverType: effectiveReceiverType,
            isClassNameReceiver: isClassNameReceiver,
            classNameReceiverNominalSymbol: classNameReceiverNominalSymbol,
            isSuperCall: isSuperCall,
            locals: &locals
        ) {
            return result
        }

        return bindChosenRegularMemberCall(
            request,
            candidates: candidates,
            resolved: resolved,
            argTypes: argTypes,
            receiverType: receiverType,
            lookupReceiverType: lookupReceiverType,
            memberLookupType: memberLookupType,
            isClassNameReceiver: isClassNameReceiver,
            classNameReceiverNominalSymbol: classNameReceiverNominalSymbol,
            isSuperCall: isSuperCall,
            typeAliasConstructor: typeAliasConstructor,
            locals: &locals
        )
    }

}
// swiftlint:enable cyclomatic_complexity file_length function_body_length
