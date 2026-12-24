import Foundation

// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func floatingPointRangeArgumentType(
        _ exprID: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let knownNames = KnownCompilerNames(interner: interner)
        let rangeFQName = sema.bindings.isOpenFloatingPointRangeExpr(exprID)
            ? knownNames.kotlinRangesPackage + [interner.intern("OpenEndRange")]
            : knownNames.kotlinRangesClosedFloatingPointRangeFQName
        guard sema.bindings.isFloatingPointRangeExpr(exprID),
              let rangeSymbol = sema.symbols.lookup(
                  fqName: rangeFQName
              )
        else {
            return nil
        }
        if let inferredType = sema.bindings.exprType(for: exprID),
           driver.helpers.isRangeLikeType(inferredType, sema: sema, interner: interner)
        {
            return inferredType
        }
        let elementType: TypeID = if let elementType = sema.bindings.floatingPointRangeElementType(forExpr: exprID) {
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
        let typeID: InternedString
        switch rangeKind {
        case .intRange:
            typeID = knownNames.intRange
        case .longRange:
            typeID = knownNames.longRange
        case .charRange:
            typeID = knownNames.charRange
        case .uintRange:
            typeID = knownNames.uintRange
        case .ulongRange:
            typeID = knownNames.ulongRange
        case .intProgression:
            typeID = knownNames.intProgression
        case .longProgression:
            typeID = knownNames.longProgression
        case .charProgression:
            typeID = knownNames.charProgression
        case .uintProgression:
            typeID = knownNames.uintProgression
        case .ulongProgression:
            typeID = knownNames.ulongProgression
        case .iterable, .list, .set, .collection, .map, .sequence, .string, .charSequence:
            return nil
        }

        guard let symbol = sema.symbols.lookup(
            fqName: knownNames.kotlinRangesPackage + [typeID]
        ) else {
            return nil
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: symbol,
            args: [],
            nullability: .nonNull
        )))
    }

    func sourceLevelRangeMemberReceiverKind(
        receiverExpr: ExprID,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner,
        allowSyntacticRangeExpression: Bool = false
    ) -> MemberDispatchReceiverKind? {
        leanRangeSourceMemberResolution(
            receiverExpr: receiverExpr,
            receiverType: receiverType,
            sema: sema,
            interner: interner,
            allowSyntacticRangeExpression: allowSyntacticRangeExpression
        ).receiverKind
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
        switch resolution.receiverKind {
        case .intProgression, .longProgression, .charProgression, .uintProgression, .ulongProgression:
            break
        default:
            return nil
        }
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
        return ctx.cachedScopeLookup(calleeName).filter { candidate in
            guard let symbol = ctx.cachedSymbol(candidate),
                  symbol.kind == .function,
                  sema.symbols.isSourceBackedSymbol(candidate),
                  let parentID = sema.symbols.parentSymbol(for: candidate),
                  let parent = sema.symbols.symbol(parentID),
                  parent.fqName != rangesPackageFQName,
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

}
// swiftlint:enable cyclomatic_complexity file_length function_body_length
