
import Foundation

extension CallTypeChecker {
    func tryRangeMemberFallback(
        _ id: ExprID,
        calleeName: InternedString,
        isClassNameReceiver: Bool,
        safeCall: Bool,
        receiverID: ExprID,
        args: [CallArgument],
        explicitTypeArgs: [TypeID] = [],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        guard !isClassNameReceiver else { return nil }

        // A preliminary caller without resolved type arguments cannot
        // bind explicit generic syntax. Let ordinary resolution own it.
        if explicitTypeArgs.isEmpty {
            switch ctx.ast.arena.expr(id) {
            case let .memberCall(_, _, typeArgs, _, _), let .safeMemberCall(_, _, typeArgs, _, _):
                guard typeArgs.isEmpty else { return nil }
            default:
                break
            }
        }

        let receiverType = sema.bindings.exprType(for: receiverID) ?? ctx.implicitReceiverType
        let isOpenEndRangeReceiver = receiverType.map {
            driver.helpers.isOpenEndRangeType($0, sema: sema, interner: interner)
        } ?? false
        // JVM interface values dispatch through their declarations, not the
        // concrete Native range representation hinted at by range marks.
        if driver.compilationContext?.options.emit.isJVM == true,
           let receiverType,
           resolveClassTypeSymbol(sema.types.makeNonNullable(receiverType), sema: sema)?.symbol.fqName
               == knownNames.kotlinRangesOpenEndRangeFQName,
           !driver.helpers.collectMemberFunctionCandidates(
               named: calleeName, receiverType: receiverType,
               sema: sema, allowedOwnerSymbols: nil, interner: interner
           ).isEmpty {
            return nil
        }
        let receiverKind = MemberRuntimeDispatch.rangeReceiverKind(
            receiverExpr: receiverID,
            receiverType: receiverType ?? sema.types.anyType,
            sema: sema,
            interner: interner
        )
        let typedReceiver = receiverType == nil ? nil : receiverKind
        let hasRangeEvidence = sema.bindings.isRangeExpr(receiverID)
            || isOpenEndRangeReceiver
            || ControlFlowTypeChecker.isRangeExpression(receiverID, ast: ctx.ast)
        guard hasRangeEvidence || typedReceiver != nil else { return nil }

        let eligibility = requireLeanResult(LeanParser.rangeMemberEligibility(
            receiver: typedReceiver,
            member: interner.resolve(calleeName),
            arity: args.count
        ))
        guard hasRangeEvidence || eligibility.typedFallback else { return nil }

        if (typedReceiver == .intRange || typedReceiver == .longRange
            || typedReceiver?.isUIntRangeLike == true || typedReceiver?.isULongRangeLike == true),
           calleeName == knownNames.contains,
           args.contains(where: { argument in
               guard let label = argument.label else { return false }
               return label != knownNames.value
           })
        {
            return nil
        }

        if calleeName == knownNames.contains, args.count == 1,
           sema.types.nullability(of: driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals)) == .nullable
        {
            return nil
        }

        let hasPredicateExtremum = args.count == 1 && ctx.ast.arena.isExplicitCall(id)
            && knownNames.progressionFirstLastMemberNames.contains(calleeName)
        // A declared predicate overload, window or explicit step call belongs
        // to ordinary resolution. Keep property reads and collection transforms.
        if hasPredicateExtremum || calleeName == knownNames.chunked || calleeName == knownNames.windowed
            || (calleeName == knownNames.step && args.count == 1),
           hasPredicateExtremum || !args.contains(where: { ctx.ast.arena.expr($0.expr)?.isLambdaOrCallableRef == true }),
           ctx.builderInference == nil,
           let receiverType,
           let lookupType = sourceLevelRangeMemberLookupType(
               receiverExpr: receiverID, receiverType: receiverType,
               sema: sema, interner: interner, allowSyntacticRangeExpression: true
           )
        {
            // Reuse the regular candidates without adding builder constraints
            // during this early probe. The resolver still owns applicability.
            let candidates = collectRangeSourceExtensionCandidates(
                named: calleeName, receiverType: lookupType, sema: sema, interner: interner
            ) + collectExtensionCallCandidates(
                named: calleeName, memberLookupType: lookupType,
                isSuperCall: false, supertypeSymbols: [], ctx: ctx, locals: locals,
                sema: sema, interner: interner
            )
            if hasVisibleRangeSourceDeclaration(in: candidates, ctx: ctx) {
                return nil
            }
        }

        let isCountSlice = calleeName == knownNames.take || calleeName == knownNames.drop
        if isCountSlice, eligibility.sourceLookup, let rangeKind = typedReceiver
        {
            if !sourceRangeHOFCandidates(
                calleeName: calleeName, rangeKind: rangeKind, argCount: args.count,
                ctx: ctx, sema: sema, interner: interner
            ).isEmpty {
                return nil
            }
        }

        let earlySource: (candidates: [SymbolID], argumentMapping: [Int: Int])?
        if !args.isEmpty, ctx.ast.arena.isExplicitCall(id),
           ctx.builderInference == nil, calleeName != knownNames.contains,
           eligibility.sourceLookup,
           let rangeKind = MemberRuntimeDispatch.memberCallReceiverKind(
               typedReceiver, receiverExpr: receiverID, ast: ctx.ast
           )
        {
            let declared = sourceRangeHOFCandidates(
                calleeName: calleeName, rangeKind: rangeKind, argCount: args.count,
                ctx: ctx, sema: sema, interner: interner
            )
            // Let ordinary resolution contextualize and compare overloads.
            // A speculative early signature could emit diagnostics for a
            // lambda that is legal in another candidate.
            guard declared.count <= 1 else { return nil }
            // The regular candidate collector already sees this declaration.
            // Let it infer callback parameter and return types as well.
            if let candidate = declared.first,
               let receiverType,
               declaredRangeSourceLookup(
                   named: calleeName, receiverExpr: receiverID, receiverType: receiverType,
                   rangesPackage: knownNames.kotlinRangesPackage, ctx: ctx
               )?.candidates.contains(candidate) == true
            {
                return nil
            }
            var argumentMapping: [Int: Int] = [:]
            if let candidate = declared.first {
                guard let signature = sema.symbols.functionSignature(for: candidate),
                      let callRange = ctx.ast.arena.exprRange(id),
                      let mapping = parameterMappingForCallArguments(
                          args, in: signature, callRange: callRange, ctx: ctx
                      )
                else { return nil }
                argumentMapping = mapping
            }
            earlySource = (declared, argumentMapping)
        } else {
            earlySource = nil
        }

        var foundSourceDeclaration = false
        if let sourceType = bindSourceRangeHOFCall(
            id,
            calleeName: calleeName,
            receiverID: receiverID,
            args: args,
            safeCall: safeCall,
            earlySource: earlySource,
            explicitTypeArgs: explicitTypeArgs,
            foundSourceDeclaration: &foundSourceDeclaration,
            ctx: ctx,
            locals: &locals
        ) {
            return sourceType
        }

