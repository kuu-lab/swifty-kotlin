import RuntimeABI

extension CallTypeChecker {
    func stdlibSurfaceOwnerKindsForCollectionFallback(
        isIterableReceiver: Bool,
        isListReceiver: Bool,
        isSequenceReceiver: Bool,
        isMapReceiver: Bool,
        isSetReceiver: Bool
    ) -> [StdlibSurfaceOwnerKind] {
        if isMapReceiver {
            return [.map]
        }
        if isSequenceReceiver {
            return [.sequence]
        }
        if isSetReceiver {
            return [.set]
        }
        if isIterableReceiver || isListReceiver {
            return [.list]
        }
        return []
    }

    private func stdlibSurfaceSpecsForCollectionFallback(
        memberName: InternedString,
        ownerKinds: [StdlibSurfaceOwnerKind],
        interner: StringInterner
    ) -> [StdlibSurfaceSpec] {
        let resolvedName = interner.resolve(memberName)
        return ownerKinds.flatMap { ownerKind in
            StdlibSurfaceSpec.collectionHOFSpecs(ownerKind: ownerKind, memberName: resolvedName)
        }
    }

    // Nil means the Sequence catalog does not own this member's fallback.
    func sequenceCatalogAcceptsFallbackArity(
        memberName: InternedString,
        argCount: Int,
        interner: StringInterner
    ) -> Bool? {
        let specs = stdlibSurfaceSpecsForCollectionFallback(
            memberName: memberName, ownerKinds: [.sequence], interner: interner
        )
        return specs.isEmpty ? nil : specs.contains { $0.arity.accepts(argCount) }
    }

    func stdlibSurfaceSpecForCollectionFallback(
        memberName: InternedString,
        argCount: Int,
        ownerKinds: [StdlibSurfaceOwnerKind],
        interner: StringInterner
    ) -> StdlibSurfaceSpec? {
        stdlibSurfaceSpecsForCollectionFallback(
            memberName: memberName,
            ownerKinds: ownerKinds,
            interner: interner
        )
        .first { $0.arity.accepts(argCount) }
    }

    private func stdlibSurfaceCollectionReturning(_ spec: StdlibSurfaceSpec) -> Bool {
        switch spec.returnStrategy {
        case .destinationArgument, .list, .set, .map, .sequence, .receiver:
            return true
        case .any, .nullableAny, .receiverElement, .nullableReceiverElement,
             .unit, .boolean, .int, .double:
            return false
        }
    }

    func isSetReturningCollectionBinaryMember(
        _ memberName: InternedString,
        interner: StringInterner
    ) -> Bool {
        let knownNames = KnownCompilerNames(interner: interner)
        return knownNames.setReturningCollectionBinaryMembers.contains(memberName)
    }

