import RuntimeABI

extension CallTypeChecker {
    /// Source-backed List/Set callbacks and Sequence.forEach need ordinary applicability checks for
    /// non-lambda arguments and unusual arities. Keep lambda contextual
    /// inference and the stdlib-free compatibility path separate.
    func requiresDeclaredCollectionCallbackShape(
        named name: InternedString,
        args: [CallArgument],
        receiverType: TypeID,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        let interner = ctx.interner
        let names = KnownCompilerNames(interner: interner)
        guard name == names.count || name == names.forEach else { return false }
        let nominalReceiver = resolveClassTypeSymbol(sema.types.makeNonNullable(receiverType), sema: sema)
        let hasSingleElement = nominalReceiver?.classType.args.count == 1
        let isNominalSet = hasSingleElement && nominalReceiver?.symbol.fqName == names.kotlinCollectionsSetFQName
        let isNominalSequenceForEach = name == names.forEach && hasSingleElement
            && nominalReceiver?.symbol.fqName == names.kotlinSequenceFQName
        let isNominalCollectionForEach = name == names.forEach && hasSingleElement
            && (nominalReceiver?.symbol.fqName == names.kotlinCollectionsCollectionFQName
                || nominalReceiver?.symbol.fqName == names.kotlinCollectionsMutableCollectionFQName)
        let isNominalMutableSet = hasSingleElement && nominalReceiver?.symbol.fqName == names.kotlinCollectionsMutableSetFQName
        guard ReceiverClassifier(sema: sema, interner: interner).isConcreteListLikeType(receiverType)
            || isNominalSet || isNominalSequenceForEach || isNominalCollectionForEach || isNominalMutableSet
        else { return false }
        if name == names.count, args.isEmpty { return false }
        if args.count == 1,
           ctx.ast.arena.expr(args[0].expr)?.isLambdaOrCallableRef == true
        {
            return false
        }
        // Collection<T> and MutableCollection<T> inherit Iterable.forEach; MutableSet<T> inherits
        // Set callback declarations. Let actual declarations decide non-contextual
        // callbacks and unusual arities, as for Sequence.
        if isNominalSequenceForEach || isNominalCollectionForEach || isNominalMutableSet {
            let declaredOwner = if isNominalSequenceForEach {
                names.kotlinSequenceFQName
            } else if isNominalMutableSet {
                names.kotlinCollectionsSetFQName
            } else {
                names.kotlinCollectionsIterableFQName
            }
            return sema.symbols.lookupAll(fqName: Array(declaredOwner.dropLast()) + [name]).contains { candidate in
                guard sema.symbols.isSourceBackedSymbol(candidate),
                      !sema.symbols.isSyntheticStubSymbol(candidate),
                      let signature = sema.symbols.functionSignature(for: candidate),
                      let receiver = signature.receiverType,
                      resolveClassTypeSymbol(receiver, sema: sema)?.symbol.fqName == declaredOwner,
                      signature.parameterTypes.count == 1,
                      case .functionType = sema.types.kind(of: signature.parameterTypes[0])
                else { return false }
                return true
            }
        }
        return sema.symbols.lookupAll(fqName: [
            interner.intern("kotlin"), interner.intern("collections"), name,
        ]).contains { sema.symbols.isSourceBackedSymbol($0) }
    }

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

