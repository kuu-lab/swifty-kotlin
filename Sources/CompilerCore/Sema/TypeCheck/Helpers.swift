/// A retained scalar range may refer to a canonical class, but never a
/// similarly named package declaration or factory-only overload set.
func canonicalRangeClassType(
    named name: InternedString,
    knownNames: KnownCompilerNames,
    sema: SemaModule
) -> TypeID? {
    guard let symbol = sema.symbols.lookupNominal(fqName: knownNames.kotlinRangesPackage + [name]),
          sema.symbols.symbol(symbol)?.kind == .class
    else { return nil }
    return sema.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
}

func primitiveRangeType(
    named name: InternedString, knownNames: KnownCompilerNames, sema: SemaModule
) -> TypeID {
    if let declared = canonicalRangeClassType(named: name, knownNames: knownNames, sema: sema) {
        return declared
    }
    let symbol = sema.symbols.rangeCarrierSymbol(named: name, knownNames: knownNames, types: sema.types)
    return sema.types.make(.classType(ClassType(classSymbol: symbol)))
}

func isRangeCarrierType(_ type: TypeID, sema: SemaModule) -> Bool {
    guard case let .classType(classType) = sema.types.kind(of: type) else { return false }
    return sema.symbols.isRangeCarrier(classType.classSymbol)
}

func primitiveProgressionType(
    for kind: MemberDispatchReceiverKind, knownNames: KnownCompilerNames, sema: SemaModule
) -> TypeID {
    let name: InternedString
    if kind.isLongRangeLike {
        name = knownNames.longProgression
    } else if kind.isUIntRangeLike {
        name = knownNames.uintProgression
    } else if kind.isULongRangeLike {
        name = knownNames.ulongProgression
    } else if kind.isCharRangeLike {
        name = knownNames.charProgression
    } else {
        name = knownNames.intProgression
    }
    return primitiveRangeType(named: name, knownNames: knownNames, sema: sema)
}

func nominalRangeElementType(
    for rangeType: TypeID,
    sema: SemaModule,
    interner: StringInterner
) -> TypeID? {
    guard let kind = MemberRuntimeDispatch.rangeReceiverKind(
        for: rangeType, sema: sema, interner: interner
    ) else {
        return nil
    }
    switch kind {
    case .intRange, .intProgression:
        return sema.types.intType
    case .longRange, .longProgression:
        return sema.types.longType
    case .uintRange, .uintProgression:
        return sema.types.uintType
    case .ulongRange, .ulongProgression:
        return sema.types.ulongType
    case .charRange, .charProgression:
        return sema.types.charType
    default:
        return nil
    }
}

struct TypeCheckHelpers {
    func retypeClassNameAsCompanionValue(
        _ exprID: ExprID,
        currentType: TypeID,
        ast: ASTModule,
        sema: SemaModule
    ) -> TypeID? {
        guard case .nameRef = ast.arena.expr(exprID),
              let boundSymbol = sema.bindings.identifierSymbols[exprID],
              let boundInfo = sema.symbols.symbol(boundSymbol),
              boundInfo.kind == .class || boundInfo.kind == .interface || boundInfo.kind == .enumClass,
              let companionSymbol = sema.symbols.companionObjectSymbol(for: boundSymbol),
              case let .classType(currentClass) = sema.types.kind(of: currentType),
              currentClass.classSymbol == boundSymbol
        else {
            return nil
        }
        let companionType = sema.symbols.propertyType(for: companionSymbol)
            ?? sema.types.make(.classType(ClassType(classSymbol: companionSymbol, args: [], nullability: .nonNull)))
        sema.bindings.bindExprType(exprID, type: companionType)
        return companionType
    }

    func classNameReceiverNominalSymbol(
        forReceiverExpr receiver: ExprID,
        ctx: TypeInferenceContext
    ) -> SymbolID? {
        let sema = ctx.sema
        func nominalSymbol(for symbolID: SymbolID) -> SymbolID? {
            guard let symbol = sema.symbols.symbol(symbolID) else { return nil }
            switch symbol.kind {
            case .class, .interface, .enumClass, .annotationClass:
                return symbolID
            case .typeAlias:
                let aliasParams = sema.symbols.typeAliasTypeParameters(for: symbolID)
                let expanded = expandTypeAlias(
                    symbolID,
                    typeArgs: [],
                    sema: sema,
                    visited: [],
                    depth: 0
                )
                guard aliasParams.isEmpty,
                      let expanded
                else {
                    return nil
                }
                let targetID: SymbolID
                switch sema.types.kind(of: expanded) {
                case let .classType(aliasTarget):
                    targetID = sema.symbols.actualSymbol(for: aliasTarget.classSymbol)
                        ?? aliasTarget.classSymbol
                case .stringStruct:
                    guard let stringClassSymbol = sema.types.stringClassSymbol else { return nil }
                    targetID = stringClassSymbol
                default:
                    return nil
                }
                guard let target = sema.symbols.symbol(targetID) else { return nil }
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
        let receiverIsQualifiedThisOrSuper: Bool = switch ctx.ast.arena.expr(receiver) {
        case .thisRef, .superRef: true
        default: false
        }
        if !receiverIsQualifiedThisOrSuper,
           let boundSymbol = sema.bindings.identifierSymbol(for: receiver)
        {
            return nominalSymbol(for: boundSymbol)
        }
        if case let .nameRef(receiverName, _) = ctx.ast.arena.expr(receiver) {
            return ctx.cachedScopeLookup(receiverName).first { candidate in
                nominalSymbol(for: candidate) != nil
            }.flatMap(nominalSymbol)
        }
        return nil
    }

    func retypeBranchClassObjectValue(
        _ exprID: ExprID,
        currentType: TypeID,
        ast: ASTModule,
        sema: SemaModule
    ) -> TypeID? {
        var candidate = exprID
        while case let .blockExpr(_, trailingExpr, _) = ast.arena.expr(candidate),
              let trailingExpr
        {
            candidate = trailingExpr
        }
        return retypeClassNameAsCompanionValue(
            candidate, currentType: currentType, ast: ast, sema: sema
        )
    }

    let optInResolutionCache = OptInResolutionCache()

    private func syntheticCoroutineNominalType(
        packageName: [InternedString],
        shortName: String,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let shortNameID = interner.intern(shortName)
        let candidates = sema.symbols.lookupAll(fqName: packageName + [shortNameID])
            .filter { symbolID in
                guard let symbol = sema.symbols.symbol(symbolID) else {
                    return false
                }
                switch symbol.kind {
                case .class, .interface, .object:
                    return true
                default:
                    return false
                }
            }
        guard let symbolID = candidates.min(by: { $0.rawValue < $1.rawValue }) else {
            return nil
        }
        // Source-backed Deferred is generic (`Deferred<out T>`). An empty
        // ClassType.args list is an arity mismatch and breaks `.await()`
        // member matching after KSP-1564 / #7485.
        let typeArguments: [TypeArg] = sema.types.nominalTypeParameterSymbols(for: symbolID).map { _ in
            .out(sema.types.anyType)
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: symbolID,
            args: typeArguments,
            nullability: .nonNull
        )))
    }