    func isSupportedCollectionFallbackMember(
        _ memberName: InternedString,
        isIterableReceiver: Bool,
        isListReceiver: Bool,
        isSequenceReceiver: Bool,
        isMapReceiver: Bool,
        isSetReceiver: Bool,
        isMutableCollectionReceiver: Bool,
        isMutableListReceiver: Bool,
        isMutableSetReceiver: Bool = false,
        isMutableMapReceiver: Bool,
        isAddAllArrayArgument: Bool = false,
        isAddAllSequenceArgument: Bool = false,
        isAddAllIterableArgument: Bool = false,
        interner: StringInterner
    ) -> Bool {
        let knownNames = KnownCompilerNames(interner: interner)
        // reversed is not available on Sequence at all.
        if isSequenceReceiver, memberName == knownNames.reversed {
            return false
        }
        // KUU-1413: kotlin.sequences has no reduceRight family (a one-pass
        // Sequence cannot fold from the right), so the legacy collection
        // fallback must not admit these names for a Sequence receiver either.
        if isSequenceReceiver,
           memberName == knownNames.reduceRight
               || memberName == knownNames.reduceRightIndexed
               || memberName == knownNames.reduceRightOrNull
               || memberName == knownNames.reduceRightIndexedOrNull
        {
            return false
        }
        let surfaceOwnerKinds = stdlibSurfaceOwnerKindsForCollectionFallback(
            isIterableReceiver: isIterableReceiver,
            isListReceiver: isListReceiver,
            isSequenceReceiver: isSequenceReceiver,
            isMapReceiver: isMapReceiver,
            isSetReceiver: isSetReceiver
        )
        if !stdlibSurfaceSpecsForCollectionFallback(
            memberName: memberName,
            ownerKinds: surfaceOwnerKinds,
            interner: interner
        ).isEmpty {
            return true
        }
        let collectionMembers = knownNames.collectionMembers
        let listOnlyMembers = knownNames.listOnlyMembers
        let collectionSpecificMembers = knownNames.collectionSpecificMembers
        let mutableListOnlyMembers = knownNames.mutableListOnlyMembers
        let mutableCollectionMembers = knownNames.mutableCollectionMembers
        let mapOnlyMembers = knownNames.mapOnlyMembers
        if listOnlyMembers.contains(memberName) {
            return isListReceiver
        }
        if collectionSpecificMembers.contains(memberName) {
            return isSequenceReceiver || (memberName == knownNames.singleOrNull && (isListReceiver || isSetReceiver))
        }
        if memberName == knownNames.getOrElse {
            return isListReceiver || isMapReceiver
        }
        if memberName == knownNames.elementAtOrElse {
            return isListReceiver
        }
        if memberName == knownNames.minus {
            return isMapReceiver || isListReceiver || isSetReceiver
        }
        if mapOnlyMembers.contains(memberName) {
            return isMapReceiver
        }
        if isSetReturningCollectionBinaryMember(memberName, interner: interner) {
            return isListReceiver || isSetReceiver
        }
        if mutableListOnlyMembers.contains(memberName) {
            return isMutableListReceiver
        }
        if mutableCollectionMembers.contains(memberName) {
            return isMutableListReceiver
                || isMutableSetReceiver
                || (memberName == knownNames.add && isMutableCollectionReceiver)
                || (
                    memberName == knownNames.addAll
                        && isMutableCollectionReceiver
                        && (isAddAllArrayArgument || isAddAllSequenceArgument || isAddAllIterableArgument)
                )
        }
        if memberName == knownNames.getOrPut || memberName == knownNames.putAll {
            return isMutableMapReceiver
        }
        if memberName == knownNames.requireNoNulls {
            return isIterableReceiver || isListReceiver || isSetReceiver || isSequenceReceiver
        }
        // KUU-1362: Map is not an Iterable in Kotlin. Iterable/Collection-only
        // members (filterNotNull, first, fold, distinct, ...) must not be
        // admitted for a Map receiver — they previously bound a result type
        // with no callee and lowered to undefined symbols (LINK-0001).
        if isMapReceiver {
            return knownNames.mapMembers.contains(memberName)
        }
        return collectionMembers.contains(memberName)
    }

    func isCollectionReturningMember(
        _ memberName: InternedString,
        isMapReceiver: Bool,
        isListReceiver: Bool,
        isSetReceiver: Bool,
        interner: StringInterner
    ) -> Bool {
        let knownNames = KnownCompilerNames(interner: interner)
        let surfaceOwnerKinds: [StdlibSurfaceOwnerKind] = if isMapReceiver {
            [.map]
        } else if isSetReceiver {
            [.set]
        } else if isListReceiver {
            [.list]
        } else {
            []
        }
        if let spec = stdlibSurfaceSpecsForCollectionFallback(
            memberName: memberName,
            ownerKinds: surfaceOwnerKinds,
            interner: interner
        ).first {
            return stdlibSurfaceCollectionReturning(spec)
        }

        let collectionReturningMembers = knownNames.collectionReturningMembers
        if memberName == knownNames.plus ||
            memberName == knownNames.minus
        {
            return isMapReceiver
        }
        if isSetReturningCollectionBinaryMember(memberName, interner: interner) {
            return isListReceiver || isSetReceiver
        }
        return collectionReturningMembers.contains(memberName)
    }

