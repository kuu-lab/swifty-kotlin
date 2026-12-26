// swiftlint:disable file_length

extension CallLowerer {
    /// Attribute the receiver-only terminal names to the same runtime
    /// when reached through generic unresolved lookup. That fallback also
    /// handles the pre-existing predicate-shaped routing.
    private func sequenceTerminalCompatibilityRuntimeCallee(
        memberName: InternedString,
        useIterableFallback: @autoclosure () -> Bool,
        interner: StringInterner
    ) -> InternedString? {
        switch memberName {
        case interner.intern("requireNoNulls"): interner.intern("kk_sequence_requireNoNulls")
        case interner.intern("firstOrNull"): interner.intern("kk_sequence_firstOrNull")
        case interner.intern("count"): interner.intern("kk_sequence_count")
        case interner.intern("toSortedSet"): interner.intern("kk_sequence_toSortedSet")
        default: nil
        }
    }

    /// These compatibility routes use the ordinary member emitter's ABI.
    /// That emitter splits search callbacks and supplies the no-predicate
    /// sentinel for any()/none(). Iterable-specific links remain separate.
    private func sequenceMemberCompatibilityRuntimeCallee(
        memberName: InternedString,
        sourceArgumentCount: Int,
        useIterableFallback: @autoclosure () -> Bool,
        interner: StringInterner
    ) -> InternedString? {
        switch sourceArgumentCount {
        case 0:
            return switch memberName {
            case interner.intern("constrainOnce"): interner.intern("kk_sequence_constrainOnce")
            case interner.intern("sorted"): interner.intern("kk_sequence_sorted")
            case interner.intern("sortedDescending"): interner.intern("kk_sequence_sortedDescending")
            case interner.intern("filterNotNull"): interner.intern("kk_sequence_filterNotNull")
            case interner.intern("toHashSet"): interner.intern("kk_sequence_toHashSet")
            case interner.intern("shuffled"): interner.intern("kk_sequence_shuffled")
            case interner.intern("any"): interner.intern("kk_sequence_any")
            case interner.intern("none"): interner.intern("kk_sequence_none")
            case interner.intern("unzip"): interner.intern("kk_sequence_unzip")
            case interner.intern("toMutableList"):
                interner.intern(useIterableFallback() ? "__kk_collection_toMutableList" : "kk_sequence_toMutableList")
            default:
                sequenceTerminalCompatibilityRuntimeCallee(
                    memberName: memberName, useIterableFallback: useIterableFallback(), interner: interner
                )
            }
        case 1:
            return switch memberName {
            // Random is a value argument, not a collection HOF callback.
            case interner.intern("shuffled"): interner.intern("kk_sequence_shuffled_random")
            case interner.intern("contains"): interner.intern("kk_sequence_contains")
            case interner.intern("indexOfLast"): interner.intern("kk_sequence_indexOfLast")
            case interner.intern("indexOfFirst"): interner.intern("kk_sequence_indexOfFirst")
            case interner.intern("indexOf"): interner.intern("kk_sequence_indexOf")
            case interner.intern("lastIndexOf"): interner.intern("kk_sequence_lastIndexOf")
            case interner.intern("reduce"): interner.intern("kk_sequence_reduce")
            case interner.intern("reduceOrNull"): interner.intern("kk_sequence_reduceOrNull")
            case interner.intern("filter"): interner.intern("kk_sequence_filter")
            case interner.intern("flatMap"): interner.intern("kk_sequence_flatMap")
            case interner.intern("flatMapIndexed"): interner.intern("kk_sequence_flatMapIndexed")
            case interner.intern("sortedBy"): interner.intern("kk_sequence_sortedBy")
            case interner.intern("sortedByDescending"): interner.intern("kk_sequence_sortedByDescending")
            case interner.intern("elementAtOrNull"): interner.intern("kk_sequence_elementAtOrNull")
            case interner.intern("plusElement"): interner.intern("kk_sequence_plus_element")
            case interner.intern("minus"), interner.intern("minusElement"): interner.intern("kk_sequence_minus")
            default: nil
            }
        default:
            return nil
        }
    }

    /// The right-fold ABI is an Iterable compatibility implementation, not
    /// an operation on Kotlin Sequence (which can be one-pass or infinite).
    /// Never fabricate it for a nominal or bounded Sequence receiver.
    func rightReductionCompatibilityRuntimeCallee(
        memberName: InternedString,
        sourceArgumentCount: Int,
        isSequenceReceiver: Bool,
        interner: StringInterner
    ) -> InternedString? {
        guard !isSequenceReceiver, sourceArgumentCount == 1 else { return nil }
        return switch memberName {
        case interner.intern("reduceRight"): interner.intern("kk_sequence_reduceRight")
        case interner.intern("reduceRightIndexed"): interner.intern("kk_sequence_reduceRightIndexed")
        case interner.intern("reduceRightOrNull"): interner.intern("kk_sequence_reduceRightOrNull")
        case interner.intern("reduceRightIndexedOrNull"): interner.intern("kk_sequence_reduceRightIndexedOrNull")
        default: nil
        }
    }

