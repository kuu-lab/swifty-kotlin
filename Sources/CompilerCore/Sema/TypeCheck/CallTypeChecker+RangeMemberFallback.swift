
import Foundation

extension CallTypeChecker {
    func tryRangeMemberFallback(
        _ id: ExprID,
        calleeName: InternedString,
        isClassNameReceiver: Bool,
        safeCall: Bool,
        receiverID: ExprID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        guard !isClassNameReceiver else { return nil }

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

        if calleeName == knownNames.take || calleeName == knownNames.drop,
           eligibility.sourceLookup, let rangeKind = typedReceiver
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

        if let sourceType = bindSourceRangeHOFCall(
            id,
            calleeName: calleeName,
            receiverID: receiverID,
            args: args,
            safeCall: safeCall,
            earlySource: earlySource,
            ctx: ctx,
            locals: &locals
        ) {
            return sourceType
        }

        // A declared overload that failed applicability needs ordinary
        // resolution or diagnostics, not a synthesized bootstrap result.
        if earlySource?.candidates.isEmpty == false { return nil }

        if let elementType = sema.bindings.floatingPointRangeElementType(forExpr: receiverID),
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
        if isOpenEndRangeReceiver,
           calleeName == knownNames.contains,
           let sourceType = bindSourceOpenEndRangeContainsCall(
            id,
            receiverID: receiverID,
            args: args,
            safeCall: safeCall,
            ctx: ctx,
            locals: &locals
           )
        {
            return sourceType
        }
        // The unbound intrinsic path models only the current element type,
        // never a cross-width overload. Those require a scoped declaration.
        let openEndContainsElementType = isOpenEndRangeReceiver ? receiverType.flatMap {
            driver.helpers.rangeLikeDeclaredElementType(for: $0, sema: sema, interner: interner)
        } : nil
        if isOpenEndRangeReceiver,
           let openEndResult = tryRangeMembershipFallback(
            calleeName: calleeName,
            knownNames: knownNames,
            args: args,
            containsParameterType: openEndContainsElementType,
            safeCall: safeCall,
            ctx: ctx,
            locals: &locals
           )
        {
            sema.bindings.bindExprType(id, type: openEndResult)
            return openEndResult
        }
        if isOpenEndRangeReceiver,
           calleeName == knownNames.contains,
           openEndContainsElementType != nil {
            return nil
        }
        if calleeName == knownNames.step, !args.isEmpty || ctx.ast.arena.isExplicitCall(id) {
            // Only signed/Char range boxes have a declarationless member-call
            // bridge. Other receivers must resolve an actual step declaration.
            return bindBootstrapRangeStep(
                id, receiverKind: typedReceiver, argument: args.count == 1 ? args.first : nil,
                receiverType: receiverType, safeCall: safeCall, knownNames: knownNames,
                ctx: ctx, locals: &locals
            )
        }

        guard eligibility.resultFallback else { return nil }

        // These endpoint names describe properties. A real same-named
        // extension function can still be selected by ordinary resolution.
        if ctx.ast.arena.isExplicitCall(id),
           [knownNames.start, knownNames.end, knownNames.endInclusive, knownNames.endExclusive].contains(calleeName)
        {
            return nil
        }

        let rangeKind = receiverKind ?? .intRange
        let isCharRange = rangeKind.isCharRangeLike
        let isLongRange = rangeKind.isLongRangeLike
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
        let isUIntRange = rangeKind.isUIntRangeLike
        let isULongRange = rangeKind.isULongRangeLike

        if args.isEmpty, !ctx.ast.arena.isExplicitCall(id),
           [knownNames.step, knownNames.start, knownNames.end, knownNames.endInclusive,
            knownNames.endExclusive, knownNames.first, knownNames.last].contains(calleeName),
           let propertyResult = driver.helpers.lookupMemberProperty(
               named: calleeName,
               receiverType: sema.types.makeNonNullable(receiverType ?? sema.types.anyType),
               sema: sema
           )
        {
            sema.bindings.bindIdentifier(id, symbol: propertyResult.symbol)
        }

        var mappedElementType: TypeID?
        if let expectation = rangeMemberLambdaExpectation(
            calleeName: calleeName,
            knownNames: knownNames,
            argCount: args.count,
            sema: sema,
            isCharRange: isCharRange,
            isLongRange: isLongRange,
            isUIntRange: isUIntRange,
            isULongRange: isULongRange
        ),
            args.indices.contains(expectation.argumentIndex)
        {
            let lambdaArgExpr = args[expectation.argumentIndex].expr
            if let lambdaExpr = ctx.ast.arena.expr(lambdaArgExpr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(lambdaArgExpr)
            }
            _ = driver.inferExpr(
                lambdaArgExpr,
                ctx: ctx,
                locals: &locals,
                expectedType: expectation.expectedType
            )
            if calleeName == knownNames.mapMember,
               case let .lambdaLiteral(_, bodyExpr, _, _) = ctx.ast.arena.expr(lambdaArgExpr)
            {
                mappedElementType = sema.bindings.exprType(for: bodyExpr)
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

        let resultType = rangeMemberResultType(
            calleeName: calleeName,
            knownNames: knownNames,
            argCount: args.count,
            sema: sema,
            interner: interner,
            receiverType: receiverType,
            isCharRange: isCharRange,
            isLongRange: isLongRange,
            isUIntRange: isUIntRange,
            isULongRange: isULongRange,
            mappedElementType: mappedElementType
        )
        let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

    private func bindSourceOpenEndRangeContainsCall(
        _ id: ExprID,
        receiverID: ExprID,
        args: [CallArgument],
        safeCall: Bool,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        guard args.count == 1 else { return nil }

        let sema = ctx.sema
        let interner = ctx.interner
        guard let receiverType = sema.bindings.exprType(for: receiverID) ?? ctx.implicitReceiverType,
              let receiverElementType = driver.helpers.rangeLikeDeclaredElementType(
                  for: receiverType,
                  sema: sema,
                  interner: interner
              )
        else {
            return nil
        }
        let name = KnownCompilerNames(interner: interner).contains
        let lookupReceiver = sema.types.makeNonNullable(receiverType)
        let candidates = ctx.scope.lookup(name, matching: { candidate in
            guard let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function,
                  sema.symbols.isSourceBackedSymbol(candidate),
                  !ctx.isImportedSymbolShadowedBySource(candidate),
                  ctx.visibilityChecker.isAccessible(
                      symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                  ),
                  !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType,
                  signature.parameterTypes.count == 1,
                  let declaredElement = driver.helpers.rangeLikeDeclaredElementType(
                      for: declaredReceiver, sema: sema, interner: interner
                  ),
                  declaredElement == receiverElementType,
                  driver.helpers.isOpenEndRangeType(declaredReceiver, sema: sema, interner: interner)
            else {
                return false
            }
            return extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: lookupReceiver, declaredReceiver: declaredReceiver, sema: sema
            )
        })
        guard !candidates.isEmpty,
              let range = ctx.ast.arena.exprRange(id) ?? ctx.ast.arena.exprRange(receiverID)
        else { return nil }

        let argumentType = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals)
        let resolved = ctx.resolver.resolveCall(
            candidates: candidates,
            call: CallExpr(
                range: range,
                calleeName: name,
                args: [CallArg.source(args[0], type: argumentType, callRange: range, ast: ctx.ast)]
            ),
            expectedType: nil,
            implicitReceiverType: lookupReceiver,
            ctx: sema
        )
        guard resolved.diagnostic == nil, let chosen = resolved.chosenCallee else { return nil }
        let returnType = bindCallAndResolveReturnType(id, chosen: chosen, resolved: resolved, sema: sema)
        let finalType = safeCall ? sema.types.makeNullable(returnType) : returnType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

    private func tryRangeMembershipFallback(
        calleeName: InternedString,
        knownNames: KnownCompilerNames,
        args: [CallArgument],
        containsParameterType: TypeID? = nil,
        safeCall: Bool,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        switch calleeName {
        case knownNames.contains:
            guard let argument = args.first, args.count == 1 else { return nil }
            let argumentType = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals)
            if let containsParameterType {
                guard !argument.isSpread,
                      argument.label == nil || argument.label == knownNames.value,
                      ctx.sema.types.isSubtype(argumentType, containsParameterType)
                else { return nil }
            }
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
        let containsName = interner.intern("contains")
        let longRangeFQName = [
            interner.intern("kotlin"),
            interner.intern("ranges"),
            interner.intern("LongRange"),
        ]
        let matches: (SymbolID) -> Bool = { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.count == 1,
                  sema.types.makeNonNullable(signature.parameterTypes[0]) == sema.types.longType,
                  let declaredReceiver = signature.receiverType,
                  let receiverSymbol = self.driver.helpers.nominalSymbol(
                      of: sema.types.makeNonNullable(declaredReceiver),
                      types: sema.types
                  ),
                  let receiverInfo = sema.symbols.symbol(receiverSymbol)
            else {
                return false
            }
            return receiverInfo.fqName == longRangeFQName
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

    func contextualizedWideRangeLiteralMember(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID
    ) -> SymbolID? {
        guard request.calleeName == request.knownNames.contains, request.args.count == 1,
              let kind = MemberRuntimeDispatch.rangeReceiverKind(
                  receiverExpr: request.receiverID,
                  receiverType: receiverType,
                  sema: request.sema,
                  interner: request.interner
              )
        else { return nil }
        let argExpr = request.args[0].expr
        switch kind {
        case .longRange where isContextualizableIntegerLiteral(argExpr, ast: request.ast),
             .ulongRange where isContextualizableUnsignedIntegerLiteral(argExpr, ast: request.ast):
            return applicableWideRangeContainsMember(request, receiverType: receiverType, kind: kind)
        default:
            return nil
        }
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
        let containsName = interner.intern("contains")
        let ulongRangeFQName = [
            interner.intern("kotlin"),
            interner.intern("ranges"),
            interner.intern("ULongRange"),
        ]
        let matches: (SymbolID) -> Bool = { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.count == 1,
                  sema.types.makeNonNullable(signature.parameterTypes[0]) == sema.types.ulongType,
                  let declaredReceiver = signature.receiverType,
                  let receiverSymbol = self.driver.helpers.nominalSymbol(
                      of: sema.types.makeNonNullable(declaredReceiver),
                      types: sema.types
                  ),
                  let receiverInfo = sema.symbols.symbol(receiverSymbol)
            else {
                return false
            }
            return receiverInfo.fqName == ulongRangeFQName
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

    func bindSourceRangeHOFCall(
        _ id: ExprID,
        calleeName: InternedString,
        receiverID: ExprID,
        args: [CallArgument],
        safeCall: Bool,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        bindSourceRangeHOFCall(
            id, calleeName: calleeName, receiverID: receiverID, args: args,
            safeCall: safeCall, earlySource: nil, ctx: ctx, locals: &locals
        )
    }

    private func bindSourceRangeHOFCall(
        _ id: ExprID,
        calleeName: InternedString,
        receiverID: ExprID,
        args: [CallArgument],
        safeCall: Bool,
        earlySource: (candidates: [SymbolID], argumentMapping: [Int: Int])?,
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
        if rangeKind == .longRange,
           calleeName == knownNames.contains,
           argumentTypesForSourceLookup?.count == 1,
           argumentTypesForSourceLookup?[0] == sema.types.longType,
           let member = longRangeContainsMemberSymbol(
               receiverType: sourceLookupReceiverType,
               sema: sema,
               interner: interner
           ),
           let signature = sema.symbols.functionSignature(for: member)
        {
            for (index, argument) in args.enumerated() {
                let expectedType = index < signature.parameterTypes.count
                    ? signature.parameterTypes[index]
                    : nil
                _ = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals, expectedType: expectedType)
            }
            let resolved = ResolvedCall(
                chosenCallee: member,
                substitutedTypeArguments: [:],
                parameterMapping: [0: 0],
                diagnostic: nil
            )
            let returnType = bindCallAndResolveReturnType(id, chosen: member, resolved: resolved, sema: sema)
            let finalType = safeCall ? sema.types.makeNullable(returnType) : returnType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
        if rangeKind == .ulongRange,
           calleeName == knownNames.contains,
           argumentTypesForSourceLookup?.count == 1,
           argumentTypesForSourceLookup?[0] == sema.types.ulongType,
           let member = ulongRangeContainsMemberSymbol(
               receiverType: sourceLookupReceiverType,
               sema: sema,
               interner: interner
           ),
           let signature = sema.symbols.functionSignature(for: member)
        {
            for (index, argument) in args.enumerated() {
                let expectedType = index < signature.parameterTypes.count
                    ? signature.parameterTypes[index]
                    : nil
                _ = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals, expectedType: expectedType)
            }
            let resolved = ResolvedCall(
                chosenCallee: member,
                substitutedTypeArguments: [:],
                parameterMapping: [0: 0],
                diagnostic: nil
            )
            let returnType = bindCallAndResolveReturnType(id, chosen: member, resolved: resolved, sema: sema)
            let finalType = safeCall ? sema.types.makeNullable(returnType) : returnType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
        let isLongRangeLiteralArgument = rangeKind == .longRange
            && args.count == 1
            && args.first.map { argument in
                isContextualizableIntegerLiteral(argument.expr, ast: ctx.ast)
            } == true
        let isULongUnsignedLiteralArgument = rangeKind == .ulongRange
            && args.count == 1
            && args.first.map { argument in
                isContextualizableUnsignedIntegerLiteral(argument.expr, ast: ctx.ast)
            } == true
        let scopedRangeUserCandidates: [SymbolID] = if calleeName == knownNames.contains, rangeKind == .intRange {
            collectScopedRangeUserExtensionCandidates(
                named: calleeName,
                receiverType: sourceLookupReceiverType,
                ctx: ctx,
                sema: sema,
                interner: interner
            ).filter {
                isIntRangeCrossTypeContainsCandidate($0, sema: sema)
            }
        } else if calleeName == knownNames.contains, rangeKind == .uintRange {
            collectScopedRangeUserExtensionCandidates(
                named: calleeName,
                receiverType: sourceLookupReceiverType,
                ctx: ctx,
                sema: sema,
                interner: interner
            ).filter {
                isUIntRangeCrossTypeContainsCandidate($0, sema: sema)
            }
        } else if calleeName == knownNames.contains,
                  rangeKind == .longRange,
                  !isLongRangeLiteralArgument
        {
            collectScopedRangeUserExtensionCandidates(
                named: calleeName,
                receiverType: sourceLookupReceiverType,
                ctx: ctx,
                sema: sema,
                interner: interner
            ).filter { candidate in
                guard args.count == 1,
                      argumentTypesForSourceLookup?.count == 1,
                      let signature = sema.symbols.functionSignature(for: candidate),
                      signature.parameterTypes.count == 1,
                      signature.parameterTypes[0] == argumentTypesForSourceLookup?[0],
                      isLongRangeCrossTypeContains(argumentTypesForSourceLookup, sema: sema)
                else {
                    return false
                }
                guard let label = args[0].label else { return true }
                guard signature.valueParameterSymbols.count == 1,
                      let parameter = sema.symbols.symbol(signature.valueParameterSymbols[0])
                else {
                    return false
                }
                return parameter.name == label
            }
        } else if calleeName == knownNames.contains,
                  rangeKind == .ulongRange,
                  !isULongUnsignedLiteralArgument
        {
            collectScopedRangeUserExtensionCandidates(
                named: calleeName,
                receiverType: sourceLookupReceiverType,
                ctx: ctx,
                sema: sema,
                interner: interner
            ).filter { candidate in
                guard args.count == 1,
                      argumentTypesForSourceLookup?.count == 1,
                      let signature = sema.symbols.functionSignature(for: candidate),
                      signature.parameterTypes.count == 1,
                      signature.parameterTypes[0] == argumentTypesForSourceLookup?[0],
                      [sema.types.ubyteType, sema.types.uintType, sema.types.ushortType]
                          .contains(signature.parameterTypes[0])
                else {
                    return false
                }
                guard let label = args[0].label else { return true }
                guard signature.valueParameterSymbols.count == 1,
                      let parameter = sema.symbols.symbol(signature.valueParameterSymbols[0])
                else {
                    return false
                }
                return parameter.name == label
            }
        } else {
            []
        }
        if ((rangeKind == .longRange && !isLongRangeLiteralArgument)
                || (rangeKind == .ulongRange && !isULongUnsignedLiteralArgument)),
           let argumentTypesForSourceLookup,
           !scopedRangeUserCandidates.isEmpty
        {
            guard let callRange = ctx.ast.arena.exprRange(id) ?? ctx.ast.arena.exprRange(receiverID) else {
                return nil
            }
            let callArgs = zip(args, argumentTypesForSourceLookup).map { argument, type in
                CallArg.source(argument, type: type, callRange: callRange, ast: ctx.ast)
            }
            let resolved = ctx.resolver.resolveCall(
                candidates: scopedRangeUserCandidates,
                call: CallExpr(
                    range: callRange,
                    calleeName: calleeName,
                    args: callArgs,
                    isOperatorCall: true
                ),
                expectedType: nil,
                implicitReceiverType: sourceLookupReceiverType,
                ctx: ctx.sema
            )
            guard let chosen = resolved.chosenCallee,
                  let signature = sema.symbols.functionSignature(for: chosen)
            else {
                return nil
            }
            for (index, argument) in args.enumerated() {
                let parameterIndex = resolved.parameterMapping[index] ?? index
                let expectedType = parameterIndex < signature.parameterTypes.count
                    ? signature.parameterTypes[parameterIndex]
                    : nil
                _ = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals, expectedType: expectedType)
            }
            let returnType = bindCallAndResolveReturnType(
                id,
                chosen: chosen,
                resolved: resolved,
                sema: sema
            )
            let finalType = safeCall ? sema.types.makeNullable(returnType) : returnType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        }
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
        if args.isEmpty, ctx.ast.arena.isExplicitCall(id) {
            // No argument needs a provisional declaration. Use the eligible
            // member tier first, otherwise the nearest visible lexical tier.
            let declared = sourceRangeHOFCandidates(
                calleeName: calleeName, rangeKind: rangeKind, argCount: 0,
                ctx: ctx, sema: sema, interner: interner
            )
            let visible = Set(ctx.filterByVisibility(declared).0)
            let nominal = driver.helpers.collectMemberFunctionCandidates(
                named: calleeName, receiverType: sourceLookupReceiverType, sema: sema, interner: interner
            ).filter(visible.contains)
            if !nominal.isEmpty {
                candidates = nominal
            } else {
                let scoped = ctx.scope.lookup(calleeName, matching: visible.contains)
                candidates = scoped.isEmpty ? declared.filter(visible.contains) : scoped
            }
        } else if let earlySource {
            candidates = earlySource.candidates
        } else {
            guard let source = sourceRangeHOFSymbol(
                calleeName: calleeName, rangeKind: rangeKind, argCount: args.count,
                argumentTypes: argumentTypesForSourceLookup, argumentLabels: argumentLabelsForSourceLookup,
                preferredCandidates: Set(scopedRangeUserCandidates),
                ctx: ctx, sema: sema, interner: interner
            ) else { return nil }
            candidates = [source]
        }
        guard !candidates.isEmpty else { return nil }
        if !args.isEmpty {
            guard let source = candidates.first,
                  let signature = sema.symbols.functionSignature(for: source),
                  let parameterMapping = earlySource?.argumentMapping ?? parameterMappingForCallArguments(
                      args, in: signature, callRange: callRange, ctx: ctx
                  )
            else { return nil }

            // Resolve non-lambda inputs first so a reordered named accumulator
            // supplies the same contextual type as a positional one.
            var nonLambdaArgumentTypes: [Int: TypeID] = [:]
            var callbackIndices: [Int] = []
            for (index, argument) in args.enumerated() {
                if ctx.ast.arena.expr(argument.expr)?.isLambdaOrCallableRef == true {
                    callbackIndices.append(index)
                    continue
                }
                let expected = parameterMapping[index].flatMap { parameterIndex in
                    contextualCallArgumentType(argument, parameterIndex: parameterIndex, in: signature, ctx: ctx)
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
            call: CallExpr(range: callRange, calleeName: calleeName, args: callArgs),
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

    func isIntRangeCrossTypeContainsCandidate(_ candidate: SymbolID, sema: SemaModule) -> Bool {
        guard let signature = sema.symbols.functionSignature(for: candidate),
              signature.parameterTypes.count == 1
        else {
            return false
        }
        return [sema.types.byteType, sema.types.longType, sema.types.shortType]
            .contains(signature.parameterTypes[0])
    }


    func isUIntRangeCrossTypeContainsCandidate(_ candidate: SymbolID, sema: SemaModule) -> Bool {
        guard let signature = sema.symbols.functionSignature(for: candidate),
              signature.parameterTypes.count == 1
        else {
            return false
        }
        return [sema.types.ubyteType, sema.types.ulongType, sema.types.ushortType]
            .contains(signature.parameterTypes[0])
    }

    func sourceRangeHOFSymbol(
        calleeName: InternedString,
        rangeKind: MemberDispatchReceiverKind,
        argCount: Int,
        argumentTypes: [TypeID]? = nil,
        argumentLabels: [InternedString?]? = nil,
        preferredCandidates: Set<SymbolID> = [],
        ctx: TypeInferenceContext,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID? {
        let candidates = sourceRangeHOFCandidates(
            calleeName: calleeName, rangeKind: rangeKind, argCount: argCount,
            argumentTypes: argumentTypes, argumentLabels: argumentLabels,
            ctx: ctx, sema: sema, interner: interner
        )
        if let preferred = candidates.first(where: { preferredCandidates.contains($0) }) {
            return preferred
        }
        return candidates.first {
            sema.symbols.externalLinkName(for: $0)?.isEmpty == false
        } ?? candidates.first
    }

    private func sourceRangeHOFCandidates(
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
        isCharRange: Bool,
        isLongRange: Bool,
        isUIntRange: Bool,
        isULongRange: Bool
    ) -> TypeID {
        if isCharRange {
            return sema.types.charType
        }
        if isLongRange {
            return sema.types.longType
        }
        if isUIntRange {
            return sema.types.uintType
        }
        if isULongRange {
            return sema.types.ulongType
        }
        return sema.types.intType
    }

    private func rangeMemberResultType(
        calleeName: InternedString,
        knownNames: KnownCompilerNames,
        argCount: Int,
        sema: SemaModule,
        interner: StringInterner,
        receiverType: TypeID? = nil,
        isCharRange: Bool = false,
        isLongRange: Bool = false,
        isUIntRange: Bool = false,
        isULongRange: Bool = false,
        mappedElementType: TypeID? = nil
    ) -> TypeID {
        let elementType = rangeMemberElementType(
            sema: sema,
            isCharRange: isCharRange,
            isLongRange: isLongRange,
            isUIntRange: isUIntRange,
            isULongRange: isULongRange
        )
        switch calleeName {
        case knownNames.first, knownNames.last, knownNames.start, knownNames.end,
             knownNames.endInclusive, knownNames.endExclusive:
            return elementType
        case knownNames.firstOrNull, knownNames.lastOrNull,
             knownNames.find, knownNames.findLast:
            return sema.types.makeNullable(elementType)
        case knownNames.count:
            return sema.types.intType
        case knownNames.sum:
            return elementType
        case knownNames.anyMember, knownNames.allMember, knownNames.noneMember:
            return sema.types.booleanType
        case knownNames.forEach:
            return sema.types.unitType
        case knownNames.toList:
            return rangeMemberListType(elementType: elementType, sema: sema, interner: interner)
        case knownNames.filter, knownNames.filterIndexed, knownNames.filterNot:
            return rangeMemberListType(elementType: elementType, sema: sema, interner: interner)
        case knownNames.mapMember:
            return rangeMemberListType(elementType: mappedElementType ?? sema.types.anyType, sema: sema, interner: interner)
        case knownNames.mapIndexed, knownNames.mapNotNull:
            return rangeMemberListType(elementType: sema.types.anyType, sema: sema, interner: interner)
        case knownNames.reduce, knownNames.reduceIndexed:
            return elementType
        case knownNames.fold, knownNames.foldIndexed:
            return sema.types.anyType
        case knownNames.chunked, knownNames.windowed:
            return rangeMemberListType(
                elementType: rangeMemberListType(elementType: elementType, sema: sema, interner: interner),
                sema: sema,
                interner: interner
            )
        case knownNames.take, knownNames.drop, knownNames.sorted:
            return rangeMemberListType(elementType: elementType, sema: sema, interner: interner)
        case knownNames.reversed:
            return rangeMemberRangeType(
                receiverType: receiverType,
                elementType: elementType,
                sema: sema,
                interner: interner,
                isLongRange: isLongRange,
                isUIntRange: isUIntRange,
                isULongRange: isULongRange,
                returnsProgression: true
            )
        case knownNames.step:
            return sema.types.intType
        default:
            return sema.types.anyType
        }
    }

    private func rangeMemberListType(
        elementType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        let listFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("List"),
        ]
        guard let listSymbol = sema.symbols.lookupNominal(fqName: listFQName) else {
            return sema.types.anyType
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: listSymbol,
            args: [.out(elementType)],
            nullability: .nonNull
        )))
    }

    private func rangeMemberRangeType(
        receiverType: TypeID?,
        elementType: TypeID,
        sema: SemaModule,
        interner: StringInterner,
        isLongRange: Bool,
        isUIntRange: Bool,
        isULongRange: Bool,
        returnsProgression: Bool = false
    ) -> TypeID {
        if returnsProgression {
            let progressionName: String
            if isLongRange {
                progressionName = "LongProgression"
            } else if isUIntRange {
                progressionName = "UIntProgression"
            } else if isULongRange {
                progressionName = "ULongProgression"
            } else if elementType == sema.types.charType {
                progressionName = "CharProgression"
            } else {
                progressionName = "IntProgression"
            }
            let progressionFQName: [InternedString] = [
                interner.intern("kotlin"),
                interner.intern("ranges"),
                interner.intern(progressionName),
            ]
            if let progressionSymbol = sema.symbols.lookup(fqName: progressionFQName) {
                return sema.types.make(.classType(ClassType(
                    classSymbol: progressionSymbol,
                    args: [],
                    nullability: .nonNull
                )))
            }
        }

        if let receiverType,
           case .classType = sema.types.kind(of: sema.types.makeNonNullable(receiverType))
        {
            return sema.types.makeNonNullable(receiverType)
        }

        if isULongRange {
            return sema.types.ulongType
        }
        if isUIntRange {
            return sema.types.uintType
        }
        if isLongRange {
            return sema.types.longType
        }
        if elementType == sema.types.charType {
            return sema.types.intType
        }

        guard let intRangeSymbol = sema.symbols.lookupByShortName(interner.intern("IntRange")).first else {
            return sema.types.intType
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: intRangeSymbol,
            args: [],
            nullability: .nonNull
        )))
    }

    private func rangeMemberLambdaExpectation(
        calleeName: InternedString,
        knownNames: KnownCompilerNames,
        argCount: Int,
        sema: SemaModule,
        isCharRange: Bool = false,
        isLongRange: Bool = false,
        isUIntRange: Bool = false,
        isULongRange: Bool = false
    ) -> (argumentIndex: Int, expectedType: TypeID)? {
        let elementType = rangeMemberElementType(
            sema: sema,
            isCharRange: isCharRange,
            isLongRange: isLongRange,
            isUIntRange: isUIntRange,
            isULongRange: isULongRange
        )
        let expectation: (Int, [TypeID], TypeID)?
        switch calleeName {
        case knownNames.forEach:
            guard argCount == 1 else { return nil }
            expectation = (0, [elementType], sema.types.unitType)
        case knownNames.mapMember:
            guard argCount == 1 else { return nil }
            expectation = (0, [elementType], sema.types.anyType)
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
            expectation = (0, [sema.types.intType, elementType], sema.types.anyType)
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
        let parameterType = receiverKind.isLongRangeLike ? sema.types.longType : sema.types.intType
        let argumentType = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals)
        guard sema.types.isSubtype(argumentType, parameterType)
                || integerLiteralFitsParameter(argument.expr, parameterType: parameterType, ctx: ctx)
        else { return nil }

        let result = rangeMemberRangeType(
            receiverType: receiverType, elementType: elementType,
            sema: sema, interner: ctx.interner, isLongRange: receiverKind.isLongRangeLike,
            isUIntRange: false, isULongRange: false, returnsProgression: true
        )
        sema.bindings.markRangeExpr(id)
        if receiverKind.isCharRangeLike { sema.bindings.markCharRangeExpr(id) }
        let type = safeCall ? sema.types.makeNullable(result) : result
        sema.bindings.bindExprType(id, type: type)
        return type
    }
}
