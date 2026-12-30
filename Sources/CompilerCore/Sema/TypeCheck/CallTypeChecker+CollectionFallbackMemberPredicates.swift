import RuntimeABI

extension CallTypeChecker {
    /// Source-backed List/Set callbacks and Sequence.forEach need ordinary applicability checks for
    /// non-lambda arguments and unusual arities. Keep lambda contextual
    /// inference and the stdlib-free compatibility path separate.
    /// An explicit type list on a receiver-only count must also use the
    /// declared generic receiver constraints rather than HOF result recovery.
    func requiresDeclaredCollectionCallbackShape(
        _ callID: ExprID,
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
        if name == names.count, args.isEmpty {
            guard let (receiver, owner) = nominalReceiver, hasSingleElement,
                  owner.fqName == names.kotlinCollectionsListFQName
                    || isNominalSet || owner.fqName == names.kotlinSequenceFQName
            else { return false }
            switch ctx.ast.arena.expr(callID) {
            case let .memberCall(_, _, typeArgs, _, _), let .safeMemberCall(_, _, typeArgs, _, _):
                guard !typeArgs.isEmpty else { return false }
            default: return false
            }
            let package = Array(owner.fqName.dropLast())
            return sema.symbols.lookupAll(fqName: package + [name]).contains { candidate in
                guard sema.symbols.isSourceBackedSymbol(candidate),
                      !sema.symbols.isSyntheticStubSymbol(candidate),
                      let signature = sema.symbols.functionSignature(for: candidate),
                      signature.typeParameterSymbols.count == 1,
                      signature.parameterTypes.isEmpty,
                      let declaredReceiver = signature.receiverType,
                      let declaredClass = resolveClassType(declaredReceiver, sema: sema)
                else { return false }
                return receiver.classSymbol == declaredClass.classSymbol
                    || sema.types.isNominalSubtypeSymbol(receiver.classSymbol, of: declaredClass.classSymbol)
            }
        }
        guard ReceiverClassifier(sema: sema, interner: interner).isConcreteListLikeType(receiverType)
            || isNominalSet || isNominalSequenceForEach || isNominalCollectionForEach || isNominalMutableSet
        else { return false }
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
        isBridgeableAddAllArgument: Bool = false,
        interner: StringInterner
    ) -> Bool {
        let knownNames = KnownCompilerNames(interner: interner)
        // These Sequence APIs are declared extensions with no bootstrap ABI.
        // Legacy recovery would fabricate them without a visible declaration.
        if isSequenceReceiver,
           memberName == knownNames.elementAtOrNull
               || memberName == knownNames.windowed
               || memberName == knownNames.chunked
        {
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
        let collectionSpecificMembers = knownNames.collectionSpecificMembers
        let mutableListOnlyMembers = knownNames.mutableListOnlyMembers
        let mutableCollectionMembers = knownNames.mutableCollectionMembers
        if collectionSpecificMembers.contains(memberName) {
            return isSequenceReceiver || (memberName == knownNames.singleOrNull && (isListReceiver || isSetReceiver))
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
                        && isBridgeableAddAllArgument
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
            return false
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
        isBridgeableAddAllArgument: Bool = false,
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
        if isMapReceiver {
            return false
        }
        switch memberName {
        case knownNames.first where isSequenceReceiver:
            // The synthetic Sequence.first only models the zero-argument
            // overload. Let the declared predicate overload infer its lambda
            // parameter and generic return type through ordinary resolution.
            return argCount == 0
        case knownNames.iterator, knownNames.asSequence,
             knownNames.toList,
            knownNames.sorted,
             knownNames.min, knownNames.maxOrNull, knownNames.minOrNull, knownNames.sortedDescending,
             knownNames.firstOrNull, knownNames.lastOrNull,
             knownNames.toMutableList,
             knownNames.requireNoNulls:
            return argCount == 0
        case knownNames.shuffled:
            return argCount == 0 || argCount == 1
        case knownNames.unzip:
            return argCount == 0
        case knownNames.containsAll, knownNames.indexOf, knownNames.lastIndexOf, knownNames.indexOfFirst, knownNames.indexOfLast,
             knownNames.sortedBy, knownNames.reduce, knownNames.reduceOrNull, knownNames.reduceIndexedOrNull,
             knownNames.sortedByDescending, knownNames.sortedWith,
             knownNames.sortBy, knownNames.sortByDescending:
            return argCount == 1
        case knownNames.toCollection:
            return argCount == 1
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
                            && isBridgeableAddAllArgument
                    )
            ) && argCount == 1
        case knownNames.clear:
            return (isMutableListReceiver || isMutableSetReceiver) && argCount == 0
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

    /// nil means the existing fallback cannot establish conformance from this argument.
    private func checkableCollectionFallbackArgumentType(
        _ argumentExpr: ExprID,
        sema: SemaModule,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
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
            return nil
        }
        return argumentType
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
                || memberName == knownNames.remove)
        guard isContainsAll || isBulkMutation || isElementMember,
              args.count == 1,
              !args[0].isSpread
        else {
            return true
        }
        let argumentExpr = args[0].expr
        if ctx.ast.arena.expr(argumentExpr)?.isLambdaOrCallableRef == true {
            // Unlike the mutation overloads, containsAll has no predicate
            // overload in the retained collection-value contract.
            return !isContainsAll
        }
        let sema = ctx.sema
        guard let argumentType = checkableCollectionFallbackArgumentType(
            argumentExpr, sema: sema, ctx: ctx, locals: &locals
        ) else { return true }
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

    /// KUU-4435: `shuffled(random:)` binds synthetically without consulting
    /// its real `kotlin.random.Random` parameter signature, so
    /// `list.shuffled(42)` compiled and reached the runtime bridge with an
    /// Int where a Random object was expected (vtable panic). Validate the
    /// single non-lambda argument against `kotlin.random.Random` and return
    /// false when it provably cannot conform, so the call falls through to
    /// regular overload resolution which reports the mismatch like kotlinc.
    func collectionFallbackShuffledArgumentIsAdmissible(
        callID: ExprID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> Bool {
        guard args.count == 1, let argument = args.first else {
            return true
        }
        let sema = ctx.sema
        let interner = ctx.interner
        if argument.label != nil || argument.isSpread {
            guard let callRange = ctx.ast.arena.exprRange(callID),
                  case .success = OverloadResolver.mapArgumentShape(
                      names: [interner.intern("random")], hasDefaults: [false], isVararg: [false],
                      isCallableParameter: { _ in false },
                      callArgs: [CallArg.source(
                          argument, type: sema.bindings.exprType(for: argument.expr) ?? sema.types.anyType,
                          callRange: callRange, ast: ctx.ast
                      )],
                      isCallableArgument: { _ in false }
                  )
            else { return false }
        }
        let argumentExpr = argument.expr
        // A lambda/reference is not a Random object. Let an actual ordinary
        // callable overload, rather than the retained Random ABI, own it.
        if ctx.ast.arena.expr(argumentExpr)?.isLambdaOrCallableRef == true {
            return false
        }
        guard let argumentType = checkableCollectionFallbackArgumentType(
            argumentExpr, sema: sema, ctx: ctx, locals: &locals
        ) else { return true }
        let randomFQName: [InternedString] = [
            interner.intern("kotlin"), interner.intern("random"), interner.intern("Random"),
        ]
        guard let randomSymbol = sema.symbols.lookup(fqName: randomFQName) else {
            // Without even the nominal declaration, a known value cannot
            // supply the Random receiver. Preserve bottom/error recovery.
            return argumentType == sema.types.nothingType
        }
        let randomType = sema.types.make(.classType(ClassType(
            classSymbol: randomSymbol,
            args: [],
            nullability: .nonNull
        )))
        return sema.types.isSubtype(argumentType, randomType)
    }

    /// The retained Sequence positional bridge has the same declared slot
    /// contract as elementAtOrElse. Only reject provably invalid operands;
    /// contextual callbacks and unconstrained result inference remain ordinary
    /// declaration work rather than a second solver in the bootstrap path.
    func collectionFallbackSequenceElementAtOrElseArgumentsAreAdmissible(
        callID: ExprID, args: [CallArgument], expectedType: TypeID?,
        ctx: TypeInferenceContext, locals: inout LocalBindings
    ) -> Bool {
        let sema = ctx.sema
        guard args.count == 2, let range = ctx.ast.arena.exprRange(callID),
              !args.contains(where: \.isSpread)
        else { return false }
        let callArgs = args.map {
            CallArg.source($0, type: sema.bindings.exprType(for: $0.expr) ?? sema.types.anyType,
                           callRange: range, ast: ctx.ast)
        }
        guard case let .success(mapping) = OverloadResolver.mapArgumentShape(
            names: [ctx.interner.intern("index"), ctx.interner.intern("defaultValue")],
            hasDefaults: [false, false], isVararg: [false, false],
            isCallableParameter: { $0 == 1 }, callArgs: callArgs,
            isCallableArgument: { index in
                let arg = callArgs[index]
                return arg.isLambdaLiteral || arg.isCallableReference
                    || sema.types.uniqueStructuralFunctionType(for: arg.type) != nil
                    || sema.types.nominalFunctionType(for: arg.type) != nil
            }
        ), let index = mapping.parameterMapping.first(where: { $0.value == 0 })?.key,
           let callback = mapping.parameterMapping.first(where: { $0.value == 1 })?.key
        else { return false }
        let indexExpr = args[index].expr
        if ctx.ast.arena.expr(indexExpr)?.isLambdaOrCallableRef == true { return false }
        if let indexType = checkableCollectionFallbackArgumentType(indexExpr, sema: sema, ctx: ctx, locals: &locals),
           !sema.types.isSubtype(indexType, sema.types.intType) {
            return false
        }
        let callbackExpr = args[callback].expr
        if ctx.ast.arena.expr(callbackExpr)?.isLambdaOrCallableRef == true { return true }
        guard let callbackType = checkableCollectionFallbackArgumentType(callbackExpr, sema: sema, ctx: ctx, locals: &locals)
        else { return true }
        if callbackType == sema.types.nothingType { return true }
        guard sema.types.nullability(of: callbackType) == .nonNull,
              let function = sema.types.uniqueStructuralFunctionType(for: callbackType)
                  ?? sema.types.nominalFunctionType(for: callbackType),
              !function.isSuspend, function.receiver == nil, function.contextReceivers.isEmpty,
              function.params.count == 1, sema.types.isSubtype(sema.types.intType, function.params[0])
        else { return false }
        if let expectedType, expectedType != sema.types.unitType,
           !sema.types.typeContainsAnyTypeParamIncludingCaptured(expectedType),
           !typeContainsErrorType(expectedType, sema: sema),
           !sema.types.isSubtype(function.returnType, expectedType) {
            return false
        }
        return true
    }

    /// Typed reduction values or explicit S/T callbacks must preserve the
    /// declared accumulator constraints. Unusual arity and direct nullable
    /// Sequence receivers belong to ordinary applicability, including lexical overloads.
    func requiresDeclaredReductionValue(
        _ callID: ExprID, named name: InternedString, args: [CallArgument], receiverType: TypeID,
        ctx: TypeInferenceContext, allowsImplicitSequenceCallback: Bool = false
    ) -> Bool {
        let sema = ctx.sema
        let names = KnownCompilerNames(interner: ctx.interner)
        guard name == names.reduce || name == names.reduceOrNull
                || name == names.reduceIndexed || name == names.reduceIndexedOrNull
        else { return false }
        // The legacy callback path projects receivers to a non-null nominal
        // Sequence. A direct nullable receiver must instead be checked by the
        // ordinary resolver when the real declaration is available.
        let directNullableSequenceReceiver: Bool = {
            guard case .memberCall = ctx.ast.arena.expr(callID),
                  sema.types.nullability(of: receiverType) == .nullable,
                  let (_, owner) = resolveClassTypeSymbol(sema.types.makeNonNullable(receiverType), sema: sema)
            else { return false }
            return owner.fqName == names.kotlinSequenceFQName
        }()
        var callbackTypeArgumentCount: Int? = nil
        if args.count == 1, !directNullableSequenceReceiver {
            switch ctx.ast.arena.expr(args[0].expr) {
            case .nameRef, .intLiteral, .boolLiteral:
                break
            default:
                guard ctx.ast.arena.expr(args[0].expr)?.isLambdaOrCallableRef == true else { return false }
                switch ctx.ast.arena.expr(callID) {
                case let .memberCall(_, _, typeArgs, _, _), let .safeMemberCall(_, _, typeArgs, _, _):
                    guard !typeArgs.isEmpty || allowsImplicitSequenceCallback else { return false }
                    callbackTypeArgumentCount = typeArgs.count
                default:
                    return false
                }
            }
        }
        guard let (receiver, owner) = resolveClassTypeSymbol(sema.types.makeNonNullable(receiverType), sema: sema),
              receiver.args.count == 1
        else { return false }
        // Only the late fallback caller may request implicit Sequence
        // callbacks; no implicit non-Sequence wrapper admission changes.
        if callbackTypeArgumentCount == 0, owner.fqName != names.kotlinSequenceFQName {
            return false
        }
        // Preserve the legacy one-type wrapper lane only when an actual
        // bundled declaration still describes it for this nominal receiver.
        // A project extension is not authority for library compatibility.
        if callbackTypeArgumentCount == 1,
           owner.fqName != names.kotlinSequenceFQName,
           sema.symbols.lookupAll(fqName: names.kotlinCollectionsPackage + [name]).contains(where: { candidate in
               guard sema.symbols.isSourceBackedSymbol(candidate),
                     !sema.symbols.isSyntheticStubSymbol(candidate),
                     let symbol = sema.symbols.symbol(candidate),
                     let signature = sema.symbols.functionSignature(for: candidate),
                     signature.typeParameterSymbols.count == 1,
                     let elementParameter = signature.typeParameterSymbols.first,
                     signature.parameterTypes.count == 1,
                     case .functionType = sema.types.kind(of: signature.parameterTypes[0]),
                     let declaredReceiver = signature.receiverType,
                     let declaredClass = resolveClassType(declaredReceiver, sema: sema),
                     declaredClass.args.count == 1,
                     sema.types.typeContainsTypeParam(declaredReceiver, symbol: elementParameter)
               else { return false }
               let bundledSource = symbol.declSite.map {
                   driver.sourceManager?.hasBundledDeclarationAuthority(for: $0.start.file) == true
               } == true
               guard bundledSource || sema.symbols.isImportedStdlibSymbol(candidate) else { return false }
               return receiver.classSymbol == declaredClass.classSymbol
                   || sema.types.isNominalSubtypeSymbol(receiver.classSymbol, of: declaredClass.classSymbol)
           })
        {
            return false
        }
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
                  callbackTypeArgumentCount == nil || signature.typeParameterSymbols.count == 2,
                  signature.parameterTypes.count == 1,
                  case .functionType = sema.types.kind(of: signature.parameterTypes[0])
            else { return false }
            return true
        }
    }
}