        // A declared overload that failed applicability needs ordinary
        // resolution or diagnostics, not a synthesized bootstrap result.
        if earlySource?.candidates.isEmpty == false || foundSourceDeclaration { return nil }

        // Declared generic calls were resolved above; the floating bridge is nongeneric.
        if !explicitTypeArgs.isEmpty, sema.bindings.isFloatingPointRangeExpr(receiverID) {
            return nil
        }

        // A closed floating range marker has a source-level nominal view.
        // If that declaration exists, ordinary member/extension lookup owns
        // both successful binding and missing/invalid-member diagnostics.
        // Keep the unbound scalar bootstrap only for the source-free view.
        if sema.bindings.isFloatingPointRangeExpr(receiverID),
           !sema.bindings.isOpenFloatingPointRangeExpr(receiverID),
           let lookupType = floatingPointRangeArgumentType(
               receiverID, ast: ctx.ast, sema: sema, interner: interner
           ),
           let owner = resolveClassTypeSymbol(lookupType, sema: sema),
           sema.symbols.isSourceBackedSymbol(owner.classType.classSymbol)
        {
            return nil
        }

        if ctx.ast.arena.isExplicitCall(id),
           let elementType = sema.bindings.floatingPointRangeElementType(forExpr: receiverID),
           let floatingPointResult = tryRangeMembershipFallback(
            calleeName: calleeName,
            knownNames: knownNames,
            args: args,
            containsParameterType: elementType,
            safeCall: safeCall,
            ctx: ctx,
            locals: &locals
           )
        {
            sema.bindings.bindExprType(id, type: floatingPointResult)
            return floatingPointResult
        }
        guard !sema.bindings.isFloatingPointRangeExpr(receiverID) else {
            return nil
        }
        // OpenEndRange<T> is a declared interface, not an untyped range
        // marker. Member/visible extension applicability owns membership.
        // The unbound floating marker above remains independent; nominal
        // isEmpty uses its real member/extension or ordinary diagnostics.
        if isOpenEndRangeReceiver, calleeName == knownNames.contains {
            return nil
        }
        if calleeName == knownNames.step, !args.isEmpty || ctx.ast.arena.isExplicitCall(id) {
            // A nominal source-backed receiver owns step applicability and
            // diagnostics, including the range literal's normalized view.
            // The declarationless bridge exists only for bare range boxes.
            if let receiverType,
               let lookupType = sourceLevelRangeMemberLookupType(
                   receiverExpr: receiverID, receiverType: receiverType,
                   sema: sema, interner: interner, allowSyntacticRangeExpression: true
               ),
               let owner = resolveClassTypeSymbol(lookupType, sema: sema),
               sema.symbols.isSourceBackedSymbol(owner.classType.classSymbol)
            {
                return nil
            }
            // The retained step bridge has no generic declaration.
            guard explicitTypeArgs.isEmpty else { return nil }
            // Only signed/Char range boxes have a declarationless member-call
            // bridge. Other receivers must resolve an actual step declaration.
            return bindBootstrapRangeStep(
                id, receiverKind: typedReceiver, argument: args.count == 1 ? args.first : nil,
                receiverType: receiverType, safeCall: safeCall, knownNames: knownNames,
                ctx: ctx, locals: &locals
            )
        }

        guard eligibility.resultFallback else { return nil }

        // Endpoint property reads have their existing property route.
        // A source-backed callable receiver, however, must supply the actual
        // ordinary declaration: a range-box marker cannot invent a result.
        let isEndpointProperty = args.isEmpty && !ctx.ast.arena.isExplicitCall(id)
            && [knownNames.step, knownNames.start, knownNames.endInclusive,
                knownNames.endExclusive, knownNames.first, knownNames.last].contains(calleeName)
        if !isEndpointProperty, let receiverType {
            let lookupType = sourceLevelRangeMemberLookupType(
                receiverExpr: receiverID, receiverType: receiverType,
                sema: sema, interner: interner, allowSyntacticRangeExpression: true
            ) ?? receiverType
            if let owner = resolveClassTypeSymbol(lookupType, sema: sema),
               sema.symbols.isSourceBackedSymbol(owner.classType.classSymbol) {
                return nil
            }
        }

        // Retained range slices and scalar chunks both take one non-null Int.
        // Ordinary source candidates were considered above; do not admit
        // an invalid argument solely because a bootstrap result is available.
        if isCountSlice || calleeName == knownNames.chunked {
            guard args.count == 1, let argument = args.first else { return nil }
            let argumentType = sema.bindings.exprType(for: argument.expr)
                ?? driver.inferExpr(argument.expr, ctx: ctx, locals: &locals)
            guard sema.types.isSubtype(argumentType, sema.types.intType) else { return nil }
            if argument.label != nil || argument.isSpread {
                guard let callRange = ctx.ast.arena.exprRange(id),
                      case .success = OverloadResolver.mapArgumentShape(
                          names: [isCountSlice ? interner.intern("n") : knownNames.size], hasDefaults: [false],
                          isVararg: [false], isCallableParameter: { _ in false },
                          callArgs: [CallArg.source(argument, type: argumentType,
                                                    callRange: callRange, ast: ctx.ast)],
                          isCallableArgument: { _ in false }
                      )
                else { return nil }
            }
        }

        // These endpoint names describe properties. A real same-named
        // extension function can still be selected by ordinary resolution.
        if ctx.ast.arena.isExplicitCall(id),
           [knownNames.start, knownNames.endInclusive, knownNames.endExclusive].contains(calleeName)
        {
            return nil
        }

        // The bootstrap window operation has only scalar parameters. A
        // callback belongs to an ordinary Iterable overload, not this ABI.
        if calleeName == knownNames.windowed {
            guard let callRange = ctx.ast.arena.exprRange(id),
                  let plan = BootstrapListWindowChunkArguments.resolveScalar(
                      args: args, callRange: callRange, ast: ctx.ast, sema: sema, interner: interner
                  )
            else { return nil }
            for (index, argument) in args.enumerated() {
                guard let parameter = plan.argumentByParameter.first(where: { $0.value == index })?.key
                else { return nil }
                let expected = parameter == 2 ? sema.types.booleanType : sema.types.intType
                let inferred = sema.bindings.exprType(for: argument.expr)
                    ?? driver.inferExpr(argument.expr, ctx: ctx, locals: &locals, expectedType: expected)
                guard sema.types.isSubtype(inferred, expected) else { return nil }
            }
        }