    /// Shared receiver classification for the compatibility operations.
    /// Resolved source declarations keep their normal binding.
    func sequenceMemberCompatibilityCallee(
        memberName: InternedString,
        receiverExpr: ExprID,
        receiverType: TypeID,
        sourceArgumentCount: Int,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        if isSequenceLikeType(nonNullReceiverType, sema: sema, interner: interner),
           memberName == interner.intern("flatMap") || memberName == interner.intern("flatMapIndexed") {
            // No unresolved static Sequence fallback; preserve the selected declaration.
            // Iterable compatibility is intentionally unchanged.
            return nil
        }
        func useIterableFallback(_ nonNullType: TypeID) -> Bool {
            (sema.bindings.isCollectionExpr(receiverExpr)
                || isIterableOrCollectionInterfaceType(nonNullType, sema: sema, interner: interner))
                && !isConcreteCollectionLikeType(nonNullType, sema: sema, interner: interner)
        }
        guard let runtimeCallee = sequenceMemberCompatibilityRuntimeCallee(
            memberName: memberName, sourceArgumentCount: sourceArgumentCount,
            useIterableFallback: useIterableFallback(sema.types.makeNonNullable(receiverType)),
            interner: interner
        ) else { return nil }
        let nonNullType = sema.types.makeNonNullable(receiverType)
        let iterableFallback = useIterableFallback(nonNullType)
        guard isSequenceLikeType(nonNullType, sema: sema, interner: interner) || iterableFallback
        else { return nil }
        return runtimeCallee
    }

    func runtimeBackedULongProgressionMemberCallee(
        memberName: InternedString,
        receiverType: TypeID,
        chosenCallee: SymbolID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        guard let (_, symbol) = resolveClassTypeSymbol(
            sema.types.makeNonNullable(receiverType), sema: sema
        ) else {
            return nil
        }
        let knownNames = KnownCompilerNames(interner: interner)
        guard symbol.fqName == knownNames.kotlinRangesULongRangeFQName
                || symbol.fqName == knownNames.kotlinRangesULongProgressionFQName
        else {
            return nil
        }
        // A real extension selected in lexical scope is not an opaque
        // progression's nominal member, even if it has the same name.
        if let chosenCallee,
           let declaration = sema.symbols.symbol(chosenCallee),
           sema.symbols.isSourceBackedSymbol(chosenCallee),
           !sema.symbols.isSyntheticStubSymbol(chosenCallee),
           sema.symbols.functionSignature(for: chosenCallee)?.receiverType != nil,
           !declaration.fqName.starts(with: knownNames.kotlinRangesPackage)
        {
            let owner = sema.symbols.parentSymbol(for: chosenCallee).flatMap(sema.symbols.symbol)
            let ownsNominalMember = owner.map {
                $0.kind != .package && $0.fqName + [declaration.name] == declaration.fqName
            } ?? false
            if !ownsNominalMember || sema.symbols.memberExtensionOwnerSymbol(for: chosenCallee) != nil {
                return nil
            }
        }
        switch memberName {
        case knownNames.equals: return interner.intern("kk_any_member_equals")
        case knownNames.hashCode: return interner.intern("kk_any_member_hashCode")
        case knownNames.toString: return interner.intern("kk_any_member_to_string")
        case knownNames.iterator: return interner.intern("__kk_ulong_range_iterator")
        default: return nil
        }
    }

    func isSourceBackedHashSetType(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        let knownNames = KnownCompilerNames(interner: interner)
        guard let (_, symbol) = resolveClassTypeSymbol(
            sema.types.makeNonNullable(receiverType), sema: sema
        ) else {
            return false
        }
        return symbol.fqName == knownNames.kotlinCollectionsHashSetFQName
    }

    /// HashSet is source-backed for its nominal API, but its instances are
    /// RuntimeSetBox values without a Kotlin vtable. Keep the mutating,
    /// membership, and `Any`-override operations on their runtime ABI entry
    /// points instead of the inherited AbstractCollection/AbstractMutableSet
    /// bodies, which would dispatch through a vtable the RuntimeSetBox
    /// receiver does not have (KSWIFTK-RUNTIME-0001 vtable lookup panic).
    func runtimeBackedSetMemberCallee(
        memberName: InternedString,
        receiverType: TypeID,
        chosenCallee: SymbolID? = nil,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        let knownNames = KnownCompilerNames(interner: interner)
        // The runtime table implements stdlib Set contracts, not a source
        // extension selected by overload resolution in a user scope.
        if let chosenCallee,
           let declaration = sema.symbols.symbol(chosenCallee),
           declaration.kind == .function,
           sema.symbols.isSourceBackedSymbol(chosenCallee),
           !sema.symbols.isSyntheticStubSymbol(chosenCallee),
           sema.symbols.functionSignature(for: chosenCallee)?.receiverType != nil,
           !declaration.fqName.starts(with: knownNames.kotlinCollectionsPackage)
        {
            return nil
        }
        if isSourceBackedHashSetType(nonNullReceiverType, sema: sema, interner: interner) {
            switch memberName {
            case knownNames.equals:
                return interner.intern("kk_any_member_equals")
            case knownNames.hashCode:
                return interner.intern("kk_any_member_hashCode")
            case knownNames.toString:
                return interner.intern("__kk_set_to_string")
            default:
                break
            }
        }
        if memberName == knownNames.contains,
           isSetLikeType(nonNullReceiverType, sema: sema, interner: interner)
        {
            return interner.intern("__kk_set_contains")
        }
        if isMutableSetLikeType(nonNullReceiverType, sema: sema, interner: interner) {
            let plusAssignName = interner.intern("plusAssign")
            let minusAssignName = interner.intern("minusAssign")
            switch memberName {
            case knownNames.add:
                return interner.intern("__kk_mutable_set_add")
            case knownNames.remove:
                return interner.intern("__kk_mutable_set_remove")
            case knownNames.clear:
                return interner.intern("__kk_mutable_set_clear")
            case knownNames.addAll, plusAssignName, knownNames.removeAll, minusAssignName, knownNames.retainAll:
                return mutableSetBulkMutationCallee(
                    memberName: memberName,
                    chosenCallee: chosenCallee,
                    sema: sema,
                    interner: interner
                )
            default:
                break
            }
        }
        return nil
    }