    /// Named Sequence.foldIndexed operations have enough information for
    /// the declared accumulator constraints to resolve without HOF inference.
    func requiresDeclaredSequenceIndexedFoldValue(
        named name: InternedString, args: [CallArgument], receiverType: TypeID,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        let names = KnownCompilerNames(interner: ctx.interner)
        guard name == names.foldIndexed, args.count == 2,
              case .nameRef = ctx.ast.arena.expr(args[1].expr),
              let (receiver, owner) = resolveClassTypeSymbol(sema.types.makeNonNullable(receiverType), sema: sema),
              receiver.args.count == 1, owner.fqName == names.kotlinSequenceFQName
        else { return false }
        return sema.symbols.lookupAll(fqName: Array(names.kotlinSequenceFQName.dropLast()) + [name]).contains { candidate in
            guard sema.symbols.isSourceBackedSymbol(candidate),
                  !sema.symbols.isSyntheticStubSymbol(candidate),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let receiver = signature.receiverType,
                  resolveClassTypeSymbol(receiver, sema: sema)?.symbol.fqName == names.kotlinSequenceFQName,
                  signature.parameterTypes.count == 2,
                  case .functionType = sema.types.kind(of: signature.parameterTypes[1])
            else { return false }
            return true
        }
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

    func isSupportedCollectionFallbackMember(
        _ memberName: InternedString,
        isIterableReceiver: Bool,
        isNominalIterableReceiver: Bool,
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
        // Sequence.elementAtOrNull is a declared extension, not a compiler
        // primitive. Legacy recovery would fabricate the API in stdlib-free
        // contexts and can shadow visible extensions or erase argument checks.
        if isSequenceReceiver, memberName == knownNames.elementAtOrNull {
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
        if memberName == knownNames.minus {
            return isListReceiver || isSetReceiver
        }
        if mapOnlyMembers.contains(memberName) {
            return isMapReceiver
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
        if memberName == knownNames.requireNoNulls {
            return !isMapReceiver && (isNominalIterableReceiver || isListReceiver || isSetReceiver || isSequenceReceiver)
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
             knownNames.toList,
            knownNames.asReversed, knownNames.sorted,
             knownNames.min, knownNames.maxOrNull, knownNames.minOrNull, knownNames.sortedDescending,
             knownNames.firstOrNull, knownNames.lastOrNull,
             knownNames.toMutableList,
             knownNames.requireNoNulls:
            return argCount == 0
        case knownNames.joinToString:
            return (0 ... 4).contains(argCount)
        case knownNames.shuffled:
            return argCount == 0 || argCount == 1
        case knownNames.unzip, knownNames.eachCount:
            return argCount == 0
        case knownNames.get,
             knownNames.containsAll, knownNames.indexOf, knownNames.lastIndexOf, knownNames.indexOfFirst, knownNames.indexOfLast,
             knownNames.sortedBy, knownNames.reduce, knownNames.reduceOrNull, knownNames.reduceIndexedOrNull,
             knownNames.sortedByDescending, knownNames.sortedWith,
             knownNames.sortBy, knownNames.sortByDescending,
             knownNames.maxBy, knownNames.minBy, knownNames.maxByOrNull, knownNames.minByOrNull,
             knownNames.maxOfOrNull, knownNames.minOfOrNull,
             knownNames.maxOf, knownNames.minOf,
             knownNames.maxWith, knownNames.maxWithOrNull,
             knownNames.minWith, knownNames.minWithOrNull:
            return argCount == 1
        case knownNames.toCollection:
            return argCount == 1
        case knownNames.reduceTo:
            return argCount == 2
        case knownNames.getValue:
            return isMapReceiver && argCount == 1
        case knownNames.getOrElse:
            return argCount == 2
        case knownNames.elementAtOrElse:
            return argCount == 2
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
        case knownNames.minus:
            return (isListReceiver || isSetReceiver) && argCount == 1
        case knownNames.reduceIndexed:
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
    /// (`contains`/`containsValue`/`getValue`/`putAll`) are not in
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
            knownNames.containsValue, knownNames.getValue,
            knownNames.putAll,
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

        func expectationShapes(for argument: CallArgument, position: Int) -> [TypeID] {
            if let label = argument.label {
                switch label {
                case knownNames.keyLabel: return [keyType]
                case knownNames.value where memberName == knownNames.containsValue: return [valueType]
                case knownNames.fromLabel where memberName == knownNames.putAll:
                    return mapArgumentType.map { [$0] } ?? []
                default: return []
                }
            }
            switch (memberName, position) {
            case (knownNames.getValue, 0):
                return [keyType]
            case (knownNames.containsValue, 0):
                return [valueType]
            case (knownNames.putAll, 0):
                return mapArgumentType.map { [$0] } ?? []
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
            // below (for example, `containsValue(2..4)` on a `Map<Int, String>`), while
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

    /// Typed named reduction values must preserve the declared S/T accumulator
    /// constraints instead of replacing S with the receiver element type.
    func requiresDeclaredReductionValue(
        named name: InternedString, args: [CallArgument], receiverType: TypeID,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        let names = KnownCompilerNames(interner: ctx.interner)
        guard name == names.reduce || name == names.reduceOrNull
                || name == names.reduceIndexed || name == names.reduceIndexedOrNull,
              args.count == 1, case .nameRef = ctx.ast.arena.expr(args[0].expr),
              let (receiver, owner) = resolveClassTypeSymbol(sema.types.makeNonNullable(receiverType), sema: sema),
              receiver.args.count == 1
        else { return false }
        let requiredReceiver: [InternedString]
        if owner.fqName == names.kotlinSequenceFQName {
            requiredReceiver = names.kotlinSequenceFQName
        } else if let collection = sema.symbols.lookupNominal(fqName: names.kotlinCollectionsCollectionFQName),
                  receiver.classSymbol == collection || sema.types.isNominalSubtypeSymbol(receiver.classSymbol, of: collection)
        {
            // All left-reduction collection receivers inherit the generic Iterable
            // accumulator contract; ordinary resolution selects any more specific
            // applicable overload. Right reductions are not part of this gate.
            requiredReceiver = names.kotlinCollectionsIterableFQName
        } else {
            return false
        }
        return sema.symbols.lookupAll(fqName: Array(requiredReceiver.dropLast()) + [name]).contains { candidate in
            guard sema.symbols.isSourceBackedSymbol(candidate),
                  !sema.symbols.isSyntheticStubSymbol(candidate),
                  let signature = sema.symbols.functionSignature(for: candidate),
                  let receiver = signature.receiverType,
                  resolveClassTypeSymbol(receiver, sema: sema)?.symbol.fqName == requiredReceiver,
                  signature.parameterTypes.count == 1,
                  case .functionType = sema.types.kind(of: signature.parameterTypes[0])
            else { return false }
            return true
        }
    }
}