    func isValidCollectionFallbackArity(
        _ memberName: InternedString,
        argCount: Int,
        isMapReceiver: Bool,
        isSetReceiver: Bool,
        isSequenceReceiver: Bool,
        isListReceiver: Bool,
        isMutableCollectionReceiver: Bool,
        isMutableMapReceiver: Bool,
        isMutableSetReceiver: Bool = false,
        isMutableListReceiver: Bool,
        isAddAllArrayArgument: Bool = false,
        isAddAllSequenceArgument: Bool = false,
        isAddAllIterableArgument: Bool = false,
        interner: StringInterner
    ) -> Bool {
        let knownNames = KnownCompilerNames(interner: interner)
        let surfaceOwnerKinds = stdlibSurfaceOwnerKindsForCollectionFallback(
            isIterableReceiver: true,
            isListReceiver: true,
            isSequenceReceiver: isSequenceReceiver,
            isMapReceiver: isMapReceiver,
            isSetReceiver: isSetReceiver
        )
        let surfaceSpecs = stdlibSurfaceSpecsForCollectionFallback(
            memberName: memberName,
            ownerKinds: surfaceOwnerKinds,
            interner: interner
        )
        if isSequenceReceiver,
           let acceptsArity = sequenceCatalogAcceptsFallbackArity(
               memberName: memberName, argCount: argCount, interner: interner
           )
        {
            return acceptsArity
        }
        if surfaceSpecs.contains(where: { $0.arity.accepts(argCount) }) {
            return true
        }
        if isSetReturningCollectionBinaryMember(memberName, interner: interner) {
            return (isListReceiver || isSetReceiver) && argCount == 1
        }
        if isMapReceiver, !knownNames.mapMembers.contains(memberName) {
            return false
        }
        switch memberName {
        case knownNames.first where isSequenceReceiver:
            // The synthetic Sequence.first only models the zero-argument
            // overload. Let the declared predicate overload infer its lambda
            // parameter and generic return type through ordinary resolution.
            return argCount == 0
        case knownNames.iterator, knownNames.asSequence,
             knownNames.asIterable,
             knownNames.toList, knownNames.toTypedArray, knownNames.reversed,
            knownNames.asReversed, knownNames.sorted,
             knownNames.distinct, knownNames.withIndex,
             knownNames.min, knownNames.maxOrNull, knownNames.minOrNull, knownNames.sortedDescending,
             knownNames.firstOrNull, knownNames.lastOrNull, knownNames.sort,
             knownNames.toMutableList, knownNames.sum, knownNames.average,
             knownNames.requireNoNulls:
            return argCount == 0
        case knownNames.joinToString:
            return (0 ... 4).contains(argCount)
        case knownNames.shuffled:
            return argCount == 0 || argCount == 1
        case knownNames.unzip, knownNames.eachCount:
            return argCount == 0
        case knownNames.get, knownNames.getOrNull,
             knownNames.containsAll, knownNames.indexOf, knownNames.lastIndexOf, knownNames.indexOfFirst, knownNames.indexOfLast, knownNames.binarySearch,
             knownNames.sortedBy, knownNames.reduce, knownNames.reduceOrNull, knownNames.reduceIndexedOrNull, knownNames.runningReduce, knownNames.runningReduceIndexed, knownNames.take, knownNames.drop,
             knownNames.sortedByDescending, knownNames.sortedWith,
             knownNames.sortBy, knownNames.sortByDescending, knownNames.distinctBy,
             knownNames.maxBy, knownNames.minBy, knownNames.maxByOrNull, knownNames.minByOrNull,
             knownNames.maxOfOrNull, knownNames.minOfOrNull,
             knownNames.maxOf, knownNames.minOf,
             knownNames.maxWith, knownNames.maxWithOrNull,
             knownNames.minWith, knownNames.minWithOrNull,
             knownNames.minusElement:
            if memberName == knownNames.binarySearch {
                return (1...4).contains(argCount)
            }
            return argCount == 1
        case knownNames.binarySearchBy:
            return argCount == 2 || argCount == 3 || argCount == 4
        case knownNames.toCollection, knownNames.filterIsInstanceTo, knownNames.filterNotNullTo:
            return argCount == 1
        case knownNames.reduceTo:
            return argCount == 2
        case knownNames.containsKey:
            return isMapReceiver && argCount == 1
        case knownNames.getValue:
            return isMapReceiver && argCount == 1
        case knownNames.getOrDefault:
            return isMapReceiver && argCount == 2
        case knownNames.getOrElse:
            return argCount == 2
        case knownNames.elementAtOrElse:
            return argCount == 2
        case knownNames.getOrPut:
            return isMutableMapReceiver && argCount == 2
        case knownNames.add, knownNames.addAll, knownNames.remove, knownNames.removeAll,
             knownNames.retainAll:
            return (
                isMutableListReceiver
                    || isMutableSetReceiver
                    || (memberName == knownNames.add && isMutableCollectionReceiver)
                    || (
                        memberName == knownNames.addAll
                            && isMutableCollectionReceiver
                            && (isAddAllArrayArgument || isAddAllSequenceArgument || isAddAllIterableArgument)
                    )
            ) && argCount == 1
        case knownNames.clear:
            return (isMutableListReceiver || isMutableSetReceiver) && argCount == 0
        case knownNames.putAll:
            return isMutableMapReceiver && argCount == 1
        case knownNames.plus:
            return isMapReceiver && argCount == 1
        case knownNames.minus:
            return (isMapReceiver || isListReceiver || isSetReceiver) && argCount == 1
        case knownNames.foldRight, knownNames.foldIndexed, knownNames.foldRightIndexed, knownNames.scan, knownNames.scanIndexed, knownNames.runningFold, knownNames.runningFoldIndexed, knownNames.subList:
            return argCount == 2
        case knownNames.slice:
            return argCount == 1
        case knownNames.reduceRight, knownNames.reduceRightIndexed, knownNames.reduceRightIndexedOrNull, knownNames.reduceRightOrNull, knownNames.reduceIndexed:
            return argCount == 1
        case knownNames.windowed:
            return argCount == 1 || argCount == 2 || argCount == 3 || argCount == 4
        case knownNames.chunked:
            return argCount == 1 || argCount == 2
        case knownNames.count:
            return argCount == 0 || argCount == 1
        default:
            return true
        }
    }