    func emitVisibilityError(
        for symbol: SemanticSymbol,
        name: String,
        range: SourceRange?,
        diagnostics: DiagnosticEngine
    ) {
        let visLabel: String
        let code: String
        switch symbol.visibility {
        case .private:
            visLabel = "private"
            code = "KSWIFTK-SEMA-0040"
        case .protected:
            visLabel = "protected"
            code = "KSWIFTK-SEMA-0041"
        case .internal:
            visLabel = "internal in the bundled stdlib module"
            code = "KSWIFTK-SEMA-0044"
        case .public:
            return
        }
        diagnostics.error(code, "Cannot access '\(name)': it is \(visLabel).", range: range)
    }

    func bindAndReturnErrorType(_ id: ExprID, sema: SemaModule) -> TypeID {
        sema.bindings.bindExprType(id, type: sema.types.errorType)
        return sema.types.errorType
    }

    func isStableLocalSymbol(_ symbolID: SymbolID, sema: SemaModule) -> Bool {
        guard let symbol = sema.symbols.symbol(symbolID) else {
            // A symbol ID outside the registered table is either `.invalid`
            // (-1), a genuinely unknown/out-of-range ID, or one of the
            // synthetic per-binding schemes that deliberately never register
            // a table entry -- lambda parameters
            // (ExprTypeChecker+NameLambdaAndCallableRefInference's per-lambda
            // negative IDs) and the extension/implicit-receiver `this`
            // (SyntheticSymbolScheme.receiverParameterSymbol). Both schemes
            // stay well below -1 (SyntheticSymbolScheme documents its bands
            // as <= -10000; the lambda-parameter band starts past -1_000_000),
            // and both name bindings that Kotlin never allows reassigning, so
            // they are stable. Anything else (including -1 and other
            // out-of-range IDs) is treated conservatively as unstable.
            return symbolID.rawValue < -1
        }
        switch symbol.kind {
        case .valueParameter, .local:
            return !symbol.flags.contains(.mutable)
        default:
            return false
        }
    }

    private enum DirectRangeKind {
        case interface
        case concrete
    }

    private func directRangeKind(
        named name: InternedString,
        knownNames: KnownCompilerNames
    ) -> DirectRangeKind? {
        switch name {
        case knownNames.openEndRange, knownNames.closedRange, knownNames.closedFloatingPointRange:
            return .interface
        case knownNames.intRange, knownNames.intProgression,
             knownNames.longRange, knownNames.longProgression,
             knownNames.uintRange, knownNames.uintProgression,
             knownNames.ulongRange, knownNames.ulongProgression,
             knownNames.charRange, knownNames.charProgression:
            return .concrete
        default:
            return nil
        }
    }