    private func mutableSetBulkMutationCallee(
        memberName: InternedString,
        chosenCallee: SymbolID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        let parameterType = chosenCallee.flatMap { symbol in
            sema.symbols.functionSignature(for: symbol)?.parameterTypes.first
        }
        let knownNames = KnownCompilerNames(interner: interner)
        let plusAssignName = interner.intern("plusAssign")
        let minusAssignName = interner.intern("minusAssign")
        let parameterName = parameterType.flatMap { type in
            resolveClassTypeSymbol(sema.types.makeNonNullable(type), sema: sema)
                .map { $0.symbol.name }
        }
        // KUU-2154: source extension bodies own Iterable/Sequence/Array
        // traversal and throwing mutation dispatch. Do not rewrite them to
        // native-only bridges.
        if memberName == knownNames.addAll || memberName == knownNames.removeAll || memberName == knownNames.retainAll,
           parameterName == knownNames.iterable || parameterName == knownNames.sequence || parameterName == knownNames.array,
           let chosenCallee,
           sema.symbols.isSourceBackedSymbol(chosenCallee)
        {
            return nil
        }
        // `+=`/`-=` with a bulk operand resolve to the `MutableCollection`
        // `plusAssign`/`minusAssign` extensions; no residual bridge exists for
        // their Iterable/Sequence/Array overloads, so keep the source body.
        if memberName == plusAssignName || memberName == minusAssignName,
           parameterName == knownNames.iterable || parameterName == knownNames.sequence || parameterName == knownNames.array,
           let chosenCallee,
           sema.symbols.isSourceBackedSymbol(chosenCallee)
        {
            return nil
        }
        let operation = switch memberName {
        case knownNames.addAll, plusAssignName: "addAll"
        case knownNames.retainAll: "retainAll"
        default: "removeAll"
        }
        switch parameterName {
        case knownNames.sequence:
            return interner.intern("__kk_mutable_set_\(operation)_sequence")
        case knownNames.iterable:
            return interner.intern("__kk_mutable_set_\(operation)_iterable")
        case knownNames.array, knownNames.collection, knownNames.mutableCollection:
            return interner.intern(operation == "addAll"
                ? "__kk_mutable_collection_addAll_throwing" : "__kk_mutable_set_\(operation)")
        default:
            if memberName == plusAssignName {
                return interner.intern("__kk_mutable_set_add")
            }
            if memberName == minusAssignName {
                return interner.intern("__kk_mutable_set_remove")
            }
            return nil
        }
    }

    /// Runtime-backed list boxes (the values `mutableListOf`/`subList` produce)
    /// carry no Kotlin vtable, so source-backed MutableList member defaults
    /// cannot be reached through itable dispatch on them. Route migrated
    /// `kotlin.collections.MutableList` members to their demoted list ABI entry
    /// points instead. Top-level extensions (e.g. the predicate `removeAll`)
    /// share only the member name, so the callee's fqName must name the
    /// MutableList interface before remapping (KSP-1503).
    func runtimeBackedListMemberCallee(
        memberName: InternedString,
        receiverType: TypeID,
        chosenCallee: SymbolID? = nil,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        guard isMutableListRuntimeFamilyType(nonNullReceiverType, sema: sema, interner: interner),
              isMutableListRuntimeFamilyMember(
                  chosenCallee,
                  memberName: memberName,
                  sema: sema,
                  interner: interner
              )
        else {
            return nil
        }
        let knownNames = KnownCompilerNames(interner: interner)
        let setName = interner.intern("set")
        let removeAtName = interner.intern("removeAt")
        let listIteratorName = interner.intern("listIterator")
        let plusAssignName = interner.intern("plusAssign")
        let minusAssignName = interner.intern("minusAssign")
        switch memberName {
        case setName:
            return interner.intern("__kk_mutable_list_set")
        case knownNames.add:
            let arity = chosenCallee.flatMap {
                sema.symbols.functionSignature(for: $0)?.parameterTypes.count
            } ?? 1
            return interner.intern(arity >= 2 ? "__kk_mutable_list_add_at" : "__kk_mutable_list_add")
        case removeAtName:
            return interner.intern("__kk_mutable_list_removeAt")
        case knownNames.remove:
            return interner.intern("__kk_mutable_list_remove_checked")
        case listIteratorName:
            let arity = chosenCallee.flatMap {
                sema.symbols.functionSignature(for: $0)?.parameterTypes.count
            } ?? 0
            return interner.intern(arity == 0 ? "__kk_mutable_list_listIterator" : "kk_list_iterator_at")
        case knownNames.clear:
            return interner.intern("__kk_mutable_list_clear_checked")
        case knownNames.removeAll:
            return interner.intern("__kk_mutable_list_removeAll_checked")
        case knownNames.retainAll:
            return interner.intern("__kk_mutable_list_retainAll_checked")
        case plusAssignName, minusAssignName:
            return mutableListBulkMutationCallee(
                memberName: memberName,
                chosenCallee: chosenCallee,
                sema: sema,
                interner: interner
            )
        default:
            return nil
        }
    }