        let rangeKind = receiverKind ?? .intRange
        // STDLIB-523: UIntRange / ULongRange support
        // Note on lowering: UIntRange/ULongRange do not require separate lowering
        // passes or runtime helpers. All numeric ranges (Int, Long, UInt, ULong)
        // share the same RuntimeRangeBox representation (first/last/step stored as
        // Swift Int, which is platform-sized -- 64-bit on all supported platforms).
        // The existing __kk_range_* runtime functions handle unsigned values correctly for the
        // common case because:
        //   - UInt values (0..UInt32.max) fit in the non-negative half of Int64
        //   - rangeTo/rangeUntil always produce non-negative step (+1)
        //   - Signed comparisons (<=, >=) are correct for non-negative values
        //   - Wrapping arithmetic (&+=) works identically for both representations
        // Limitation: ULong values > Int64.max (i.e. > 2^63-1) are stored via
        // bit-pattern reinterpretation and may produce incorrect iteration order
        // or comparison results. This is a known limitation; full ULong support
        // would require unsigned comparison helpers in the runtime.
        // Only CharRange needs separate helpers (__kk_char_range_*) due to box/unbox.

        if args.isEmpty, !ctx.ast.arena.isExplicitCall(id) {
            // Only actual property syntax may use the declarationless result
            // route without invocation. Ordinary property lookup remains
            // available for every other name.
            guard isEndpointProperty else { return nil }
            if let propertyResult = driver.helpers.lookupMemberProperty(
                named: calleeName,
                receiverType: sema.types.makeNonNullable(receiverType ?? sema.types.anyType),
                sema: sema
            ) {
                sema.bindings.bindIdentifier(id, symbol: propertyResult.symbol)
            } else if let receiverType {
                let lookupType = sourceLevelRangeMemberLookupType(
                    receiverExpr: receiverID, receiverType: receiverType,
                    sema: sema, interner: interner, allowSyntacticRangeExpression: true
                ) ?? receiverType
                if let owner = resolveClassTypeSymbol(lookupType, sema: sema),
                   sema.symbols.isSourceBackedSymbol(owner.classType.classSymbol)
                {
                    // A nominal source/artifact receiver, including the
                    // normalized view of a range literal, owns its endpoints.
                    return nil
                }
            }
        }

        let callbackExpectation = rangeMemberLambdaExpectation(
            calleeName: calleeName,
            knownNames: knownNames,
            argCount: args.count,
            sema: sema,
            rangeKind: rangeKind
        )
        // The existing one-callback bootstrap contract uses the
        // declaration's transform or Boolean predicate parameter name.
        // Ordinary source overloads were considered above.
        let callbackLabel: InternedString? = if calleeName == knownNames.mapMember {
            knownNames.transform
        } else if let callbackExpectation, args.count == 1, callbackExpectation.argumentIndex == 0,
                  case let .functionType(expectedFunction) = sema.types.kind(of: callbackExpectation.expectedType),
                  expectedFunction.returnType == sema.types.booleanType
        {
            interner.intern("predicate")
        } else {
            nil
        }
        if let callbackLabel, let argument = args.first, argument.label != nil || argument.isSpread {
            guard let callRange = ctx.ast.arena.exprRange(id),
                  case .success = OverloadResolver.mapArgumentShape(
                      names: [callbackLabel], hasDefaults: [false], isVararg: [false],
                      isCallableParameter: { _ in true },
                      callArgs: [CallArg.source(
                          argument, type: sema.bindings.exprType(for: argument.expr) ?? sema.types.anyType,
                          callRange: callRange, ast: ctx.ast
                      )],
                      isCallableArgument: { _ in false }
                  )
            else { return nil }
        }

