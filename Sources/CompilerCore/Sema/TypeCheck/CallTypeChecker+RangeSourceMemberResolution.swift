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

    func isBundledRangeSourceMember(
        _ calleeName: InternedString,
        interner: StringInterner
    ) -> Bool {
        let knownNames = KnownCompilerNames(interner: interner)
        return knownNames.bundledRangeSourceMemberNames.contains(calleeName)
    }

    func sourceLevelRangeMemberLookupType(
        receiverExpr: ExprID,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner,
        allowSyntacticRangeExpression: Bool = false
    ) -> TypeID? {
        guard let rangeKind = leanRangeSourceMemberResolution(
            receiverExpr: receiverExpr,
            receiverType: receiverType,
            sema: sema,
            interner: interner,
            allowSyntacticRangeExpression: allowSyntacticRangeExpression
        ).lookupTypeKind else {
            return nil
        }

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
        let isUIntRangeReceiver: Bool = {
            guard let (_, symbol) = resolveClassTypeSymbol(nonNullReceiver, sema: sema) else {
                return false
            }
            return symbol.name == knownNames.uintRange || symbol.name == knownNames.uintProgression
        }()
        let isUIntRangeMigrationMember = isUIntRangeReceiver
            && knownNames.rangeMigrationMemberNames.contains(calleeName)
        let isULongRangeReceiver: Bool = {
            guard let (_, symbol) = resolveClassTypeSymbol(nonNullReceiver, sema: sema) else {
                return false
            }
            return symbol.name == knownNames.ulongRange || symbol.name == knownNames.ulongProgression
        }()
        let isULongRangeMigrationMember = isULongRangeReceiver
            && knownNames.rangeMigrationMemberNames.contains(calleeName)
        let isULongProgressionReceiver: Bool = {
            guard let (_, symbol) = resolveClassTypeSymbol(nonNullReceiver, sema: sema) else {
                return false
            }
            return symbol.name == knownNames.ulongProgression
        }()
        let isULongProgressionFirstLastMember = isULongProgressionReceiver
            && knownNames.progressionFirstLastMemberNames.contains(calleeName)
        return sema.symbols.lookupAll(fqName: rangesFQName + [calleeName])
            .filter { candidate in
                guard let symbol = sema.symbols.symbol(candidate),
                      symbol.kind == .function,
                      (!symbol.flags.contains(.synthetic) || sema.symbols.isSourceBackedSymbol(candidate)),
                      (sema.symbols.parentSymbol(for: candidate) == rangesPackageSymbol
                          || ((isUIntRangeMigrationMember || isULongProgressionFirstLastMember || isULongRangeMigrationMember)
                              && sema.symbols.isSourceBackedSymbol(candidate))),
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
