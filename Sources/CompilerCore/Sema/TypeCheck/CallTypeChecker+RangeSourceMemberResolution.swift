import Foundation

// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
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

    func floatingPointRangeArgumentType(
        _ exprID: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner,
        factoryElementType: TypeID? = nil
    ) -> TypeID? {
        let knownNames = KnownCompilerNames(interner: interner)
        let rangeFQName = sema.bindings.isOpenFloatingPointRangeExpr(exprID)
            ? knownNames.kotlinRangesOpenEndRangeFQName
            : knownNames.kotlinRangesClosedFloatingPointRangeFQName
        guard sema.bindings.isFloatingPointRangeExpr(exprID),
              let rangeSymbol = sema.symbols.lookupNominal(fqName: rangeFQName),
              sema.symbols.symbol(rangeSymbol)?.kind == .interface
        else {
            return nil
        }
        if factoryElementType != nil {
            // Factory typing requires a declaration, not a runtime stub, and
            // must not reuse an earlier contextual type for this expression.
            guard sema.symbols.isSourceBackedSymbol(rangeSymbol),
                  sema.types.nominalTypeParameterSymbols(for: rangeSymbol).count == 1
            else { return nil }
        } else if let inferredType = sema.bindings.exprType(for: exprID),
                  driver.helpers.isRangeLikeType(inferredType, sema: sema, interner: interner)
        {
            return inferredType
        }
        let elementType: TypeID = if let factoryElementType {
            factoryElementType
        } else if let elementType = sema.bindings.floatingPointRangeElementType(forExpr: exprID) {
            elementType
        } else if case let .binary(_, lhs, rhs, _) = ast.arena.expr(exprID),
                  sema.bindings.exprType(for: lhs) == sema.types.floatType
                      || sema.bindings.exprType(for: rhs) == sema.types.floatType
        {
            sema.types.floatType
        } else {
            sema.types.doubleType
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: rangeSymbol,
            args: [.invariant(elementType)],
            nullability: .nonNull
        )))
    }

    func declaredRangeSourceLookup(
        named calleeName: InternedString,
        receiverExpr: ExprID,
        receiverType: TypeID,
        rangesPackage: [InternedString],
        ctx: TypeInferenceContext
    ) -> (receiverType: TypeID, candidates: [SymbolID])? {
        let sema = ctx.sema
        let interner = ctx.interner
        guard sema.symbols.lookup(fqName: rangesPackage + [calleeName]) != nil,
              let lookupType = sourceLevelRangeMemberLookupType(
                  receiverExpr: receiverExpr, receiverType: receiverType, sema: sema, interner: interner
              )
        else { return nil }

        let candidates = collectRangeSourceExtensionCandidates(
            named: calleeName, receiverType: lookupType, sema: sema, interner: interner
        )
        guard hasVisibleRangeSourceDeclaration(in: candidates, ctx: ctx) else { return nil }
        return (lookupType, candidates)
    }

    func hasVisibleRangeSourceDeclaration(in candidates: [SymbolID], ctx: TypeInferenceContext) -> Bool {
        let (visible, _) = ctx.filterByVisibility(candidates)
        return visible.contains { candidate in
            ctx.sema.symbols.isSourceBackedSymbol(candidate)
                && !ctx.sema.symbols.isSyntheticStubSymbol(candidate)
                && !ctx.isImportedSymbolShadowedBySource(candidate)
                && !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: ctx.sema.symbols)
        }
    }

    func sourceLevelRangeMemberLookupType(
        receiverExpr: ExprID,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner,
        allowSyntacticRangeExpression: Bool = false
    ) -> TypeID? {
        let resolution = leanRangeSourceMemberResolution(
            receiverExpr: receiverExpr,
            receiverType: receiverType,
            sema: sema,
            interner: interner,
            allowSyntacticRangeExpression: allowSyntacticRangeExpression
        )
        return sourceLevelRangeMemberLookupType(resolution, sema: sema, interner: interner)
    }

    private func sourceLevelRangeMemberLookupType(
        _ resolution: LeanRangeSourceMemberResolution,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        guard let rangeKind = resolution.lookupTypeKind else { return nil }

        let knownNames = KnownCompilerNames(interner: interner)
        guard let name = rangeClassName(rangeKind, knownNames: knownNames) else { return nil }
        return canonicalRangeClassType(named: name, knownNames: knownNames, sema: sema)
    }

    private func rangeClassName(
        _ kind: MemberDispatchReceiverKind,
        knownNames: KnownCompilerNames
    ) -> InternedString? {
        switch kind {
        case .intRange: return knownNames.intRange
        case .longRange: return knownNames.longRange
        case .charRange: return knownNames.charRange
        case .uintRange: return knownNames.uintRange
        case .ulongRange: return knownNames.ulongRange
        case .intProgression: return knownNames.intProgression
        case .longProgression: return knownNames.longProgression
        case .charProgression: return knownNames.charProgression
        case .uintProgression: return knownNames.uintProgression
        case .ulongProgression: return knownNames.ulongProgression
        case .iterable, .list, .set, .collection, .map, .sequence, .string, .charSequence:
            return nil
        }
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
        let knownNames = KnownCompilerNames(interner: interner)
        guard let name = rangeClassName(rangeKind, knownNames: knownNames) else { return [] }
        let rangesPackage = knownNames.kotlinRangesPackage
        let expectedReceiverFQ = rangesPackage + [name]
        let scopedCandidates = Set(ctx.scope.lookupMergingChain(calleeName))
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
                guard argumentTypes == signature.parameterTypes else {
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

    private func leanRangeSourceMemberResolution(
        receiverExpr: ExprID,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner,
        allowSyntacticRangeExpression: Bool
    ) -> LeanRangeSourceMemberResolution {
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        var hasClassType = false
        var nominalKind: MemberDispatchReceiverKind?
        if let (_, symbol) = resolveClassTypeSymbol(nonNullReceiverType, sema: sema) {
            hasClassType = true
            nominalKind = MemberRuntimeDispatch.rangeReceiverKind(forClassSymbol: symbol, interner: interner)
        }
        let primitiveType: LeanRangeSourceMemberResolutionPlanner.PrimitiveType
        if nonNullReceiverType == sema.types.intType {
            primitiveType = .int
        } else if nonNullReceiverType == sema.types.longType {
            primitiveType = .long
        } else if nonNullReceiverType == sema.types.uintType {
            primitiveType = .uint
        } else if nonNullReceiverType == sema.types.ulongType {
            primitiveType = .ulong
        } else {
            primitiveType = .none
        }
        let isDownTo: Bool = {
            guard case let .binary(op, _, _, _) = driver.ast.arena.expr(receiverExpr), op == .downTo else {
                return false
            }
            return true
        }()
        return LeanRangeSourceMemberResolutionPlanner.resolve(
            hasClassType: hasClassType,
            nominalKind: nominalKind,
            isRangeExpr: sema.bindings.isRangeExpr(receiverExpr),
            allowSyntacticRangeExpression: allowSyntacticRangeExpression,
            isFloatingPointRangeExpr: sema.bindings.isFloatingPointRangeExpr(receiverExpr),
            isCharRangeExpr: sema.bindings.isCharRangeExpr(receiverExpr),
            isULongRangeExpr: sema.bindings.isULongRangeExpr(receiverExpr),
            isUIntRangeExpr: sema.bindings.isUIntRangeExpr(receiverExpr),
            primitiveType: primitiveType,
            isDownTo: isDownTo
        )
    }

    /// A no-argument extrema call on a concrete progression belongs to its
    /// Kotlin extension, not the earlier collection HOF shortcut. Keep
    /// property access, inherited concrete ranges and predicate overloads
    /// on their usual routes.
    func progressionExtremumSourceLookupType(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID
    ) -> TypeID? {
        guard request.args.isEmpty,
              request.ast.arena.isExplicitCall(request.id),
              request.knownNames.progressionFirstLastMemberNames.contains(request.calleeName)
        else { return nil }

        let resolution = leanRangeSourceMemberResolution(
            receiverExpr: request.receiverID,
            receiverType: receiverType,
            sema: request.sema,
            interner: request.interner,
            allowSyntacticRangeExpression: false
        )
        guard resolution.receiverKind?.isProgression == true else { return nil }
        guard let lookupType = sourceLevelRangeMemberLookupType(
            resolution, sema: request.sema, interner: request.interner
        ) else { return nil }

        let candidates = collectRangeSourceExtensionCandidates(
            named: request.calleeName,
            receiverType: lookupType,
            sema: request.sema,
            interner: request.interner
        )
        return candidates.contains { candidate in
            guard isBundledRangePackageExtension(candidate, sema: request.sema),
                  let signature = request.sema.symbols.functionSignature(for: candidate)
            else { return false }
            return signature.receiverType == lookupType && signature.parameterTypes.isEmpty
        } ? lookupType : nil
    }

    func collectRangeSourceExtensionCandidates(
        named calleeName: InternedString,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        let knownNames = KnownCompilerNames(interner: interner)
        let rangesFQName = knownNames.kotlinRangesPackage
        guard let rangesPackageSymbol = sema.symbols.lookup(fqName: rangesFQName) else {
            return []
        }
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)
        return sema.symbols.lookupAll(fqName: rangesFQName + [calleeName])
            .filter { candidate in
                guard let symbol = sema.symbols.symbol(candidate),
                      symbol.kind == .function,
                      (!symbol.flags.contains(.synthetic) || sema.symbols.isSourceBackedSymbol(candidate)),
                      (sema.symbols.parentSymbol(for: candidate) == rangesPackageSymbol
                          || isBundledRangePackageExtension(candidate, sema: sema)),
                      let signature = sema.symbols.functionSignature(for: candidate),
                      let declaredReceiver = signature.receiverType
                else {
                    return false
                }
                return extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: nonNullReceiver,
                    declaredReceiver: declaredReceiver,
                    sema: sema
                )
            }
            .sorted { $0.rawValue < $1.rawValue }
    }

    // Header collection and library import can attach a top-level extension
    // to its receiver. Its declaration still has the exact kotlin.ranges FQN
    // looked up above, independent of the semantic parent link.
    func isBundledRangePackageExtension(_ candidate: SymbolID, sema: SemaModule) -> Bool {
        if sema.symbols.isImportedStdlibSymbol(candidate) {
            return !sema.symbols.isSyntheticStubSymbol(candidate)
        }
        guard let file = sema.symbols.sourceFileID(for: candidate)
            ?? sema.symbols.symbol(candidate)?.declSite?.start.file
        else {
            return false
        }
        return driver.sourceManager?.origin(of: file)?.isBundledStdlib == true
    }

    func collectScopedRangeUserExtensionCandidates(
        named calleeName: InternedString,
        receiverType: TypeID,
        ctx: TypeInferenceContext,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        let knownNames = KnownCompilerNames(interner: interner)
        let rangesPackageFQName = knownNames.kotlinRangesPackage
        let nonNullReceiver = sema.types.makeNonNullable(receiverType)
        // Archive import can parent a package extension to its receiver.
        // Use the declaration FQN to exclude the default-import tier.
        return ctx.cachedScopeLookup(calleeName).filter { candidate in
            guard let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function,
                  sema.symbols.isSourceBackedSymbol(candidate),
                  symbol.fqName != rangesPackageFQName + [calleeName],
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType
            else {
                return false
            }
            return extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: nonNullReceiver,
                declaredReceiver: declaredReceiver,
                sema: sema
            )
        }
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
// swiftlint:enable cyclomatic_complexity file_length function_body_length