        var mappedElementType: TypeID?
        var fixedFoldAccumulatorType: TypeID?
        if let expectation = callbackExpectation,
            args.indices.contains(expectation.argumentIndex)
        {
            let isFold = calleeName == knownNames.fold || calleeName == knownNames.foldIndexed
            let callbackIndex: Int
            if isFold, args.contains(where: { $0.label != nil || $0.isSpread }) {
                guard let callRange = ctx.ast.arena.exprRange(id),
                      case let .success(mapping) = OverloadResolver.mapArgumentShape(
                          names: [interner.intern("initial"), interner.intern("operation")],
                          hasDefaults: [false, false], isVararg: [false, false],
                          isCallableParameter: { $0 == 1 },
                          callArgs: args.map {
                              CallArg.source($0, type: sema.bindings.exprType(for: $0.expr) ?? sema.types.anyType,
                                             callRange: callRange, ast: ctx.ast)
                          },
                          isCallableArgument: { index in
                              ctx.ast.arena.expr(args[index].expr)?.isLambdaOrCallableRef == true
                          }
                      ),
                      let operationIndex = mapping.parameterMapping.first(where: { $0.value == 1 })?.key
                else { return nil }
                callbackIndex = operationIndex
            } else {
                callbackIndex = expectation.argumentIndex
            }
            guard args.indices.contains(callbackIndex) else { return nil }
            let lambdaArgExpr = args[callbackIndex].expr
            if let lambdaExpr = ctx.ast.arena.expr(lambdaArgExpr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(lambdaArgExpr)
            }
            let inferredTransformType = driver.inferExpr(
                lambdaArgExpr,
                ctx: ctx,
                locals: &locals,
                expectedType: expectation.expectedType
            )
            // Left reduction may widen its accumulator, but the operation
            // must accept both the initial element and its own result there.
            // Use the ordinary callable witness for each required input;
            // do not synthesize a generic result for the retained bridge.
            if expectation.argumentIndex == 0,
               case let .functionType(expectedReduction) = sema.types.kind(of: expectation.expectedType),
               expectedReduction.params.count >= 2,
               expectedReduction.params.suffix(2).allSatisfy({ $0 == expectedReduction.returnType }),
               inferredTransformType != sema.types.nothingType,
               inferredTransformType != sema.types.errorType
            {
                let inputShape = sema.types.make(.functionType(FunctionType(
                    params: expectedReduction.params, returnType: sema.types.nullableAnyType
                )))
                guard let witness = sema.types.functionTypeWitness(
                    from: inferredTransformType, compatibleWith: inputShape
                ), case let .functionType(operation) = sema.types.kind(of: witness)
                else { return nil }
                var repeatedInputs = expectedReduction.params
                repeatedInputs[repeatedInputs.count - 2] = operation.returnType
                let repeatedShape = sema.types.make(.functionType(FunctionType(
                    params: repeatedInputs, returnType: sema.types.nullableAnyType
                )))
                guard sema.types.functionTypeWitness(from: witness, compatibleWith: repeatedShape) != nil
                else { return nil }
            }
            // A retained fold callback still needs a real non-null callable
            // with the runtime's input count. Leave accumulator inference to
            // declared overloads; this only rejects invalid bootstrap shapes.
            // Bottom never returns a value and error types retain diagnostics.
            if isFold, inferredTransformType != sema.types.nothingType,
               inferredTransformType != sema.types.errorType
            {
                guard sema.types.nullability(of: inferredTransformType) != .nullable,
                      let operation = sema.types.uniqueStructuralFunctionType(for: inferredTransformType)
                        ?? sema.types.nominalFunctionType(for: inferredTransformType),
                      !operation.isSuspend,
                      case let .functionType(expected) = sema.types.kind(of: expectation.expectedType),
                      operation.inputCount == expected.inputCount
                else { return nil }

                // A concrete plain function value must accept every fixed
                // input and its own accumulator result on the next iteration.
                // Keep contextual expressions (including branches), generic
                // and receiver functions on their existing inference path.
                if case .functionType = sema.types.kind(of: inferredTransformType),
                   operation.receiver == nil, operation.contextReceivers.isEmpty,
                   hasFixedRangeFoldValueType(lambdaArgExpr, ast: ctx.ast),
                   !sema.types.typeContainsAnyTypeParamIncludingCaptured(inferredTransformType),
                   !typeContainsErrorType(inferredTransformType, sema: sema)
                {
                    let accumulatorIndex = expected.params.count - 2
                    var inputs = expected.params
                    inputs[accumulatorIndex] = operation.returnType
                    let repeatedShape = sema.types.make(.functionType(FunctionType(
                        params: inputs, returnType: sema.types.nullableAnyType
                    )))
                    guard sema.types.functionTypeWitness(
                        from: inferredTransformType, compatibleWith: repeatedShape
                    ) != nil else { return nil }

                    // Do not re-infer a deferred initial expression or impose
                    // its provisional type as a generic accumulator constraint.
                    let initialExpr = args[1 - callbackIndex].expr
                    if let initial = sema.bindings.exprType(for: initialExpr),
                       hasFixedRangeFoldValueType(initialExpr, ast: ctx.ast),
                       !sema.types.typeContainsAnyTypeParamIncludingCaptured(initial),
                       !typeContainsErrorType(initial, sema: sema),
                       !sema.bindings.isRangeExpr(initialExpr)
                    {
                        let parameter = operation.params[accumulatorIndex]
                        inputs[accumulatorIndex] = integerLiteralFitsParameter(
                            initialExpr, parameterType: parameter, ctx: ctx
                        ) ? parameter : initial
                        let initialShape = sema.types.make(.functionType(FunctionType(
                            params: inputs, returnType: sema.types.nullableAnyType
                        )))
                        guard sema.types.functionTypeWitness(
                            from: inferredTransformType, compatibleWith: initialShape
                        ) != nil else { return nil }
                    }
                }

                // A concrete ordinary function value can pin the accumulator
                // type from both sides of (R, T) -> R. Leave contextual
                // lambdas/references, widening and deferred inference to
                // actual generic declarations. The bare path only recognizes
                // this fixed witness when its existing runtime route is real.
                if !safeCall, callbackIndex == 1,
                   ctx.ast.arena.expr(lambdaArgExpr)?.isLambdaOrCallableRef != true,
                   operation.receiver == nil, operation.contextReceivers.isEmpty,
                   operation.params.count == expected.params.count,
                   operation.params.count >= 2,
                   MemberRuntimeDispatch.rangeRuntimeLinkName(for: MemberDispatchKey(
                       receiverKind: rangeKind, memberName: interner.resolve(calleeName), arity: args.count
                   )) != nil
                {
                    let accumulatorIndex = operation.params.count - 2
                    let accumulator = operation.returnType
                    if operation.params[accumulatorIndex] == accumulator,
                       !sema.types.typeContainsAnyTypeParam(accumulator),
                       !typeContainsErrorType(accumulator, sema: sema)
                    {
                        let initialExpr = args[0].expr
                        let initial = sema.bindings.exprType(for: initialExpr)
                            ?? driver.inferExpr(initialExpr, ctx: ctx, locals: &locals)
                        var expectedParams = expected.params
                        expectedParams[accumulatorIndex] = accumulator
                        let fixedOperation = sema.types.make(.functionType(FunctionType(
                            params: expectedParams, returnType: accumulator
                        )))
                        if !typeContainsErrorType(initial, sema: sema),
                           sema.types.isSubtype(initial, accumulator),
                           sema.types.functionTypeWitness(
                               from: inferredTransformType, compatibleWith: fixedOperation
                           ) != nil
                        {
                            fixedFoldAccumulatorType = accumulator
                        }
                    }
                }
            }
            // A retained Unit callback accepts contextual lambda/reference
            // coercion, but an already-typed value needs an ordinary function
            // witness. Keep JVM's separate platform callback contract and
            // defer nullable/error/bottom values to their existing routes.
            if case let .functionType(expected) = sema.types.kind(of: expectation.expectedType),
               expected.returnType == sema.types.unitType,
               driver.compilationContext?.options.emit.isJVM != true,
               ctx.ast.arena.expr(lambdaArgExpr)?.isLambdaOrCallableRef != true,
               inferredTransformType != sema.types.nothingType,
               inferredTransformType != sema.types.errorType,
               sema.types.nullability(of: inferredTransformType) != .nullable,
               sema.types.functionTypeWitness(from: inferredTransformType, compatibleWith: expectation.expectedType) == nil
            {
                return nil
            }
            if calleeName == knownNames.mapMember || calleeName == knownNames.mapIndexed
                || calleeName == knownNames.mapNotNull {
                // The existing function witness checks input applicability
                // and preserves the actual result for every expression form.
                // Do not send an incompatible callable into the range ABI.
                guard let witness = sema.types.functionTypeWitness(
                    from: inferredTransformType, compatibleWith: expectation.expectedType
                ), case let .functionType(function) = sema.types.kind(of: witness)
                else { return nil }
                if case let .lambdaLiteral(_, body, _, _) = ctx.ast.arena.expr(lambdaArgExpr),
                   let bodyType = sema.bindings.exprType(for: body)
                {
                    // A contextual lambda can retain the erased return hint
                    // even though its checked body has a more precise type.
                    mappedElementType = bodyType
                } else {
                    mappedElementType = function.returnType
                }
            }
            if case let .functionType(expectedFunction) = sema.types.kind(of: expectation.expectedType),
               expectedFunction.returnType == sema.types.booleanType,
               inferredTransformType != sema.types.nothingType,
               inferredTransformType != sema.types.errorType,
               sema.types.functionTypeWitness(
                   from: inferredTransformType, compatibleWith: expectation.expectedType
               ) == nil
            {
                // Preserve the ordinary predicate parameter/return contract for
                // callable values; bottom never returns and errors already diagnose.
                return nil
            }
        }

        if isRangeMemberReturningCollection(calleeName, knownNames: knownNames) {
            sema.bindings.markCollectionExpr(id)
        }
        if calleeName == knownNames.reversed {
            sema.bindings.markRangeExpr(id)
            if sema.bindings.isCharRangeExpr(receiverID) {
                sema.bindings.markCharRangeExpr(id)
            }
            if sema.bindings.isUIntRangeExpr(receiverID) {
                sema.bindings.markUIntRangeExpr(id)
            }
            if sema.bindings.isULongRangeExpr(receiverID) {
                sema.bindings.markULongRangeExpr(id)
            }
        }

        let resultType = fixedFoldAccumulatorType ?? rangeMemberResultType(
            calleeName: calleeName,
            knownNames: knownNames,
            sema: sema,
            interner: interner,
            receiverType: receiverType,
            rangeKind: rangeKind,
            mappedElementType: mappedElementType
        )
        let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