    /// KUU-4318: `containsAll`/`addAll`/`removeAll`/`retainAll` are bound by
    /// the synthetic collection fallback without consulting their real
    /// Collection-parameter signatures, and `add`/`remove`/`contains` bind the
    /// same way without an element-type check. A range expression keeps a
    /// scalar or nominal range type — `IntRange` is `Iterable` but not
    /// `Collection`, and `ClosedFloatingPointRange` is neither — so an
    /// unchecked argument reaches the runtime bridge and crashes with
    /// ClassCastException. Returns false when the single non-lambda argument
    /// cannot conform to any bundled overload shape so regular overload
    /// resolution reports the mismatch like kotlinc.
    func collectionFallbackBulkCallArgumentIsAdmissible(
        memberName: InternedString,
        args: [CallArgument],
        receiverElementType: TypeID,
        isMapReceiver: Bool,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> Bool {
        let knownNames = KnownCompilerNames(interner: ctx.interner)
        let isContainsAll = memberName == knownNames.containsAll
        let isBulkMutation = memberName == knownNames.addAll
            || memberName == knownNames.removeAll
            || memberName == knownNames.retainAll
        let isElementMember = !isMapReceiver
            && (memberName == knownNames.add
                || memberName == knownNames.remove
                || memberName == knownNames.contains)
        guard isContainsAll || isBulkMutation || isElementMember,
              args.count == 1,
              !args[0].isSpread
        else {
            return true
        }
        let argumentExpr = args[0].expr
        if ctx.ast.arena.expr(argumentExpr)?.isLambdaOrCallableRef == true {
            return true
        }
        let sema = ctx.sema
        if sema.bindings.exprTypes[argumentExpr] == nil {
            var argumentCtx = ctx
            argumentCtx.callArgumentExprBeingInferred = argumentExpr
            _ = driver.inferExpr(argumentExpr, ctx: argumentCtx, locals: &locals)
        }
        let inferredArgumentType = sema.bindings.exprTypes[argumentExpr] ?? sema.types.anyType
        let argumentType = sourceLevelRangeArgumentType(
            argumentExpr,
            inferredType: inferredArgumentType,
            ctx: ctx
        )
        let nonNullArgumentType = sema.types.makeNonNullable(argumentType)
        guard nonNullArgumentType != sema.types.anyType,
              !typeContainsErrorType(nonNullArgumentType, sema: sema)
        else {
            return true
        }
        if isElementMember {
            return sema.types.isSubtype(argumentType, receiverElementType)
        }
        var expectedShapeFQNames = [knownNames.kotlinCollectionsCollectionFQName]
        if isBulkMutation {
            expectedShapeFQNames.append(contentsOf: [
                knownNames.kotlinCollectionsIterableFQName,
                knownNames.kotlinArrayFQName,
                knownNames.kotlinSequenceFQName,
            ])
        }
        return expectedShapeFQNames.contains { fqName in
            guard let shapeSymbol = sema.symbols.lookup(fqName: fqName) else {
                return false
            }
            let expectedType = sema.types.make(.classType(ClassType(
                classSymbol: shapeSymbol,
                args: [.out(receiverElementType)],
                nullability: .nonNull
            )))
            return sema.types.isSubtype(argumentType, expectedType)
        }
    }

    /// KUU-4330: Map members admitted by the synthetic fallback
    /// (`contains`/`containsKey`/`containsValue`/`getValue`/`getOrDefault`/
    /// `getOrElse`/`getOrPut`/`putAll`/`plus`/`minus`) are not in
    /// `sourceBackedCollectionMemberNames`, so they bind here before regular
    /// overload resolution without consulting their real `K`/`V` parameter
    /// signatures — `map.containsValue(2..4)` compiled even though kotlinc
    /// rejects it. Validate each non-lambda argument against the key/value
    /// types carried by the receiver's `Map.Entry<K, V>` element type and
    /// return false when an argument provably cannot conform, so the call
    /// falls through to regular resolution which reports the mismatch.
    func collectionFallbackMapCallArgumentsAreAdmissible(
        memberName: InternedString,
        args: [CallArgument],
        receiverElementType: TypeID,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> Bool {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)

        guard [
            knownNames.containsKey, knownNames.containsValue, knownNames.getValue,
            knownNames.getOrDefault, knownNames.getOrElse, knownNames.getOrPut,
            knownNames.putAll, knownNames.plus, knownNames.minus,
        ].contains(memberName) else {
            return true
        }

        guard case let .classType(entryType) = sema.types.kind(
            of: sema.types.makeNonNullable(receiverElementType)
        ), entryType.args.count >= 2 else {
            return true
        }
        func projectedArgument(_ typeArg: TypeArg) -> TypeID {
            switch typeArg {
            case let .invariant(type), let .out(type), let .in(type): type
            case .star: sema.types.anyType
            }
        }
        let keyType = projectedArgument(entryType.args[0])
        let valueType = projectedArgument(entryType.args[1])

        func nominalArgumentType(
            _ fqName: [InternedString],
            arguments: [TypeArg]
        ) -> TypeID? {
            guard let symbol = sema.symbols.lookup(fqName: fqName) else {
                return nil
            }
            return sema.types.make(.classType(ClassType(
                classSymbol: symbol,
                args: arguments,
                nullability: .nonNull
            )))
        }

        let mapArgumentType = nominalArgumentType(
            knownNames.kotlinCollectionsMapFQName,
            arguments: [.out(keyType), .out(valueType)]
        )
        let pairArgumentType: TypeID? = {
            guard let pairSymbol = sema.symbols.lookup(
                fqName: [interner.intern("kotlin"), knownNames.pair]
            ) ?? sema.symbols.lookupByShortName(knownNames.pair).first else {
                return nil
            }
            return sema.types.make(.classType(ClassType(
                classSymbol: pairSymbol,
                args: [.out(keyType), .out(valueType)],
                nullability: .nonNull
            )))
        }()
        let defaultValueFunctionType = sema.types.make(.functionType(FunctionType(
            params: [],
            returnType: valueType,
            isSuspend: false,
            nullability: .nonNull
        )))

        var minusKeyCollectionShapes: [TypeID] = []
        for fqName in [
            knownNames.kotlinCollectionsIterableFQName,
            knownNames.kotlinArrayFQName,
            knownNames.kotlinSequenceFQName,
        ] {
            if let shape = nominalArgumentType(fqName, arguments: [.out(keyType)]) {
                minusKeyCollectionShapes.append(shape)
            }
        }
        var plusPairCollectionShapes: [TypeID] = []
        if let pairArgumentType {
            for fqName in [
                knownNames.kotlinCollectionsIterableFQName,
                knownNames.kotlinSequenceFQName,
                knownNames.kotlinArrayFQName,
            ] {
                if let shape = nominalArgumentType(fqName, arguments: [.out(pairArgumentType)]) {
                    plusPairCollectionShapes.append(shape)
                }
            }
        }
        var plusUnlabeledShapes: [TypeID] = []
        if let pairArgumentType { plusUnlabeledShapes.append(pairArgumentType) }
        if let mapArgumentType { plusUnlabeledShapes.append(mapArgumentType) }
        plusUnlabeledShapes.append(contentsOf: plusPairCollectionShapes)

        func expectationShapes(for argument: CallArgument, position: Int) -> [TypeID] {
            if let label = argument.label {
                switch label {
                case knownNames.keyLabel: return [keyType]
                case knownNames.value where memberName == knownNames.containsValue: return [valueType]
                case knownNames.defaultValueLabel:
                    switch memberName {
                    case knownNames.getOrDefault: return [valueType]
                    case knownNames.getOrElse, knownNames.getOrPut: return [defaultValueFunctionType]
                    default: return []
                    }
                case knownNames.fromLabel where memberName == knownNames.putAll:
                    return mapArgumentType.map { [$0] } ?? []
                case knownNames.keysLabel where memberName == knownNames.minus: return minusKeyCollectionShapes
                case knownNames.pairLabel where memberName == knownNames.plus:
                    return pairArgumentType.map { [$0] } ?? []
                case knownNames.mapMember where memberName == knownNames.plus:
                    return mapArgumentType.map { [$0] } ?? []
                case knownNames.pairsLabel where memberName == knownNames.plus: return plusPairCollectionShapes
                default: return []
                }
            }
            switch (memberName, position) {
            case (knownNames.containsKey, 0), (knownNames.getValue, 0):
                return [keyType]
            case (knownNames.containsValue, 0):
                return [valueType]
            case (knownNames.getOrDefault, 0):
                return [keyType]
            case (knownNames.getOrDefault, 1):
                return [valueType]
            case (knownNames.getOrElse, 0), (knownNames.getOrPut, 0):
                return [keyType]
            case (knownNames.getOrElse, 1), (knownNames.getOrPut, 1):
                return [defaultValueFunctionType]
            case (knownNames.putAll, 0):
                return mapArgumentType.map { [$0] } ?? []
            case (knownNames.minus, 0):
                return [keyType] + minusKeyCollectionShapes
            case (knownNames.plus, 0):
                return plusUnlabeledShapes
            default:
                return []
            }
        }

        for (index, argument) in args.enumerated() {
            guard !argument.isSpread else { continue }
            if ctx.ast.arena.expr(argument.expr)?.isLambdaOrCallableRef == true {
                continue
            }
            let shapes = expectationShapes(for: argument, position: index)
            guard !shapes.isEmpty else { continue }
            let argumentExpr = argument.expr
            // Infer without an expected type: a mismatched literal binds the
            // error type under a foreign expected type and would be skipped
            // below (`getOrDefault(1, 2)` on a `Map<Int, String>`), while
            // plain inference keeps the real argument type for the subtype
            // check. Unsuffixed integer literals adapt through
            // `integerLiteralFitsParameter` instead, like kotlinc's literal
            // typing against the substituted parameter type.
            let inferredArgumentType: TypeID
            if let boundType = sema.bindings.exprTypes[argumentExpr] {
                inferredArgumentType = boundType
            } else {
                var argumentCtx = ctx
                argumentCtx.callArgumentExprBeingInferred = argumentExpr
                inferredArgumentType = driver.inferExpr(
                    argumentExpr,
                    ctx: argumentCtx,
                    locals: &locals
                )
            }
            let argumentType = sourceLevelRangeArgumentType(
                argumentExpr,
                inferredType: inferredArgumentType,
                ctx: ctx
            )
            let nonNullArgumentType = sema.types.makeNonNullable(argumentType)
            guard nonNullArgumentType != sema.types.anyType,
                  !typeContainsErrorType(nonNullArgumentType, sema: sema)
            else {
                continue
            }
            var widenedLiteralType: TypeID?
            let conforms = shapes.contains { expectedType in
                if sema.types.isSubtype(argumentType, expectedType) {
                    return true
                }
                if integerLiteralFitsParameter(
                    argumentExpr,
                    parameterType: expectedType,
                    ctx: ctx
                ) {
                    widenedLiteralType = sema.types.makeNonNullable(expectedType)
                    return true
                }
                return false
            }
            if !conforms {
                return false
            }
            if let widenedLiteralType {
                sema.bindings.bindExprType(argumentExpr, type: widenedLiteralType)
            }
        }
        return true
    }

    /// KUU-4435: `shuffled(random:)` binds synthetically without consulting
    /// its real `kotlin.random.Random` parameter signature, so
    /// `list.shuffled(42)` compiled and reached the runtime bridge with an
    /// Int where a Random object was expected (vtable panic). Validate the
    /// single non-lambda argument against `kotlin.random.Random` and return
    /// false when it provably cannot conform, so the call falls through to
    /// regular overload resolution which reports the mismatch like kotlinc.
    func collectionFallbackShuffledArgumentIsAdmissible(
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> Bool {
        guard args.count == 1, !args[0].isSpread else {
            return true
        }
        let argumentExpr = args[0].expr
        if ctx.ast.arena.expr(argumentExpr)?.isLambdaOrCallableRef == true {
            return true
        }
        let sema = ctx.sema
        let interner = ctx.interner
        if sema.bindings.exprTypes[argumentExpr] == nil {
            var argumentCtx = ctx
            argumentCtx.callArgumentExprBeingInferred = argumentExpr
            _ = driver.inferExpr(argumentExpr, ctx: argumentCtx, locals: &locals)
        }
        let inferredArgumentType = sema.bindings.exprTypes[argumentExpr] ?? sema.types.anyType
        let argumentType = sourceLevelRangeArgumentType(
            argumentExpr,
            inferredType: inferredArgumentType,
            ctx: ctx
        )
        let nonNullArgumentType = sema.types.makeNonNullable(argumentType)
        guard nonNullArgumentType != sema.types.anyType,
              !typeContainsErrorType(nonNullArgumentType, sema: sema)
        else {
            return true
        }
        let randomFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("random"),
            interner.intern("Random"),
        ]
        guard let randomSymbol = sema.symbols.lookup(fqName: randomFQName) else {
            return true
        }
        let randomType = sema.types.make(.classType(ClassType(
            classSymbol: randomSymbol,
            args: [],
            nullability: .nonNull
        )))
        return sema.types.isSubtype(argumentType, randomType)
    }
}