    private func mutableListBulkMutationCallee(
        memberName: InternedString,
        chosenCallee: SymbolID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        let parameterType = chosenCallee.flatMap { symbol in
            sema.symbols.functionSignature(for: symbol)?.parameterTypes.first
        }
        let knownNames = KnownCompilerNames(interner: interner)
        let plusAssignName = interner.intern("plusAssign")
        let parameterName = parameterType.flatMap { type in
            resolveClassTypeSymbol(sema.types.makeNonNullable(type), sema: sema)
                .map { $0.symbol.name }
        }
        let operation = memberName == plusAssignName ? "addAll" : "removeAll"
        switch parameterName {
        case knownNames.sequence:
            return interner.intern("__kk_mutable_list_\(operation)_sequence")
        case knownNames.iterable:
            return interner.intern("__kk_mutable_list_\(operation)_iterable")
        case knownNames.array, knownNames.collection, knownNames.mutableCollection:
            return interner.intern("__kk_mutable_list_\(operation)_checked")
        default:
            if memberName == plusAssignName {
                return interner.intern("__kk_mutable_list_add")
            }
            return interner.intern("__kk_mutable_list_remove_checked")
        }
    }

    @discardableResult
    func emitRuntimeBackedCollectionMemberCallIfNeeded(
        memberName: InternedString,
        receiverType: TypeID,
        chosenCallee: SymbolID,
        arguments: [KIRExprID],
        result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> Bool {
        guard let runtimeCallee = runtimeBackedSetMemberCallee(
            memberName: memberName,
            receiverType: receiverType,
            chosenCallee: chosenCallee,
            sema: sema,
            interner: interner
        ) ?? runtimeBackedListMemberCallee(
            memberName: memberName,
            receiverType: receiverType,
            chosenCallee: chosenCallee,
            sema: sema,
            interner: interner
        ) else {
            return false
        }

        var runtimeArguments = arguments
        if let signature = sema.symbols.functionSignature(for: chosenCallee) {
            for (parameterIndex, parameterType) in signature.parameterTypes.enumerated() {
                let argumentIndex = parameterIndex + 1
                guard runtimeArguments.indices.contains(argumentIndex),
                      case .typeParam = sema.types.kind(of: parameterType),
                      let sourceType = arena.exprType(runtimeArguments[argumentIndex])
                else {
                    continue
                }
                runtimeArguments[argumentIndex] = boxValueForAnySlot(
                    runtimeArguments[argumentIndex],
                    sourceType: sourceType,
                    types: sema.types,
                    symbols: sema.symbols,
                    interner: interner,
                    arena: arena,
                    sema: sema,
                    cache: driver.ctx.nominalDispatchCache,
                    into: &instructions
                )
            }
        }

        let canThrow = needsThrownChannel(calleeName: runtimeCallee, interner: interner)
        let thrownResult = canThrow
            ? arena.appendTemporary(type: sema.types.nullableAnyType)
            : nil
        instructions.append(.call(callee: runtimeCallee, arguments: runtimeArguments, result: result, canThrow: canThrow, thrownResult: thrownResult))
        if let thrownResult,
           shouldRethrowThrownChannelResult(calleeName: runtimeCallee, interner: interner)
        {
            let continueLabel = driver.ctx.makeLoopLabel()
            let rethrowLabel = driver.ctx.makeLoopLabel()
            instructions.append(.jumpIfNotNull(value: thrownResult, target: rethrowLabel))
            instructions.append(.jump(continueLabel))
            instructions.append(.label(rethrowLabel))
            instructions.append(.rethrow(value: thrownResult))
            instructions.append(.label(continueLabel))
        }
        return true
    }

    private func isMutableListRuntimeFamilyType(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let (_, symbol) = resolveClassTypeSymbol(receiverType, sema: sema) else {
            return false
        }
        let knownNames = KnownCompilerNames(interner: interner)
        return symbol.name == knownNames.mutableList
            || symbol.fqName == knownNames.kotlinCollectionsMutableListFQName
    }

    private func isMutableListRuntimeFamilyMember(
        _ chosenCallee: SymbolID?,
        memberName: InternedString,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let chosenCallee,
              let calleeSymbol = sema.symbols.symbol(chosenCallee),
              calleeSymbol.fqName.last == memberName
        else {
            return false
        }
        let knownNames = KnownCompilerNames(interner: interner)
        return Array(calleeSymbol.fqName.dropLast()) == knownNames.kotlinCollectionsMutableListFQName
    }

    // swiftlint:disable cyclomatic_complexity
    /// Sema can type a nullable Any extension call without a chosen symbol.
    /// Preserve its representation-specific runtime bridge without replacing
    /// an overload or override resolved by Sema.
    func unresolvedAnyMemberLinkName(
        memberName: InternedString,
        receiverType: TypeID,
        argumentCount: Int,
        sema: SemaModule,
        interner: StringInterner
    ) -> String? {
        let knownNames = KnownCompilerNames(interner: interner)
        let linkName: String
        switch (memberName, argumentCount) {
        case (knownNames.toString, 0): linkName = "kk_any_member_to_string"
        case (knownNames.hashCode, 0): linkName = "kk_any_member_hashCode"
        case (knownNames.equals, 1): linkName = "kk_any_member_equals"
        default: return nil
        }
        let allowsNullableExtension = argumentCount == 0
            && sema.types.nullability(of: receiverType) == .nullable
        guard allowsNullableExtension
            || hasTaggedAnyMemberReceiver(receiverType, sema: sema, interner: interner)
        else { return nil }
        return linkName
    }

    func unresolvedSyntheticMemberCallee(
        memberName: InternedString,
        receiverExpr: ExprID,
        receiverType: TypeID,
        argumentCount: Int,
        sourceArgumentCount: Int? = nil,
        hasHOFLambdaArg: Bool = false,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        let hofArity = sourceArgumentCount ?? argumentCount
        let knownNames = KnownCompilerNames(interner: interner)
        let memberNameString = interner.resolve(memberName)
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        // OpenEndRange's generic contains member is source-backed since
        // KSP-1311 (Stdlib/kotlin/ranges/OpenEndRange/OpenEndRange.kt), but the
        // range-member typecheck fallback still leaves call sites unbound.
        // Keep those unbound calls and the `--no-stdlib` residual on the
        // existing range bridge.
        if memberName == knownNames.contains,
           let (_, receiverSymbol) = resolveClassTypeSymbol(nonNullReceiverType, sema: sema),
           receiverSymbol.name == knownNames.openEndRange
        {
            return interner.intern("__kk_range_contains")
        }
        if let rangeKind = MemberRuntimeDispatch.rangeReceiverKind(
            receiverExpr: receiverExpr,
            receiverType: receiverType,
            sema: sema,
            interner: interner
        ),
           let runtimeLinkName = MemberRuntimeDispatch.rangeRuntimeLinkName(for: MemberDispatchKey(
               receiverKind: rangeKind,
               memberName: memberNameString,
               arity: hofArity,
               lambdaShape: hasHOFLambdaArg ? .hofLambda : .none
           ))
        {
            return interner.intern(runtimeLinkName)
        }
        if let collectionKind = MemberRuntimeDispatch.collectionReceiverKind(
            receiverType: receiverType,
            sema: sema,
            interner: interner
        ) {
            switch collectionKind {
            case .set, .collection, .iterable:
                switch memberName {
                case knownNames.sortedBy:
                    return interner.intern("kk_list_sortedBy")
                default:
                    break
                }
            default:
                break
            }
        }
        if let collectionKind = MemberRuntimeDispatch.collectionReceiverKind(
            receiverType: receiverType,
            sema: sema,
            interner: interner
        ),
           // Only allow the early-return for kinds that map cleanly to their own
           // surface-spec entries (.list, .map, .sequence).  .set, .collection,
           // and .iterable all map to .list inside stdlibSurfaceOwnerKind, so
           // collectionRuntimeLinkName would return a *List* runtime function for
           // those receivers when hofArity==1 (SOURCE count), bypassing the
           // isSetLikeType block and the bundled Kotlin Set declarations that
           // correctly implement them.
           collectionKind == .list || collectionKind == .map || collectionKind == .sequence,
           let runtimeLinkName = MemberRuntimeDispatch.collectionRuntimeLinkName(for: MemberDispatchKey(
               receiverKind: collectionKind,
               memberName: memberNameString,
               arity: hofArity,
               lambdaShape: hasHOFLambdaArg ? .hofLambda : .none
           ))
        {
            return interner.intern(runtimeLinkName)
        }
        if memberName == interner.intern("length"),
           sema.types.isSubtype(nonNullReceiverType, sema.types.stringType)
        {
            return interner.intern("__kk_string_struct_get_length")
        }
        if sema.types.isSubtype(nonNullReceiverType, sema.types.stringType) {
            switch memberName {
            case knownNames.compareTo:
                return interner.intern("kk_string_compareTo_flat")
            case knownNames.get:
                return interner.intern("__kk_string_get_flat")
            case interner.intern("toRegex") where argumentCount == 0:
                return interner.intern("__kk_string_toRegex_flat")
            default:
                break
            }
        }

        if isMutableSetLikeType(nonNullReceiverType, sema: sema, interner: interner) {
            switch memberName {
            case knownNames.addAll:
                return interner.intern("__kk_mutable_collection_addAll_throwing")
            case knownNames.removeAll:
                return interner.intern("__kk_mutable_set_removeAll")
            case knownNames.retainAll:
                return interner.intern("__kk_mutable_set_retainAll")
            default:
                break
            }
        }

        if isMutableListRuntimeFamilyType(nonNullReceiverType, sema: sema, interner: interner) {
            let removeAtName = interner.intern("removeAt")
            let removeFirstName = interner.intern("removeFirst")
            let removeFirstOrNullName = interner.intern("removeFirstOrNull")
            let removeLastName = interner.intern("removeLast")
            let removeLastOrNullName = interner.intern("removeLastOrNull")
            let setName = interner.intern("set")
            let plusAssignName = interner.intern("plusAssign")
            let minusAssignName = interner.intern("minusAssign")
            switch memberName {
            case knownNames.add where argumentCount == 1:
                return interner.intern("__kk_mutable_list_add")
            case knownNames.add where argumentCount == 2:
                return interner.intern("__kk_mutable_list_add_at")
            case knownNames.addAll where argumentCount == 2:
                return interner.intern("__kk_mutable_list_addAll_at")
            case knownNames.addAll:
                return interner.intern("__kk_mutable_list_addAll_checked")
            case knownNames.removeAll:
                return interner.intern("__kk_mutable_list_removeAll_checked")
            case knownNames.retainAll:
                return interner.intern("__kk_mutable_list_retainAll_checked")
            case removeAtName:
                return interner.intern("__kk_mutable_list_removeAt")
            case removeFirstName:
                return interner.intern("__kk_mutable_list_removeFirst")
            case removeFirstOrNullName:
                return interner.intern("__kk_mutable_list_removeFirstOrNull")
            case removeLastName:
                return interner.intern("__kk_mutable_list_removeLast")
            case removeLastOrNullName:
                return interner.intern("__kk_mutable_list_removeLastOrNull")
            case setName:
                return interner.intern("__kk_mutable_list_set")
            case knownNames.clear:
                return interner.intern("__kk_mutable_list_clear_checked")
            case plusAssignName:
                return interner.intern("__kk_mutable_list_add")
            case minusAssignName:
                return interner.intern("__kk_mutable_list_remove_checked")
            default:
                break
            }
        }

        if isConcreteArrayLikeType(nonNullReceiverType, sema: sema, interner: interner) {
            let fillName = interner.intern("fill")
            switch memberName {
            case knownNames.get:
                return interner.intern("kk_array_get")
            case knownNames.toList:
                return interner.intern("__kk_array_toList")
            case knownNames.toMutableList:
                return interner.intern("kk_array_toMutableList")
            case knownNames.toTypedArray:
                return interner.intern("__kk_array_copyOf")
            case fillName:
                return interner.intern("kk_array_fill")
            case knownNames.asSequence:
                return interner.intern("kk_array_asSequence")
            default:
                break
            }
        }

        if isSetLikeType(nonNullReceiverType, sema: sema, interner: interner) {
            switch memberName {
            case knownNames.toTypedArray:
                return interner.intern("__kk_collection_toTypedArray")
            case knownNames.contains:
                return interner.intern("__kk_set_contains")
            default:
                break
            }
        }

        let useSequenceRuntimeForCollectionFallback = isSequenceLikeType(nonNullReceiverType, sema: sema, interner: interner)
            || isSequenceBoundTypeParameterType(nonNullReceiverType, sema: sema, interner: interner)
        let useIterableRuntimeForCollectionFallback = (sema.bindings.isCollectionExpr(receiverExpr)
            || isIterableOrCollectionInterfaceType(nonNullReceiverType, sema: sema, interner: interner))
            && !isConcreteCollectionLikeType(nonNullReceiverType, sema: sema, interner: interner)
        // Bare Iterable/Collection/Set interfaces are also matched by
        // isConcreteCollectionLikeType, so the gate above excludes them. That is
        // intentional for general HOF routing: Set members resolve through the
        // bundled Kotlin declarations instead of kk_sequence_* (mapNotNull/flatMap/
        // count on a set handle would return empty or 0). joinTo/joinToString also
        // resolve to bundled Kotlin source (KSP-435).
        if useSequenceRuntimeForCollectionFallback || useIterableRuntimeForCollectionFallback {
            if let runtimeCallee = sequenceMemberCompatibilityRuntimeCallee(
                memberName: memberName, sourceArgumentCount: hofArity,
                useIterableFallback: useIterableRuntimeForCollectionFallback, interner: interner
            ) ?? sequenceTerminalCompatibilityRuntimeCallee(
                memberName: memberName, useIterableFallback: useIterableRuntimeForCollectionFallback, interner: interner
            ) {
                return runtimeCallee
            }
            let internedMemberName = memberName
            let toListName = interner.intern("toList")
            let firstName = interner.intern("first")
            switch internedMemberName {
            case toListName:
                return interner.intern("kk_sequence_to_list")
            case interner.intern("shuffled"):
                switch argumentCount {
                case 1:
                    return interner.intern("kk_sequence_shuffled_random")
                default:
                    return nil
                }
            case interner.intern("elementAt"):
                return interner.intern("kk_sequence_elementAt")
            case interner.intern("any") where hofArity == 0:
                return interner.intern("kk_sequence_any")
            case interner.intern("none"):
                return interner.intern("kk_sequence_none")
            case interner.intern("filterNot"):
                return interner.intern("kk_sequence_filterNot")
            case interner.intern("plus"):
                return interner.intern("kk_sequence_plus_element")
            case firstName:
                return interner.intern("kk_sequence_first")
            case interner.intern("lastOrNull"):
                return interner.intern("kk_sequence_lastOrNull")
            case interner.intern("max"):
                return interner.intern("kk_sequence_max")
            case interner.intern("toCollection"):
                return interner.intern("kk_sequence_toCollection")
            case interner.intern("min"):
                return interner.intern("kk_sequence_min")
            case interner.intern("reduceOrNull"):
                return interner.intern("kk_sequence_reduceOrNull")
            case interner.intern("reduce"):
                return interner.intern("kk_sequence_reduce")
            case interner.intern("reduceIndexed"):
                return interner.intern("kk_sequence_reduceIndexed")
            case interner.intern("reduceIndexedOrNull"):
                return interner.intern("kk_sequence_reduceIndexedOrNull")
            default:
                if let runtimeCallee = rightReductionCompatibilityRuntimeCallee(
                    memberName: memberName, sourceArgumentCount: hofArity,
                    isSequenceReceiver: useSequenceRuntimeForCollectionFallback, interner: interner
                ) {
                    return runtimeCallee
                }
            }
        }

        return nil
    }

    // swiftlint:enable cyclomatic_complexity

    private func collectionKindWithSupertypes(
        of symbol: SemanticSymbol,
        sema: SemaModule,
        knownNames: KnownCompilerNames
    ) -> KnownCollectionKind? {
        if let kind = knownNames.collectionKind(of: symbol) {
            return kind
        }
        var visited: Set<SymbolID> = []
        var queue = sema.symbols.directSupertypes(for: symbol.id)
        while !queue.isEmpty {
            let currentID = queue.removeFirst()
            guard visited.insert(currentID).inserted else { continue }
            guard let currentSymbol = sema.symbols.symbol(currentID) else { continue }
            if let kind = knownNames.collectionKind(of: currentSymbol) {
                return kind
            }
            queue.append(contentsOf: sema.symbols.directSupertypes(for: currentID))
        }
        return nil
    }

    /// Compatibility for explicitly unbound, one-argument concrete
    /// collection reductions. Keep the former early route's receiver scope;
    /// the ordinary emitter owns argument and exception ABI adaptation.
    func unboundConcreteCollectionReduceRightOrNullCallee(
        memberName: InternedString,
        receiverType: TypeID,
        sourceArgumentCount: Int,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        let nonNullType = sema.types.makeNonNullable(receiverType)
        guard memberName == KnownCompilerNames(interner: interner).reduceRightOrNull,
              sourceArgumentCount == 1,
              isConcreteCollectionLikeType(nonNullType, sema: sema, interner: interner),
              !isSequenceLikeType(nonNullType, sema: sema, interner: interner)
        else { return nil }
        return interner.intern("kk_sequence_reduceRightOrNull")
    }

    /// Only the legacy non-primitive-key List selector needs this runtime
    /// compatibility route. Real source selections and typed primitive
    /// comparator plans stay on their existing paths.
    func concreteListSortedByCompatibilityCallee(
        memberName: InternedString,
        receiverType: TypeID,
        sourceArgExprs: [ExprID],
        chosenCallee: SymbolID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        guard memberName == KnownCompilerNames(interner: interner).sortedBy,
              sourceArgExprs.count == 1,
              isConcreteListLikeType(
                  sema.types.makeNonNullable(receiverType), sema: sema, interner: interner
              ),
              collectionSelectorPrimitiveCompareKind(of: sourceArgExprs.first, sema: sema) == nil
        else { return nil }
        if let chosenCallee,
           sema.symbols.symbol(chosenCallee)?.kind == .function,
           sema.symbols.isSourceBackedSymbol(chosenCallee)
        {
            return nil
        }
        return interner.intern("kk_list_sortedBy")
    }

    func unresolvedCollectionMemberCallee(
        memberName: InternedString,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        let knownNames = KnownCompilerNames(interner: interner)
        guard memberName == knownNames.size
              || memberName == knownNames.isEmpty
              || memberName == interner.intern("isNotEmpty")
              || memberName == knownNames.iterator
              || memberName == knownNames.firstNotNullOf
              || memberName == knownNames.firstNotNullOfOrNull
              || memberName == knownNames.requireNoNulls
              || memberName == knownNames.reduce
              || memberName == knownNames.reduceRight
              || memberName == knownNames.reduceIndexed
              || memberName == knownNames.reduceRightIndexed
              || memberName == knownNames.reduceRightOrNull
              || memberName == knownNames.reduceRightIndexedOrNull
        else {
            return nil
        }
        if memberName == knownNames.size || memberName == knownNames.isEmpty {
            func collectionKind(
                for type: TypeID,
                visitedTypeParams: inout Set<SymbolID>
            ) -> KnownCollectionKind? {
                let nonNullType = sema.types.makeNonNullable(type)
                switch sema.types.kind(of: nonNullType) {
                case let .classType(classType):
                    guard let symbol = sema.symbols.symbol(classType.classSymbol) else {
                        return nil
                    }
                    return collectionKindWithSupertypes(of: symbol, sema: sema, knownNames: knownNames)
                case let .intersection(parts):
                    for part in parts {
                        if let kind = collectionKind(for: part, visitedTypeParams: &visitedTypeParams) {
                            return kind
                        }
                    }
                    return nil
                case let .typeParam(typeParam):
                    guard visitedTypeParams.insert(typeParam.symbol).inserted else {
                        return nil
                    }
                    for bound in sema.symbols.typeParameterUpperBounds(for: typeParam.symbol) {
                        if let kind = collectionKind(for: bound, visitedTypeParams: &visitedTypeParams) {
                            return kind
                        }
                    }
                    return nil
                default:
                    return nil
                }
            }

            var visitedTypeParams = Set<SymbolID>()
            let sizeName = knownNames.size
            let isEmptyName = knownNames.isEmpty
            switch (memberName, collectionKind(for: receiverType, visitedTypeParams: &visitedTypeParams)) {
            case (sizeName, .map?):
                return interner.intern("__kk_map_size")
            case (sizeName, .set?):
                return interner.intern("__kk_set_size")
            case (sizeName, .array?):
                return interner.intern("__kk_array_size")
            case (sizeName, .list?):
                return interner.intern("__kk_list_size")
            case (sizeName, .collection?):
                return interner.intern("__kk_collection_size")
            case (isEmptyName, .map?):
                return interner.intern("__kk_map_is_empty")
            case (isEmptyName, .set?):
                return interner.intern("__kk_set_is_empty")
            case (isEmptyName, .array?):
                return interner.intern("kk_array_is_empty")
            case (isEmptyName, .list?):
                return interner.intern("kk_list_is_empty")
            case (isEmptyName, .collection?):
                return interner.intern("__kk_collection_isEmpty")
            default:
                return nil
            }
        }

        guard let (_, symbol) = resolveClassTypeSymbol(receiverType, sema: sema) else {
            return nil
        }

        func isIterableReduceReceiver() -> Bool {
            switch collectionKindWithSupertypes(of: symbol, sema: sema, knownNames: knownNames) {
            case .list?, .set?, .collection?:
                return true
            default:
                return symbol.name == interner.intern("Iterable")
                    || symbol.fqName == [
                        interner.intern("kotlin"),
                        interner.intern("collections"),
                        interner.intern("Iterable"),
                    ]
            }
        }

        switch memberName {
        case knownNames.iterator:
            switch collectionKindWithSupertypes(of: symbol, sema: sema, knownNames: knownNames) {
            case .list?, .set?, .collection?:
                return interner.intern("kk_list_iterator")
            default:
                break
            }
        case knownNames.firstNotNullOf:
            switch collectionKindWithSupertypes(of: symbol, sema: sema, knownNames: knownNames) {
            case .list?, .set?, .collection?, .array?:
                return interner.intern("__kk_iterable_firstNotNullOf")
            default:
                break
            }
        case knownNames.firstNotNullOfOrNull:
            switch collectionKindWithSupertypes(of: symbol, sema: sema, knownNames: knownNames) {
            case .list?, .set?, .collection?, .array?:
                return interner.intern("__kk_iterable_firstNotNullOfOrNull")
            default:
                break
            }
        case knownNames.reduce:
            return isIterableReduceReceiver() ? interner.intern("kk_sequence_reduce") : nil
        case knownNames.requireNoNulls:
            switch collectionKindWithSupertypes(of: symbol, sema: sema, knownNames: knownNames) {
            case .list?, .set?, .collection?:
                return interner.intern("__kk_iterable_requireNoNulls")
            default:
                break
            }
        case knownNames.reduceRight:
            return isIterableReduceReceiver() ? interner.intern("kk_sequence_reduceRight") : nil
        case knownNames.reduceIndexed:
            return isIterableReduceReceiver() ? interner.intern("kk_sequence_reduceIndexed") : nil
        case knownNames.reduceRightIndexed:
            return isIterableReduceReceiver() ? interner.intern("kk_sequence_reduceRightIndexed") : nil
        case knownNames.reduceRightOrNull:
            return isIterableReduceReceiver() ? interner.intern("kk_sequence_reduceRightOrNull") : nil
        case knownNames.reduceRightIndexedOrNull:
            return isIterableReduceReceiver() ? interner.intern("kk_sequence_reduceRightIndexedOrNull") : nil
        default:
            break
        }

        return nil
    }

    func unresolvedMapMemberCallee(
        memberName: InternedString,
        receiverType: TypeID,
        argumentCount: Int,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        let knownNames = KnownCompilerNames(interner: interner)
        guard let (_, symbol) = resolveClassTypeSymbol(receiverType, sema: sema),
              knownNames.isMapLikeSymbol(symbol)
        else {
            return nil
        }
        switch memberName {
        case knownNames.count:
            return argumentCount == 0 ? interner.intern("__kk_map_size") : nil
        default:
            return nil
        }
    }
}