    private func hasFixedRangeFoldValueType(_ expression: ExprID, ast: ASTModule) -> Bool {
        switch ast.arena.expr(expression) {
        case .nameRef, .asCast, .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral,
             .floatLiteral, .doubleLiteral, .charLiteral, .nullLiteral, .boolLiteral,
             .stringLiteral, .stringTemplate:
            return true
        default:
            return false
        }
    }

    private func tryRangeMembershipFallback(
        calleeName: InternedString,
        knownNames: KnownCompilerNames,
        args: [CallArgument],
        containsParameterType: TypeID,
        safeCall: Bool,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        switch calleeName {
        case knownNames.contains:
            guard let argument = args.first, args.count == 1 else { return nil }
            let argumentType = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals)
            guard !argument.isSpread,
                  argument.label == nil || argument.label == knownNames.value,
                  ctx.sema.types.isSubtype(argumentType, containsParameterType)
            else { return nil }
        case knownNames.isEmpty:
            guard args.isEmpty else { return nil }
        default:
            return nil
        }
        let resultType = ctx.sema.types.booleanType
        return safeCall ? ctx.sema.types.makeNullable(resultType) : resultType
    }

    private func isLongRangeCrossTypeContains(
        _ argumentTypes: [TypeID]?,
        sema: SemaModule
    ) -> Bool {
        guard let argumentTypes, argumentTypes.count == 1 else {
            return false
        }
        let argumentType = sema.types.makeNonNullable(argumentTypes[0])
        return argumentType == sema.types.byteType
            || argumentType == sema.types.intType
            || argumentType == sema.types.shortType
    }

    private func isULongRangeCrossTypeContains(
        _ argumentTypes: [TypeID]?,
        sema: SemaModule
    ) -> Bool {
        guard let argumentTypes, argumentTypes.count == 1 else {
            return false
        }
        let argumentType = sema.types.makeNonNullable(argumentTypes[0])
        return argumentType == sema.types.ubyteType
            || argumentType == sema.types.uintType
            || argumentType == sema.types.ushortType
    }

    func isContextualizableIntegerLiteral(_ exprID: ExprID, ast: ASTModule) -> Bool {
        guard let expr = ast.arena.expr(exprID) else { return false }
        switch expr {
        case .intLiteral:
            return true
        case let .unaryExpr(op, operand, _):
            guard op == .unaryPlus || op == .unaryMinus else { return false }
            if case .intLiteral = ast.arena.expr(operand) {
                return true
            }
            return false
        default:
            return false
        }
    }

    func isContextualizableUnsignedIntegerLiteral(_ exprID: ExprID, ast: ASTModule) -> Bool {
        guard let expr = ast.arena.expr(exprID) else { return false }
        if case .uintLiteral = expr {
            return true
        }
        return false
    }

    func longRangeContainsMemberSymbol(
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID? {
        wideRangeContainsMemberSymbol(
            receiverType: receiverType, isUnsigned: false,
            sema: sema, interner: interner
        )
    }

    private func wideRangeContainsMemberSymbol(
        receiverType: TypeID,
        isUnsigned: Bool,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID? {
        let containsName = interner.intern("contains")
        let rangeFQName = [
            interner.intern("kotlin"),
            interner.intern("ranges"),
            interner.intern(isUnsigned ? "ULongRange" : "LongRange"),
        ]
        let matches: (SymbolID) -> Bool = { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.count == 1,
                  sema.types.makeNonNullable(signature.parameterTypes[0]) == (isUnsigned ? sema.types.ulongType : sema.types.longType),
                  let declaredReceiver = signature.receiverType,
                  let receiverSymbol = self.driver.helpers.nominalSymbol(
                      of: sema.types.makeNonNullable(declaredReceiver),
                      types: sema.types
                  ),
                  let receiverInfo = sema.symbols.symbol(receiverSymbol)
            else {
                return false
            }
            return receiverInfo.fqName == rangeFQName
        }

        let candidates = driver.helpers.collectMemberFunctionCandidates(
            named: containsName,
            receiverType: sema.types.makeNonNullable(receiverType),
            sema: sema,
            interner: interner
        )
        if let candidate = candidates.first(where: matches) {
            return candidate
        }
        return sema.symbols.lookupAll(fqName: [
            interner.intern("kotlin"),
            interner.intern("ranges"),
            containsName,
        ]).first(where: matches)
    }

    func applicableWideRangeContainsMember(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        kind: MemberDispatchReceiverKind
    ) -> SymbolID? {
        guard request.explicitTypeArgs.isEmpty else { return nil }
        let member = switch kind {
        case .longRange:
            longRangeContainsMemberSymbol(receiverType: receiverType, sema: request.sema, interner: request.interner)
        case .ulongRange:
            ulongRangeContainsMemberSymbol(receiverType: receiverType, sema: request.sema, interner: request.interner)
        default:
            nil as SymbolID?
        }
        guard let member,
              let signature = request.sema.symbols.functionSignature(for: member),
              parameterMappingForCallArguments(request.args, in: signature, callRange: request.range, ctx: request.ctx) != nil,
              request.ctx.filterByVisibility([member]).0.contains(member)
        else { return nil }
        return member
    }

    func ulongRangeContainsMemberSymbol(
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID? {
        wideRangeContainsMemberSymbol(
            receiverType: receiverType, isUnsigned: true,
            sema: sema, interner: interner
        )
    }

    private func bindSourceRangeHOFCall(
        _ id: ExprID,
        calleeName: InternedString,
        receiverID: ExprID,
        args: [CallArgument],
        safeCall: Bool,
        earlySource: (candidates: [SymbolID], argumentMapping: [Int: Int])?,
        explicitTypeArgs: [TypeID],
        foundSourceDeclaration: inout Bool,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        guard let receiverType = sema.bindings.exprType(for: receiverID),
              let rangeKind = MemberRuntimeDispatch.memberCallReceiverKind(
                  MemberRuntimeDispatch.rangeReceiverKind(
                      receiverExpr: receiverID,
                      receiverType: receiverType,
                      sema: sema,
                      interner: interner
                  ),
                  receiverExpr: receiverID,
                  ast: ctx.ast
              )
        else {
            return nil
        }

        let argumentTypesForSourceLookup: [TypeID]? = if calleeName == knownNames.contains {
            args.map { argument in
                if rangeKind == .longRange,
                   isContextualizableIntegerLiteral(argument.expr, ast: ctx.ast)
                {
                    return driver.inferExpr(
                        argument.expr,
                        ctx: ctx,
                        locals: &locals,
                        expectedType: sema.types.longType
                    )
                }
                if rangeKind == .ulongRange,
                   isContextualizableUnsignedIntegerLiteral(argument.expr, ast: ctx.ast)
                {
                    return driver.inferExpr(
                        argument.expr,
                        ctx: ctx,
                        locals: &locals,
                        expectedType: sema.types.ulongType
                    )
                }
                return driver.inferExpr(argument.expr, ctx: ctx, locals: &locals)
            }
        } else {
            nil
        }
        let argumentLabelsForSourceLookup: [InternedString?]? = if calleeName == knownNames.contains {
            args.map(\.label)
        } else {
            nil
        }

        let sourceLookupReceiverType = sourceLevelRangeMemberLookupType(
            receiverExpr: receiverID,
            receiverType: receiverType,
            sema: sema,
            interner: interner
        ) ?? receiverType
        if calleeName == knownNames.contains {
            if rangeKind == .longRange, !isLongRangeCrossTypeContains(argumentTypesForSourceLookup, sema: sema) {
                return nil
            }
            if rangeKind == .ulongRange, !isULongRangeCrossTypeContains(argumentTypesForSourceLookup, sema: sema) {
                return nil
            }
        }
        let eligibility = requireLeanResult(LeanParser.rangeMemberEligibility(
            receiver: rangeKind,
            member: interner.resolve(calleeName),
            arity: args.count
        ))
        guard eligibility.sourceLookup, let callRange = ctx.ast.arena.exprRange(id) else {
            return nil
        }
        let candidates: [SymbolID]
        if let earlySource {
            candidates = earlySource.candidates
        } else {
            let declared = sourceRangeHOFCandidates(
                calleeName: calleeName, rangeKind: rangeKind, argCount: args.count,
                argumentTypes: argumentTypesForSourceLookup, argumentLabels: argumentLabelsForSourceLookup,
                ctx: ctx, sema: sema, interner: interner
            )
            let visible = Set(ctx.filterByVisibility(declared).0)
            let exactMemberFQName = driver.helpers.nominalSymbol(of: sourceLookupReceiverType, types: sema.types)
                .flatMap(sema.symbols.symbol).map { $0.fqName + [calleeName] }
            let nominal = declared.filter { candidate in
                exactMemberFQName == sema.symbols.symbol(candidate)?.fqName
                    && sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil
                    && visible.contains(candidate)
            }
            if !nominal.isEmpty {
                candidates = nominal
            } else {
                let scoped = ctx.scope.lookup(calleeName, matching: visible.contains)
                candidates = scoped.isEmpty ? declared.filter(visible.contains) : scoped
            }
        }
        guard !candidates.isEmpty else { return nil }
        foundSourceDeclaration = true
        if !args.isEmpty {
            let signature = candidates.count == 1
                ? sema.symbols.functionSignature(for: candidates[0]) : nil
            let parameterMapping = earlySource?.argumentMapping ?? signature.flatMap {
                parameterMappingForCallArguments(args, in: $0, callRange: callRange, ctx: ctx)
            }

            // Resolve non-lambda inputs first so a reordered named accumulator
            // supplies the same contextual type as a positional one.
            var nonLambdaArgumentTypes: [Int: TypeID] = [:]
            var callbackIndices: [Int] = []
            for (index, argument) in args.enumerated() {
                if ctx.ast.arena.expr(argument.expr)?.isLambdaOrCallableRef == true {
                    callbackIndices.append(index)
                    continue
                }
                let expected = signature.flatMap { signature in
                    parameterMapping?[index].flatMap { parameterIndex in
                        contextualCallArgumentType(argument, parameterIndex: parameterIndex, in: signature, ctx: ctx)
                    }
                }
                let expectedType = expected.flatMap { typeMentionsTypeParameter($0, sema: sema) ? nil : $0 }
                nonLambdaArgumentTypes[index] = driver.inferExpr(
                    argument.expr, ctx: ctx, locals: &locals, expectedType: expectedType
                )
            }
            for index in callbackIndices {
                let argument = args[index]
                let expectedType: TypeID?
                if case .callableRef = ctx.ast.arena.expr(argument.expr) {
                    expectedType = callableReferenceExpectedType(
                        at: index, argumentLabel: argument.label, args: args, callRange: callRange,
                        candidates: candidates, receiverType: sourceLookupReceiverType,
                        inferredNonLambdaArgTypes: nonLambdaArgumentTypes, resolver: ctx.resolver, ctx: ctx
                    )
                } else {
                    expectedType = lambdaLiteralExpectedType(
                        at: index, args: args, callRange: callRange, candidates: candidates,
                        receiverType: sourceLookupReceiverType, inferredNonLambdaArgTypes: nonLambdaArgumentTypes,
                        resolver: ctx.resolver, sema: sema, ctx: ctx
                    ).type
                }
                _ = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals, expectedType: expectedType)
                sema.bindings.markCollectionHOFLambdaExpr(argument.expr)
            }
        }

        // Keep early callback context, but let the resolver validate the call
        // and infer its type arguments from the actual source signature.
        let callArgs = args.map { argument in
            let literal = integerArgumentValues(argument.expr, ctx: ctx)
            return CallArg.source(
                argument, type: sema.bindings.exprType(for: argument.expr) ?? sema.types.anyType,
                callRange: callRange, ast: ctx.ast, signedIntegerLiteral: literal.signed,
                unsignedIntegerLiteral: literal.unsigned
            )
        }
        let resolved = ctx.resolver.resolveCall(
            candidates: candidates,
            call: CallExpr(range: callRange, calleeName: calleeName, args: callArgs, explicitTypeArgs: explicitTypeArgs),
            expectedType: nil,
            implicitReceiverType: sourceLookupReceiverType,
            ctx: sema
        )
        guard resolved.diagnostic == nil, let chosen = resolved.chosenCallee else { return nil }

        let returnType = bindCallAndResolveReturnType(id, chosen: chosen, resolved: resolved, sema: sema)
        if isRangeMemberReturningCollection(calleeName, knownNames: knownNames) {
            sema.bindings.markCollectionExpr(id)
        }
        let finalType = safeCall ? sema.types.makeNullable(returnType) : returnType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

    func hasIntRangeSourceBackedContainsCandidate(
        receiverType: TypeID,
        argumentType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        collectRangeSourceExtensionCandidates(
            named: interner.intern("contains"),
            receiverType: receiverType,
            sema: sema,
            interner: interner
        ).contains { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.count == 1
            else {
                return false
            }
            return signature.parameterTypes[0] == argumentType
        }
    }

    private func isCrossTypeContainsCandidate(
        _ candidate: SymbolID,
        sema: SemaModule,
        parameterTypes: @autoclosure () -> [TypeID]
    ) -> Bool {
        guard let signature = sema.symbols.functionSignature(for: candidate),
              signature.parameterTypes.count == 1
        else {
            return false
        }
        return parameterTypes().contains(signature.parameterTypes[0])
    }

    func isIntRangeCrossTypeContainsCandidate(_ candidate: SymbolID, sema: SemaModule) -> Bool {
        isCrossTypeContainsCandidate(
            candidate, sema: sema,
            parameterTypes: [sema.types.byteType, sema.types.longType, sema.types.shortType]
        )
    }

    func isUIntRangeCrossTypeContainsCandidate(_ candidate: SymbolID, sema: SemaModule) -> Bool {
        isCrossTypeContainsCandidate(
            candidate, sema: sema,
            parameterTypes: [sema.types.ubyteType, sema.types.ulongType, sema.types.ushortType]
        )
    }

    func sourceRangeHOFCandidates(
        calleeName: InternedString,
        rangeKind: MemberDispatchReceiverKind,
        argCount: Int,
        argumentTypes: [TypeID]? = nil,
        argumentLabels: [InternedString?]? = nil,
        ctx: TypeInferenceContext,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        guard let expectedReceiverFQ = expectedRangeClassFQ(rangeKind: rangeKind, interner: interner) else {
            return []
        }

        let scopedCandidates = Set(ctx.scope.lookupMergingChain(calleeName))
        let rangesPackage = KnownCompilerNames(interner: interner).kotlinRangesPackage
        return sema.symbols.lookupByShortName(calleeName).filter { candidate in
            guard let symbolInfo = sema.symbols.symbol(candidate),
                  symbolInfo.kind == .function,
                  sema.symbols.isSourceBackedSymbol(candidate),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType
            else {
                return false
            }

            guard argCount <= signature.parameterTypes.count else { return false }
            if let argumentTypes {
                guard argumentTypes.count == signature.parameterTypes.count,
                      zip(argumentTypes, signature.parameterTypes).allSatisfy({ $0 == $1 })
                else {
                    return false
                }
            }
            if let argumentLabels {
                guard argumentLabels.count == signature.parameterTypes.count,
                      argumentLabels.indices.allSatisfy({ index in
                          guard let label = argumentLabels[index] else { return true }
                          guard index < signature.valueParameterSymbols.count,
                                let parameter = sema.symbols.symbol(signature.valueParameterSymbols[index])
                          else {
                              return false
                          }
                          return parameter.name == label
                      })
                else {
                    return false
                }
            }
            for missingIndex in argCount..<signature.parameterTypes.count {
                guard missingIndex < signature.valueParameterHasDefaultValues.count,
                      signature.valueParameterHasDefaultValues[missingIndex]
                else {
                    return false
                }
            }

            let declaredNonNull = sema.types.makeNonNullable(declaredReceiver)
            guard case let .classType(classType) = sema.types.kind(of: declaredNonNull),
                  let receiverSymbol = sema.symbols.symbol(classType.classSymbol)
            else {
                return false
            }

            guard receiverSymbol.fqName == expectedReceiverFQ,
                  !ctx.isImportedSymbolShadowedBySource(candidate),
                  !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                  ctx.visibilityChecker.isAccessible(
                      symbolInfo, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                  )
            else { return false }

            let declarationOwner = Array(symbolInfo.fqName.dropLast())
            let isReceiverMember = declarationOwner == expectedReceiverFQ
                && sema.symbols.parentSymbol(for: candidate) == classType.classSymbol
            let isBundledRangeExtension = declarationOwner == rangesPackage
                && isBundledRangePackageExtension(candidate, sema: sema)
            // An extension's semantic parent can be its receiver even when
            // another package owns the declaration. That does not import it.
            return isReceiverMember || isBundledRangeExtension || scopedCandidates.contains(candidate)
        }

    }

    private func expectedRangeClassFQ(
        rangeKind: MemberDispatchReceiverKind,
        interner: StringInterner
    ) -> [InternedString]? {
        let kotlin = interner.intern("kotlin")
        let ranges = interner.intern("ranges")
        switch rangeKind {
        case .intRange:
            return [kotlin, ranges, interner.intern("IntRange")]
        case .intProgression:
            return [kotlin, ranges, interner.intern("IntProgression")]
        case .longProgression:
            return [kotlin, ranges, interner.intern("LongProgression")]
        case .ulongProgression:
            return [kotlin, ranges, interner.intern("ULongProgression")]
        case .charProgression:
            return [kotlin, ranges, interner.intern("CharProgression")]
        case .longRange:
            return [kotlin, ranges, interner.intern("LongRange")]
        case .charRange:
            return [kotlin, ranges, interner.intern("CharRange")]
        case .uintRange:
            return [kotlin, ranges, interner.intern("UIntRange")]
        case .uintProgression:
            return [kotlin, ranges, interner.intern("UIntProgression")]
        case .ulongRange:
            return [kotlin, ranges, interner.intern("ULongRange")]
        default:
            return nil
        }
    }

    private func isRangeMemberReturningCollection(_ calleeName: InternedString, knownNames: KnownCompilerNames) -> Bool {
        switch calleeName {
        case knownNames.toList, knownNames.mapMember, knownNames.mapIndexed, knownNames.mapNotNull,
             knownNames.filter, knownNames.filterIndexed, knownNames.filterNot,
             knownNames.chunked, knownNames.windowed, knownNames.take, knownNames.drop, knownNames.sorted:
            return true
        default:
            return false
        }
    }

    private func rangeMemberElementType(
        sema: SemaModule,
        rangeKind: MemberDispatchReceiverKind
    ) -> TypeID {
        if rangeKind.isCharRangeLike {
            return sema.types.charType
        }
        if rangeKind.isLongRangeLike {
            return sema.types.longType
        }
        if rangeKind.isUIntRangeLike {
            return sema.types.uintType
        }
        if rangeKind.isULongRangeLike {
            return sema.types.ulongType
        }
        return sema.types.intType
    }

    private func rangeMemberResultType(
        calleeName: InternedString,
        knownNames: KnownCompilerNames,
        sema: SemaModule,
        interner: StringInterner,
        receiverType: TypeID? = nil,
        rangeKind: MemberDispatchReceiverKind,
        mappedElementType: TypeID? = nil
    ) -> TypeID {
        let elementType = rangeMemberElementType(sema: sema, rangeKind: rangeKind)
        switch calleeName {
        case knownNames.first, knownNames.last, knownNames.start,
             knownNames.endInclusive, knownNames.endExclusive, knownNames.sum,
             knownNames.reduce, knownNames.reduceIndexed:
            return elementType
        case knownNames.firstOrNull, knownNames.lastOrNull,
             knownNames.find, knownNames.findLast:
            return sema.types.makeNullable(elementType)
        case knownNames.count:
            return sema.types.intType
        case knownNames.step:
            // Signed and unsigned wide progressions store a signed Long step.
            // Other retained progression carriers use an Int step.
            return rangeKind.isLongRangeLike || rangeKind.isULongRangeLike
                ? sema.types.longType : sema.types.intType
        case knownNames.anyMember, knownNames.allMember, knownNames.noneMember:
            return sema.types.booleanType
        case knownNames.forEach:
            return sema.types.unitType
        case knownNames.toList, knownNames.filter, knownNames.filterIndexed, knownNames.filterNot,
             knownNames.take, knownNames.drop, knownNames.sorted:
            return rangeMemberListType(elementType: elementType, sema: sema, interner: interner)
        case knownNames.mapMember, knownNames.mapIndexed:
            return rangeMemberListType(elementType: mappedElementType ?? sema.types.anyType, sema: sema, interner: interner)
        case knownNames.mapNotNull:
            return rangeMemberListType(
                elementType: sema.types.makeNonNullable(mappedElementType ?? sema.types.anyType),
                sema: sema, interner: interner
            )
        case knownNames.fold, knownNames.foldIndexed:
            return sema.types.anyType
        case knownNames.chunked, knownNames.windowed:
            return rangeMemberListType(
                elementType: rangeMemberListType(elementType: elementType, sema: sema, interner: interner),
                sema: sema,
                interner: interner
            )
        case knownNames.reversed:
            return rangeMemberRangeType(
                receiverType: receiverType,
                elementType: elementType,
                sema: sema,
                knownNames: knownNames,
                rangeKind: rangeKind
            )
        default:
            return sema.types.anyType
        }
    }

    private func rangeMemberListType(
        elementType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        makeSyntheticListType(
            symbols: sema.symbols, types: sema.types, interner: interner, elementType: elementType
        )
    }

    private func rangeMemberRangeType(
        receiverType: TypeID?,
        elementType: TypeID,
        sema: SemaModule,
        knownNames: KnownCompilerNames,
        rangeKind: MemberDispatchReceiverKind
    ) -> TypeID {
        let progressionName: InternedString
        if rangeKind.isLongRangeLike {
            progressionName = knownNames.longProgression
        } else if rangeKind.isUIntRangeLike {
            progressionName = knownNames.uintProgression
        } else if rangeKind.isULongRangeLike {
            progressionName = knownNames.ulongProgression
        } else if elementType == sema.types.charType {
            progressionName = knownNames.charProgression
        } else {
            progressionName = knownNames.intProgression
        }
        if let progression = canonicalRangeClassType(named: progressionName, knownNames: knownNames, sema: sema) {
            return progression
        }

        if let receiverType,
           case .classType = sema.types.kind(of: sema.types.makeNonNullable(receiverType))
        {
            return sema.types.makeNonNullable(receiverType)
        }

        if rangeKind.isULongRangeLike {
            return sema.types.ulongType
        }
        if rangeKind.isUIntRangeLike {
            return sema.types.uintType
        }
        if rangeKind.isLongRangeLike {
            return sema.types.longType
        }
        if elementType == sema.types.charType {
            return sema.types.intType
        }

        return canonicalRangeClassType(named: knownNames.intRange, knownNames: knownNames, sema: sema)
            ?? sema.types.intType
    }

    private func rangeMemberLambdaExpectation(
        calleeName: InternedString,
        knownNames: KnownCompilerNames,
        argCount: Int,
        sema: SemaModule,
        rangeKind: MemberDispatchReceiverKind
    ) -> (argumentIndex: Int, expectedType: TypeID)? {
        let elementType = rangeMemberElementType(sema: sema, rangeKind: rangeKind)
        let expectation: (Int, [TypeID], TypeID)?
        switch calleeName {
        case knownNames.forEach:
            guard argCount == 1 else { return nil }
            expectation = (0, [elementType], sema.types.unitType)
        case knownNames.mapMember:
            guard argCount == 1 else { return nil }
            expectation = (0, [elementType], sema.types.nullableAnyType)
        case knownNames.mapNotNull:
            guard argCount == 1 else { return nil }
            expectation = (0, [elementType], sema.types.nullableAnyType)
        case knownNames.filter, knownNames.filterNot, knownNames.find, knownNames.findLast,
             knownNames.first, knownNames.firstOrNull, knownNames.last, knownNames.lastOrNull,
             knownNames.anyMember, knownNames.allMember, knownNames.noneMember:
            guard argCount == 1 else { return nil }
            expectation = (0, [elementType], sema.types.booleanType)
        case knownNames.mapIndexed:
            guard argCount == 1 else { return nil }
            expectation = (0, [sema.types.intType, elementType], sema.types.nullableAnyType)
        case knownNames.filterIndexed:
            guard argCount == 1 else { return nil }
            expectation = (0, [sema.types.intType, elementType], sema.types.booleanType)
        case knownNames.reduce:
            guard argCount == 1 else { return nil }
            expectation = (0, [elementType, elementType], elementType)
        case knownNames.reduceIndexed:
            guard argCount == 1 else { return nil }
            expectation = (0, [sema.types.intType, elementType, elementType], elementType)
        case knownNames.fold:
            guard argCount == 2 else { return nil }
            expectation = (1, [sema.types.anyType, elementType], sema.types.anyType)
        case knownNames.foldIndexed:
            guard argCount == 2 else { return nil }
            expectation = (1, [sema.types.intType, sema.types.anyType, elementType], sema.types.anyType)
        default:
            expectation = nil
        }
        guard let expectation else { return nil }
        let expectedType = sema.types.make(.functionType(FunctionType(
            params: expectation.1,
            returnType: expectation.2,
            isSuspend: false,
            nullability: .nonNull
        )))
        return (argumentIndex: expectation.0, expectedType: expectedType)
    }

    private func bindBootstrapRangeStep(
        _ id: ExprID,
        receiverKind: MemberDispatchReceiverKind?,
        argument: CallArgument?,
        receiverType: TypeID?,
        safeCall: Bool,
        knownNames: KnownCompilerNames,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        guard let argument, !argument.isSpread,
              argument.label == nil || argument.label == knownNames.step,
              let receiverKind
        else { return nil }

        let sema = ctx.sema
        let elementType: TypeID = switch receiverKind {
        case .intRange, .intProgression: sema.types.intType
        case .longRange, .longProgression: sema.types.longType
        case .charRange, .charProgression: sema.types.charType
        default: sema.types.errorType
        }
        guard elementType != sema.types.errorType else { return nil }
        let argumentType = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals)
        guard bootstrapRangeStepArgumentMatches(
            argument.expr, argumentType: argumentType, receiverKind: receiverKind, ctx: ctx
        ) else { return nil }

        let result = rangeMemberRangeType(
            receiverType: receiverType, elementType: elementType,
            sema: sema, knownNames: knownNames, rangeKind: receiverKind
        )
        sema.bindings.markRangeExpr(id)
        if receiverKind.isCharRangeLike { sema.bindings.markCharRangeExpr(id) }
        let type = safeCall ? sema.types.makeNullable(result) : result
        sema.bindings.bindExprType(id, type: type)
        return type
    }

    /// Shared argument contract for the retained signed/Char bootstrap step
    /// bridge. Ordinary declaration resolution owns all source-backed calls.
    func bootstrapRangeStepArgumentMatches(
        _ argument: ExprID,
        argumentType: TypeID,
        receiverKind: MemberDispatchReceiverKind,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        let parameterType = receiverKind.isLongRangeLike ? sema.types.longType : sema.types.intType
        return sema.types.isSubtype(argumentType, parameterType)
            || integerLiteralFitsParameter(argument, parameterType: parameterType, ctx: ctx)
    }
}