    func isRangeLikeType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let (_, symbol) = resolveClassTypeSymbol(type, sema: sema) else {
            return false
        }
        let knownNames = KnownCompilerNames(interner: interner)
        guard symbol.fqName == knownNames.kotlinRangesPackageFQName + [symbol.name] else {
            return false
        }
        return directRangeKind(named: symbol.name, knownNames: knownNames) != nil
    }

    func rangeLikeDeclaredElementType(
        for rangeType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        guard let (classType, symbol) = resolveClassTypeSymbol(
            sema.types.makeNonNullable(rangeType), sema: sema
        ) else {
            return nil
        }
        let knownNames = KnownCompilerNames(interner: interner)
        guard symbol.fqName == knownNames.kotlinRangesPackageFQName + [symbol.name] else {
            return nil
        }
        if let fixedElement = nominalRangeElementType(for: rangeType, sema: sema, interner: interner) {
            return fixedElement
        }
        switch symbol.name {
        case knownNames.openEndRange, knownNames.closedRange, knownNames.closedFloatingPointRange:
            switch classType.args.first {
            case let .invariant(inner), let .out(inner), let .in(inner):
                return sema.types.makeNonNullable(inner)
            case .star, nil:
                return nil
            }
        default:
            return nil
        }
    }

    func rangeExprActualElementType(
        for exprID: ExprID,
        bodyType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        if let floatElement = sema.bindings.floatingPointRangeElementType(forExpr: exprID) {
            return floatElement
        }
        if sema.bindings.isCharRangeExpr(exprID) {
            return sema.types.charType
        }
        if isRangeLikeType(bodyType, sema: sema, interner: interner),
           let nominalElement = rangeLikeDeclaredElementType(for: bodyType, sema: sema, interner: interner)
        {
            return nominalElement
        }
        return sema.types.makeNonNullable(bodyType)
    }

    func rangeExprMatchesDeclaredElementType(
        bodyExprID: ExprID,
        bodyType: TypeID,
        declaredType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard sema.bindings.isRangeExpr(bodyExprID),
              isRangeLikeType(declaredType, sema: sema, interner: interner),
              let expectedElement = rangeLikeDeclaredElementType(
                  for: declaredType, sema: sema, interner: interner
              )
        else {
            return false
        }
        // Only a retained scalar carrier needs this element-width recovery.
        // An actual nominal range result owns its ordinary subtype relation.
        if case .classType = sema.types.kind(of: bodyType) {
            return false
        }
        let actualElement = rangeExprActualElementType(
            for: bodyExprID, bodyType: bodyType, sema: sema, interner: interner
        )
        return actualElement == expectedElement
    }

    func isPlainIterableType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let (_, symbol) = resolveClassTypeSymbol(type, sema: sema) else {
            return false
        }
        return symbol.fqName == [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("Iterable"),
        ]
    }

    func plainIterableElementType(
        for type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        guard isPlainIterableType(type, sema: sema, interner: interner),
              let (classType, _) = resolveClassTypeSymbol(type, sema: sema),
              let elementArgument = classType.args.first
        else {
            return nil
        }
        switch elementArgument {
        case let .invariant(element), let .out(element), let .in(element):
            return element
        case .star:
            return sema.types.anyType
        }
    }

    func isOpenEndRangeType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let (_, symbol) = resolveClassTypeSymbol(type, sema: sema) else {
            return false
        }
        let knownNames = KnownCompilerNames(interner: interner)
        return symbol.fqName == knownNames.kotlinRangesPackageFQName + [knownNames.openEndRange]
    }

    func isRangeInterfaceType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let (classType, symbol) = resolveClassTypeSymbol(
            sema.types.makeNonNullable(type), sema: sema
        ) else {
            return false
        }
        let knownNames = KnownCompilerNames(interner: interner)
        if symbol.fqName == knownNames.kotlinRangesPackageFQName + [symbol.name],
           let kind = directRangeKind(named: symbol.name, knownNames: knownNames)
        {
            switch kind {
            case .interface: return true
            case .concrete: return false
            }
        }
        for interface in [knownNames.closedRange, knownNames.closedFloatingPointRange, knownNames.openEndRange] {
            if let rangeSymbol = sema.symbols.lookup(
                fqName: knownNames.kotlinRangesPackageFQName + [interface]
            ), sema.types.isNominalSubtypeSymbol(classType.classSymbol, of: rangeSymbol) {
                return true
            }
        }
        return false
    }

    func iterableElementType(
        for iterableType: TypeID,
        isRangeExpr: Bool,
        isCharRangeExpr: Bool = false,
        allowNominalRangeFallback: Bool = true,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        if sema.types.makeNonNullable(iterableType) == sema.types.stringType {
            return sema.types.charType
        }
        if isRangeExpr, isCharRangeExpr, iterableType == sema.types.intType {
            return sema.types.charType
        }
        if isRangeExpr,
           iterableType == sema.types.intType || iterableType == sema.types.longType
               || iterableType == sema.types.uintType || iterableType == sema.types.ulongType
        {
            return iterableType
        }
        if allowNominalRangeFallback,
           let element = nominalRangeElementType(for: iterableType, sema: sema, interner: interner)
        {
            return element
        }
        if let entryType = mapEntryElementType(for: iterableType, sema: sema, interner: interner) {
            return entryType
        }
        // The generic element helper also extracts the first type argument
        // from arbitrary classes. A type argument alone is not an iterator
        // convention. Keep the bootstrap route only for nominal iterable
        // receivers and arrays; ordinary operator resolution precedes this.
        let classifier = ReceiverClassifier(sema: sema, interner: interner)
        if classifier.isArrayLikeType(iterableType)
            || classifier.isIterableSubtypeType(iterableType)
            || classifier.isSequenceSubtypeType(iterableType),
           let arrayElement = arrayElementType(for: iterableType, sema: sema, interner: interner)
        {
            return arrayElement
        }
        if let customElement = customIteratorElementType(for: iterableType, sema: sema, interner: interner) {
            return customElement
        }
        if let supertypeElement = iterableSupertypeElementType(for: iterableType, sema: sema, interner: interner) {
            return supertypeElement
        }
        if isCharSequenceSubtype(iterableType, sema: sema, interner: interner) {
            return sema.types.charType
        }
        return nil
    }

    private func isCharSequenceSubtype(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let charSequenceSymbol = sema.symbols.lookupNominal(fqName: [
            interner.intern("kotlin"),
            interner.intern("CharSequence"),
        ]) else {
            return false
        }
        let charSequenceType = sema.types.make(.classType(ClassType(
            classSymbol: charSequenceSymbol,
            args: [],
            nullability: .nonNull
        )))
        return sema.types.isSubtype(sema.types.makeNonNullable(type), charSequenceType)
    }

    func iterableSupertypeElementType(
        for iterableType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        guard let (classType, _) = resolveClassTypeSymbol(
            sema.types.makeNonNullable(iterableType),
            sema: sema
        ),
            let iterableSymbol = sema.symbols.lookupNominal(fqName: [
                interner.intern("kotlin"),
                interner.intern("collections"),
                interner.intern("Iterable"),
            ]),
            let args = sema.types.liftedNominalSupertypeArgs(
                from: classType.classSymbol,
                childArgs: classType.args,
                to: iterableSymbol
            ),
            let element = args.first
        else {
            return nil
        }
        return switch element {
        case let .invariant(type), let .out(type), let .in(type): type
        case .star: sema.types.anyType
        }
    }

    private func customIteratorElementType(
        for iterableType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let nonNullType = sema.types.makeNonNullable(iterableType)
        guard case .classType = sema.types.kind(of: nonNullType) else { return nil }

        let iteratorName = interner.intern("iterator")
        let candidates = collectMemberFunctionCandidates(
            named: iteratorName,
            receiverType: nonNullType,
            sema: sema,
            interner: interner
        ).filter { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.flags.contains(.operatorFunction),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.isEmpty
            else {
                return false
            }
            return true
        }

        guard let chosen = candidates.first,
              let signature = sema.symbols.functionSignature(for: chosen)
        else {
            return nil
        }

        let returnType = signature.returnType
        if case let .classType(iteratorClassType) = sema.types.kind(of: returnType),
           !iteratorClassType.args.isEmpty
        {
            switch iteratorClassType.args[0] {
            case let .invariant(inner), let .out(inner), let .in(inner):
                return inner
            case .star:
                return sema.types.nullableAnyType
            }
        }
        let nextName = interner.intern("next")
        let nextCandidates = collectMemberFunctionCandidates(
            named: nextName,
            receiverType: returnType,
            sema: sema,
            interner: interner
        )
        if let nextCandidate = nextCandidates.first,
           let nextSignature = sema.symbols.functionSignature(for: nextCandidate)
        {
            return nextSignature.returnType
        }
        return sema.types.anyType
    }

    func mapEntryElementType(
        for mapType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        guard case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(mapType)) else {
            return nil
        }

        let kotlinCollectionsPkg: [InternedString] = [interner.intern("kotlin"), interner.intern("collections")]
        guard let mapSymbol = sema.symbols.lookup(fqName: kotlinCollectionsPkg + [interner.intern("Map")]),
              let mutableMapSymbol = sema.symbols.lookup(
                  fqName: kotlinCollectionsPkg + [interner.intern("MutableMap")]
              )
        else {
            return nil
        }

        let isMutable: Bool
        let mapArgs: [TypeArg]
        if let mutableMapArgs = sema.types.liftedNominalSupertypeArgs(
            from: classType.classSymbol,
            childArgs: classType.args,
            to: mutableMapSymbol
        ), mutableMapArgs.count >= 2 {
            isMutable = true
            mapArgs = mutableMapArgs
        } else if let readOnlyMapArgs = sema.types.liftedNominalSupertypeArgs(
            from: classType.classSymbol,
            childArgs: classType.args,
            to: mapSymbol
        ), readOnlyMapArgs.count >= 2 {
            isMutable = false
            mapArgs = readOnlyMapArgs
        } else {
            return nil
        }

        let entryOwnerName = isMutable ? interner.intern("MutableMap") : interner.intern("Map")
        let entryName = isMutable ? interner.intern("MutableEntry") : interner.intern("Entry")
        let entryFQName = kotlinCollectionsPkg + [entryOwnerName, entryName]
        guard let entrySymbol = sema.symbols.lookup(fqName: entryFQName) else {
            return nil
        }

        // Mirror the actual `iterator().next()` element types: Map yields
        // `Map.Entry<K, V>` and MutableMap yields `MutableMap.MutableEntry<K, V>`,
        // so the map's own K/V arguments (including any use-site projections)
        // carry through unchanged. Wrapping them as `out` would mark V
        // write-forbidden on the invariant MutableEntry and wrongly reject
        // `e.setValue(...)` in `for (e in mutableMap)` loops.
        return sema.types.make(.classType(ClassType(
            classSymbol: entrySymbol,
            args: Array(mapArgs.prefix(2)),
            nullability: .nonNull
        )))
    }

    func isNonOperatorConventionFunction(_ candidate: SymbolID, sema: SemaModule) -> Bool {
        guard let symbol = sema.symbols.symbol(candidate),
              symbol.kind == .function,
              !symbol.flags.contains(.operatorFunction)
        else {
            return false
        }
        if let parent = sema.symbols.parentSymbol(for: candidate),
           sema.symbols.symbol(parent)?.kind == .property
        {
            return false
        }
        return true
    }

    func conventionReceiverDisplayName(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> String {
        if let (_, symbol) = resolveClassTypeSymbol(receiverType, sema: sema) {
            return interner.resolve(symbol.name)
        }
        return sema.types.displayName(of: receiverType, symbols: sema.symbols, interner: interner)
    }

    func arrayElementType(
        for arrayType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let knownNames = KnownCompilerNames(interner: interner)
        guard let (classType, symbol) = resolveClassTypeSymbol(arrayType, sema: sema) else {
            return nil
        }
        switch symbol.name {
        case knownNames.intArray:
            return sema.types.intType
        case knownNames.longArray:
            return sema.types.longType
        case knownNames.shortArray:
            return sema.types.shortType
        case knownNames.byteArray:
            return sema.types.byteType
        case knownNames.ubyteArray:
            return sema.types.ubyteType
        case knownNames.ushortArray:
            return sema.types.ushortType
        case knownNames.uintArray:
            return sema.types.uintType
        case knownNames.ulongArray:
            return sema.types.ulongType
        case knownNames.doubleArray:
            return sema.types.doubleType
        case knownNames.floatArray:
            return sema.types.floatType
        case knownNames.booleanArray:
            return sema.types.booleanType
        case knownNames.charArray:
            return sema.types.charType
        default:
            if !classType.args.isEmpty {
                switch classType.args[0] {
                case let .invariant(inner), let .out(inner), let .in(inner):
                    return inner
                case .star:
                    return sema.types.nullableAnyType
                }
            }
            return nil
        }
    }

    func kxMiniCoroutineBuiltinReturnType(
        calleeName: InternedString?,
        argumentCount: Int,
        hasImplicitReceiver: @autoclosure () -> Bool,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        guard let calleeName else {
            return nil
        }
        let knownNames = KnownCompilerNames(interner: interner)
        switch calleeName {
        case knownNames.runBlocking:
            guard argumentCount >= 1 else { return nil }
            return sema.types.anyType
        case knownNames.launch:
            guard argumentCount >= 1 else { return nil }
            return syntheticCoroutineNominalType(
                packageName: [interner.intern("kotlinx"), interner.intern("coroutines")],
                shortName: "Job",
                sema: sema,
                interner: interner
            ) ?? sema.types.anyType
        case knownNames.async:
            guard argumentCount >= 1 else { return nil }
            return syntheticCoroutineNominalType(
                packageName: [interner.intern("kotlinx"), interner.intern("coroutines")],
                shortName: "Deferred",
                sema: sema,
                interner: interner
            ) ?? sema.types.anyType
        case knownNames.produce:
            guard argumentCount >= 1 else { return nil }
            return syntheticCoroutineNominalType(
                packageName: [interner.intern("kotlinx"), interner.intern("coroutines"), interner.intern("channels")],
                shortName: "Channel",
                sema: sema,
                interner: interner
            ) ?? sema.types.anyType
        case interner.intern("kk_array_new"),
             knownNames.intArray,
             knownNames.longArray,
             knownNames.doubleArray,
             knownNames.floatArray,
             knownNames.booleanArray,
             knownNames.charArray:
            guard argumentCount == 1 else { return nil }
            return sema.types.anyType
        case interner.intern("kk_array_get"), interner.intern("__kk_list_get"):
            guard argumentCount == 2 else { return nil }
            return sema.types.anyType
        case interner.intern("kk_array_set"):
            guard argumentCount == 3 else { return nil }
            return sema.types.unitType
        case knownNames.emit:
            guard argumentCount == 1 else { return nil }
            return sema.types.unitType
        case knownNames.transform, knownNames.takeWhile, knownNames.dropWhile,
             knownNames.buffer, knownNames.conflate, knownNames.flowOn,
             knownNames.debounce, knownNames.sample,
             knownNames.zip, knownNames.combine, knownNames.merge:
            guard argumentCount == 1 || argumentCount == 2 else { return nil }
            return sema.types.nullableAnyType
        case knownNames.toList:
            // This compatibility arm represents an implicit receiver call.
            // An empty ordinary receiver tower cannot supply that receiver.
            guard argumentCount == 0 || argumentCount == 1,
                  hasImplicitReceiver() else { return nil }
            return sema.types.anyType
        default:
            return nil
        }
    }

    func makeFlowType(
        elementType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let flowFQName: [InternedString] = [
            interner.intern("kotlinx"),
            interner.intern("coroutines"),
            interner.intern("flow"),
            interner.intern("Flow"),
        ]
        guard let symbolID = sema.symbols.lookupNominal(fqName: flowFQName),
              sema.symbols.symbol(symbolID)?.kind == .interface
        else { return nil }
        return sema.types.make(.classType(ClassType(
            classSymbol: symbolID,
            args: [.invariant(elementType)],
            nullability: .nonNull
        )))
    }

    func resolveBuiltinTypeName(
        _ name: InternedString,
        nullability: Nullability = .nonNull,
        types: TypeSystem,
        interner: StringInterner
    ) -> TypeID? {
        if let builtin = BuiltinTypeNames(interner: interner).resolveBuiltinType(name, nullability: nullability, types: types) {
            return builtin
        }
        return nil
    }

    func hasUserDeclaredClassifier(
        _ name: InternedString,
        scope: Scope,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        let kotlinRoot = interner.intern("kotlin")
        return scope.lookupClassifier(name, matching: { id in
            guard let sym = sema.symbols.symbol(id) else { return false }
            switch sym.kind {
            case .class, .interface, .object, .enumClass, .annotationClass, .typeAlias:
                return sym.fqName.first != kotlinRoot
            default:
                return false
            }
        }).isEmpty == false
    }

    func resolveTypeRef(
        _ typeRefID: TypeRefID,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner,
        scope: Scope? = nil,
        diagnostics: DiagnosticEngine? = nil,
        inferenceContext: TypeInferenceContext? = nil,
        usageRange: SourceRange? = nil,
        allowBareGenericTypeAliasProjection: Bool = false
    ) -> TypeID {
        guard let typeRef = ast.arena.typeRef(typeRefID) else {
            return sema.types.errorType
        }
        func resolveChild(_ ref: TypeRefID) -> TypeID {
            resolveTypeRef(
                ref, ast: ast, sema: sema, interner: interner, scope: scope,
                diagnostics: diagnostics, inferenceContext: inferenceContext, usageRange: usageRange
            )
        }
        switch typeRef {
        case .named, .qualifiedNamed:
            guard let namedType = typeRef.namedType else {
                return sema.types.errorType
            }
            let path = namedType.path
            let argRefs = namedType.args
            let nullable = namedType.nullable
            let sourceFileID = usageRange?.start.file ?? inferenceContext?.currentFileID
            let imports = sourceFileID.flatMap { ast.file(for: $0)?.imports } ?? []
            guard let shortName = path.last else {
                return sema.types.errorType
            }
            let nullability: Nullability = nullable ? .nullable : .nonNull
            let builtinNameApplies = if path.count == 1 {
                !imports.contains { !$0.isWildcard && $0.alias == shortName }
                    && scope.map { hasUserDeclaredClassifier(shortName, scope: $0, sema: sema, interner: interner) } != true
            } else {
                path.count == 2 && path[0] == interner.intern("kotlin")
            }
            if let builtin = resolveBuiltinTypeName(shortName, nullability: nullability, types: sema.types, interner: interner),
               builtinNameApplies
            {
                return builtin
            }
            if path.count == 1,
               let scope,
               let typeParameterSymbol = resolveTypeParameterSymbol(shortName, scope: scope, sema: sema)
            {
                return sema.types.make(.typeParam(TypeParamType(symbol: typeParameterSymbol, nullability: nullability)))
            }
            do {
                func isTypeLikeSymbol(_ symbolID: SymbolID) -> Bool {
                    guard let sym = sema.symbols.symbol(symbolID) else { return false }
                    switch sym.kind {
                    case .class, .interface, .object, .enumClass, .annotationClass, .typeAlias:
                        return true
                    default:
                        return false
                    }
                }
                // A source declaration shadows an imported-library declaration
                // with the same FQ name (e.g. a module vendoring `kotlinx.io`
                // sources while the bundled stdlib exports the same types).
                // Sorting candidate lists by rawValue alone would put the
                // imported symbol first, since imported symbols occupy lower
                // IDs, so prefer non-imported candidates and use rawValue only
                // as the deterministic tie-break.
                let sourceFirstThenID: (SymbolID, SymbolID) -> Bool = { lhs, rhs in
                    let lhsImported = sema.symbols.symbol(lhs)?.flags.contains(.importedLibrary) == true
                    let rhsImported = sema.symbols.symbol(rhs)?.flags.contains(.importedLibrary) == true
                    if lhsImported != rhsImported {
                        return !lhsImported
                    }
                    return lhs.rawValue < rhs.rawValue
                }
                // Prefer the lexically-scoped candidate (which encodes import
                // priority: explicit imports > same-package declarations >
                // wildcard imports > default imports for classifiers, KUU-1423)
                // for unqualified references. Without this, an unrelated
                // same-named declaration from a non-imported package (e.g.
                // `kotlin.properties.Lazy` vs. the in-scope `kotlin.Lazy`)
                // could shadow the correct symbol merely by having a lower
                // internal ID, since the short-name fallback below has no
                // notion of scope.
                let scopeCandidates: [SymbolID] = if path.count == 1, let scope {
                    scope.lookupClassifier(shortName, matching: isTypeLikeSymbol).sorted(by: sourceFirstThenID)
                } else {
                    []
                }
                let qualifiedScopeCandidates: [SymbolID] = {
                    guard path.count > 1, let scope else { return [] }
                    var current = scope.lookupClassifier(path[0], matching: isTypeLikeSymbol)
                        .sorted(by: sourceFirstThenID)
                    for component in path.dropFirst() {
                        current = current.flatMap { ownerID -> [SymbolID] in
                            guard let owner = sema.symbols.symbol(ownerID) else { return [] }
                            return sema.symbols.lookupAll(fqName: owner.fqName + [component])
                                .filter(isTypeLikeSymbol)
                        }
                        .sorted(by: sourceFirstThenID)
                        if current.isEmpty {
                            break
                        }
                    }
                    return current
                }()
                let fqCandidates = sema.symbols.lookupAll(fqName: path).filter(isTypeLikeSymbol)
                    .sorted(by: sourceFirstThenID)
                let nestedCandidates: [SymbolID] = {
                    guard path.count > 1, let scope else {
                        return []
                    }
                    let rootCandidates = scope.lookupClassifier(path[0], matching: isTypeLikeSymbol)
                    return rootCandidates.flatMap { rootSymbol -> [SymbolID] in
                        guard let rootInfo = sema.symbols.symbol(rootSymbol) else {
                            return []
                        }
                        return sema.symbols.lookupAll(
                            fqName: rootInfo.fqName + Array(path.dropFirst())
                        ).filter(isTypeLikeSymbol)
                    }
                    .sorted(by: sourceFirstThenID)
                }()
                // KUU-3237: a typealias cannot qualify a nested-classifier
                // reference (`A2.Nested` is unresolved in Kotlin). The scoped
                // lookups above walk the alias's own fqName, which has no
                // children, so every qualified candidate list is empty here —
                // report the member instead of letting the short-name
                // fallback resolve `Nested` against an unrelated owner.
                if path.count > 1,
                   let scope,
                   qualifiedScopeCandidates.isEmpty,
                   fqCandidates.isEmpty,
                   nestedCandidates.isEmpty,
                   let qualifierID = scope.lookupClassifier(path[0], matching: isTypeLikeSymbol)
                       .sorted(by: sourceFirstThenID).first,
                   sema.symbols.symbol(qualifierID)?.kind == .typeAlias
                {
                    diagnostics?.error(
                        "KSWIFTK-SEMA-0025",
                        "Unresolved type '\(interner.resolve(shortName))'.",
                        range: usageRange
                    )
                    return sema.types.errorType
                }
                let kotlinReflectPackage = [interner.intern("kotlin"), interner.intern("reflect")]
                let shortNameCandidates = sema.symbols.lookupByShortName(shortName).filter { candidate in
                    guard isTypeLikeSymbol(candidate), let symbol = sema.symbols.symbol(candidate) else {
                        return false
                    }
                    guard !symbol.fqName.starts(with: kotlinReflectPackage) else { return false }
                    if let parent = sema.symbols.parentSymbol(for: candidate),
                       sema.symbols.symbol(parent)?.kind != .package
                    {
                        return false
                    }
                    if symbol.kind == .class, symbol.flags.contains(.synthetic),
                       sema.symbols.isLocalDeclSynthetic(symbol.id)
                    {
                        return false
                    }
                    return true
                }
                    .sorted(by: sourceFirstThenID)
                let candidates: [SymbolID] = if !scopeCandidates.isEmpty {
                    scopeCandidates
                } else if !qualifiedScopeCandidates.isEmpty {
                    qualifiedScopeCandidates
                } else if !fqCandidates.isEmpty {
                    fqCandidates
                } else if !nestedCandidates.isEmpty {
                    nestedCandidates
                } else if !shortNameCandidates.isEmpty {
                    shortNameCandidates
                } else if let arity = sema.types.functionNInterfaceArity(named: path, interner: interner),
                          let functionN = DataFlowSemaPhase().ensureSyntheticFunctionInterface(
                              arity: arity,
                              symbols: sema.symbols,
                              types: sema.types,
                              interner: interner
                          )
                {
                    [functionN]
                } else {
                    []
                }
                if let symbolID = candidates.first {
                    if let symbol = sema.symbols.symbol(symbolID),
                       let inferenceContext,
                       !inferenceContext.visibilityChecker.isAccessible(
                           symbol,
                           fromFile: inferenceContext.currentFileID,
                           enclosingClass: inferenceContext.enclosingClassSymbol
                       ) {
                        if let diagnostics {
                            emitVisibilityError(
                                for: symbol,
                                name: interner.resolve(shortName),
                                range: usageRange,
                                diagnostics: diagnostics
                            )
                        }
                        return sema.types.errorType
                    }
                    if let inferenceContext, let diagnostics {
                        checkOptIn(
                            for: symbolID,
                            ctx: inferenceContext,
                            range: usageRange,
                            diagnostics: diagnostics
                        )
                    }
                    if let diagnostics {
                        checkDeprecation(
                            for: symbolID,
                            sema: sema,
                            interner: interner,
                            range: usageRange,
                            diagnostics: diagnostics
                        )
                    }
                    if namedType.args.isEmpty,
                       let declaration = sema.symbols.symbol(symbolID),
                       let builtin = BuiltinTypeNames(interner: interner).resolveBuiltinType(
                           for: declaration, symbols: sema.symbols,
                           sourceManager: inferenceContext?.visibilityChecker.sourceManager,
                           interner: interner, nullability: nullability, types: sema.types
                       )
                    {
                        return builtin
                    }
                    let validArgumentSegmentIndices = NamedTypeArgumentSegments.validIndices(
                        in: namedType,
                        for: symbolID,
                        symbols: sema.symbols,
                        types: sema.types,
                        imports: imports,
                        diagnostics: diagnostics,
                        range: usageRange
                    )
                    let resolvedArgs = resolveTypeArgRefsForTypeCheck(
                        namedType.args(in: validArgumentSegmentIndices), ast: ast, sema: sema, interner: interner,
                        scope: scope, diagnostics: diagnostics, inferenceContext: inferenceContext, usageRange: usageRange
                    )
                    if sema.symbols.symbol(symbolID)?.kind != .typeAlias {
                        TypeProjectionValidator(symbols: sema.symbols, types: sema.types,
                                                interner: interner, diagnostics: diagnostics, range: usageRange)
                            .validate(arguments: resolvedArgs, of: symbolID)
                    }
                    if let sym = sema.symbols.symbol(symbolID), sym.kind == .typeAlias {
                        let aliasTypeArgs: [TypeArg]
                        if allowBareGenericTypeAliasProjection,
                           argRefs.isEmpty
                        {
                            let typeParameterCount = sema.symbols.typeAliasTypeParameters(for: symbolID).count
                            aliasTypeArgs = typeParameterCount == 0
                                ? resolvedArgs
                                : Array(repeating: .star, count: typeParameterCount)
                        } else {
                            aliasTypeArgs = resolvedArgs
                        }
                        if let expanded = expandTypeAlias(
                            symbolID,
                            typeArgs: aliasTypeArgs,
                            sema: sema,
                            visited: [],
                            depth: 0,
                            diagnostics: diagnostics,
                            projectionRange: usageRange
                        ) {
                            let result = nullability == .nullable
                                ? applyNullabilityForTypeCheck(expanded, types: sema.types)
                                : expanded
                            validateTypeArgumentBoundsForTypeCheck(result, sema: sema, diagnostics: diagnostics, range: usageRange)
                            return result
                        }
                    }
                    if let sym = sema.symbols.symbol(symbolID),
                       symbolID == sema.types.kClassInterfaceSymbol
                        || sym.fqName == [interner.intern("kotlin"), interner.intern("reflect"), interner.intern("KClass")]
                    {
                        let argumentType: TypeID
                        switch resolvedArgs.first {
                        case .some(.star), .some(.in), .some(.out):
                            let result = sema.types.make(.classType(ClassType(
                                classSymbol: symbolID,
                                args: resolvedArgs,
                                nullability: nullability
                            )))
                            validateTypeArgumentBoundsForTypeCheck(result, sema: sema, diagnostics: diagnostics, range: usageRange)
                            return result
                        case let .some(.invariant(t)):
                            argumentType = t
                        case nil:
                            argumentType = sema.types.anyType
                        }
                        let kClassType = sema.types.makeKClassType(argument: argumentType, nullability: nullability)
                        validateTypeArgumentBoundsForTypeCheck(kClassType, sema: sema, diagnostics: diagnostics, range: usageRange)
                        return kClassType
                    }
                    var nominalArgs = resolvedArgs
                    let enclosingCount = sema.types.enclosingTypeParameterSymbols(for: symbolID).count
                    if enclosingCount > 0 {
                        let implicitEnclosing = sema.types.implicitInnerClassEnclosingArgs(
                            for: symbolID,
                            enclosingInstanceTypes: inferenceContext?.implicitReceiverMemberLookupTypes() ?? []
                        )
                        if path.count == 1 {
                            nominalArgs = implicitEnclosing + resolvedArgs
                        } else if resolvedArgs.count < enclosingCount {
                            nominalArgs = Array(implicitEnclosing.prefix(enclosingCount - resolvedArgs.count)) + resolvedArgs
                        }
                    }
                    let result = sema.types.make(.classType(sema.types.classType(
                        for: symbolID,
                        arguments: nominalArgs,
                        nullability: nullability
                    )))
                    validateTypeArgumentBoundsForTypeCheck(result, sema: sema, diagnostics: diagnostics, range: usageRange)
                    return result
                }
                if let inferenceContext,
                   let privateClassifier = inaccessiblePrivateNestedClassifier(
                       named: shortName, ctx: inferenceContext
                   )
                {
                    if let diagnostics {
                        emitVisibilityError(
                            for: privateClassifier,
                            name: interner.resolve(shortName),
                            range: usageRange,
                            diagnostics: diagnostics
                        )
                    }
                } else {
                    diagnostics?.error(
                        "KSWIFTK-SEMA-0025",
                        "Unresolved type '\(interner.resolve(shortName))'.",
                        range: usageRange
                    )
                }
                return sema.types.errorType
            }

        case let .functionType(contextReceiverRefIDs, receiverRefID, paramRefIDs, returnRefID, isSuspend, nullable):
            let nullability: Nullability = nullable ? .nullable : .nonNull
            let contextReceiverTypes = contextReceiverRefIDs.map(resolveChild)
            let receiverType: TypeID? = receiverRefID.map(resolveChild)
            let paramTypes = paramRefIDs.map(resolveChild)
            let returnType = resolveChild(returnRefID)
            return sema.types.make(.functionType(FunctionType(
                contextReceivers: contextReceiverTypes,
                receiver: receiverType,
                params: paramTypes,
                returnType: returnType,
                isSuspend: isSuspend,
                nullability: nullability
            )))

        case let .intersection(partRefs):
            let partTypes = partRefs.map(resolveChild)
            return sema.types.make(.intersection(partTypes))

        case let .annotated(base, annotations):
            let baseType = resolveChild(base)
            let fileID = usageRange?.start.file ?? inferenceContext?.currentFileID
            let owner = inferenceContext?.currentDeclSymbol ?? inferenceContext?.enclosingClassSymbol
            return ExtensionFunctionTypeSupport.normalizeAnnotatedType(
                baseType: baseType,
                annotations: annotations,
                file: fileID.flatMap { ast.file(for: $0) },
                sourceManager: inferenceContext?.visibilityChecker.sourceManager,
                lexicalOwners: [owner.flatMap { sema.symbols.symbol($0)?.fqName } ?? []],
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                diagnostics: diagnostics,
                range: usageRange
            )
        }
    }

    func nominalFunctionInterfaceSupertype(
        for resolved: TypeID,
        owner: SymbolID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        guard case let .functionType(fnType) = sema.types.kind(of: sema.types.makeNonNullable(resolved)),
              fnType.contextReceivers.isEmpty
        else {
            return resolved
        }
        let paramTypes = (fnType.receiver.map { [$0] } ?? []) + fnType.params
        let functionSymbol: SymbolID?
        if fnType.isSuspend {
            functionSymbol = sema.types.suspendFunctionNInterfaceSymbols[paramTypes.count]
        } else {
            functionSymbol = DataFlowSemaPhase().ensureSyntheticFunctionInterface(
                arity: paramTypes.count,
                symbols: sema.symbols,
                types: sema.types,
                interner: interner
            )
        }
        guard let functionSymbol else {
            return resolved
        }
        if fnType.receiver != nil {
            sema.symbols.markExtensionFunctionTypeSupertype(owner)
        }
        let functionArgs: [TypeArg] = paramTypes.map { .in($0) } + [.out(fnType.returnType)]
        return sema.types.make(.classType(ClassType(
            classSymbol: functionSymbol,
            args: functionArgs,
            nullability: .nonNull
        )))
    }

    func validateTypeArgumentBoundsForTypeCheck(
        _ type: TypeID,
        sema: SemaModule,
        diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) {
        guard let diagnostics, range.map({ sema.jvmClasspathStubFiles.contains($0.start.file) }) != true else { return }
        TypeArgumentBoundsValidator(symbols: sema.symbols, types: sema.types, diagnostics: diagnostics)
            .validate(type: type, range: range)
    }

    func resolveTypeArgRefsForTypeCheck(
        _ argRefs: [TypeArgRef],
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner,
        scope: Scope? = nil,
        diagnostics: DiagnosticEngine? = nil,
        inferenceContext: TypeInferenceContext? = nil,
        usageRange: SourceRange? = nil
    ) -> [TypeArg] {
        func resolveChild(_ ref: TypeRefID) -> TypeID {
            resolveTypeRef(
                ref, ast: ast, sema: sema, interner: interner, scope: scope,
                diagnostics: diagnostics, inferenceContext: inferenceContext, usageRange: usageRange
            )
        }
        return argRefs.map { argRef in
            switch argRef {
            case let .invariant(innerRef):
                .invariant(resolveChild(innerRef))
            case let .out(innerRef):
                .out(resolveChild(innerRef))
            case let .in(innerRef):
                .in(resolveChild(innerRef))
            case .star:
                .star
            }
        }
    }

    func resolveTypeParameterSymbol(
        _ name: InternedString,
        scope: Scope,
        sema: SemaModule
    ) -> SymbolID? {
        scope.lookup(name).first { symbolID in
            sema.symbols.symbol(symbolID)?.kind == .typeParameter
        }
    }

    func throwableType(sema: SemaModule, interner: StringInterner) -> TypeID? {
        let throwableFQName: [InternedString] = [interner.intern("kotlin"), interner.intern("Throwable")]
        guard let throwableSymbol = sema.symbols.lookup(fqName: throwableFQName) else {
            return nil
        }
        return sema.types.make(.classType(ClassType(
            classSymbol: throwableSymbol,
            args: [],
            nullability: .nonNull
        )))
    }

    func recordMemberValInitializationSmartCast(
        property: SymbolID,
        declaredType: TypeID,
        valueType: TypeID,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) {
        guard ctx.allowsValPropertyInitialization,
              ctx.lambdaDepth == 0,
              let propSymbol = ctx.sema.symbols.symbol(property),
              propSymbol.kind == .property,
              !propSymbol.flags.contains(.mutable),
              ctx.sema.symbols.parentSymbol(for: property) == ctx.enclosingClassSymbol,
              ctx.dataFlow.isStableMemberProperty(property, ast: ctx.ast, sema: ctx.sema),
              valueType != ctx.sema.types.errorType,
              valueType != ctx.sema.types.nothingType,
              ctx.sema.types.isSubtype(valueType, declaredType),
              let thisLocal = locals[ctx.interner.intern("this")]
        else {
            return
        }
        let reference = DataFlowReference(root: thisLocal.symbol, properties: [property])
        let flowState = VariableFlowState(
            possibleTypes: [valueType],
            nullability: ctx.sema.types.nullability(of: valueType),
            isStable: true
        )
        locals.memberFlow[reference] = flowState
    }
}
