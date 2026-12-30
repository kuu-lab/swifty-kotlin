// swiftlint:disable file_length

extension CallLowerer {
    func joinToStringDefaultMask(
        sourceArguments: [CallArgument],
        interner: StringInterner
    ) -> Int64 {
        let input = JoinToStringDefaultMaskInput(
            argumentLabels: sourceArguments.map { argument in
                argument.label.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? .max
            },
            separatorLabel: UInt64(interner.intern("separator").rawValue),
            prefixLabel: UInt64(interner.intern("prefix").rawValue),
            postfixLabel: UInt64(interner.intern("postfix").rawValue),
            limitLabel: UInt64(interner.intern("limit").rawValue),
            truncatedLabel: UInt64(interner.intern("truncated").rawValue)
        )
        guard let result = LeanParser.runScan(input) else {
            preconditionFailure("Invalid Lean joinToString default mask result")
        }
        return Int64(result.mask)
    }

    func materializeJoinToStringDefaultArguments(
        _ defaultMask: Int64,
        firstDefaultParameterIndex: Int = 0,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction],
        arguments: inout [KIRExprID]
    ) {
        let stringType = sema.types.stringType
        let defaults: [(KIRExprKind, TypeID)] = [
            (.stringLiteral(interner.intern(", ")), stringType),
            (.stringLiteral(interner.intern("")), stringType),
            (.stringLiteral(interner.intern("")), stringType),
            (.intLiteral(-1), sema.types.intType),
            (.stringLiteral(interner.intern("...")), stringType),
        ]
        for (offset, entry) in defaults.enumerated() {
            let paramIndex = firstDefaultParameterIndex + offset
            let maskBit = Int64(1) << paramIndex
            guard (defaultMask & maskBit) != 0 else { continue }
            let argumentIndex = paramIndex + 1
            guard argumentIndex < arguments.count else { continue }
            let (defaultValue, type) = entry
            let exprID = arena.appendExpr(defaultValue, type: type)
            instructions.append(.constValue(result: exprID, value: defaultValue))
            arguments[argumentIndex] = exprID
        }
    }

    func materializeBinarySearchDefaultArguments(
        _ defaultMask: Int64,
        comparatorOverload: Bool,
        receiverExpr: ExprID,
        loweredReceiverID: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction],
        arguments: inout [KIRExprID],
        lastArgumentLabel: InternedString?
    ) {
        let plan = LeanParser.binarySearchArgumentPlan(
            defaultMask: defaultMask,
            argumentCount: arguments.count,
            comparatorOverload: comparatorOverload,
            lastLabelIsToIndex: lastArgumentLabel == interner.intern("toIndex")
        )
        let intType = sema.types.intType

        func makeZeroExpr() -> KIRExprID {
            let zeroExpr = arena.appendExpr(.intLiteral(0), type: intType)
            instructions.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
            return zeroExpr
        }

        func makeSizeExpr() -> KIRExprID {
            let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
            let sizeCallee = unresolvedCollectionMemberCallee(
                memberName: interner.intern("size"),
                receiverType: receiverType,
                sema: sema,
                interner: interner
            ) ?? interner.intern("__kk_list_size")
            let sizeExpr = arena.appendTemporary(type: intType)
            emitNonThrowingCall(
                callee: sizeCallee,
                arg: loweredReceiverID,
                result: sizeExpr,
                into: &instructions
            )
            return sizeExpr
        }

        switch plan {
        case .keepSource:
            break
        case .appendBounds:
            arguments.append(makeZeroExpr())
            arguments.append(makeSizeExpr())
        case .insertZero:
            arguments.insert(makeZeroExpr(), at: 3)
        case .appendSize:
            arguments.append(makeSizeExpr())
        case .replaceFromIndex:
            arguments[3] = makeZeroExpr()
        case .replaceToIndex:
            arguments[4] = makeSizeExpr()
        case .replaceBounds:
            arguments[3] = makeZeroExpr()
            arguments[4] = makeSizeExpr()
        }
    }

    /// STDLIB-CINTEROP-FN-029: ByteArray.toKString(startIndex = 0, endIndex = size,
    /// throwOnInvalidSequence = false). The generic default-argument filler
    /// (`CallSupportLowerer.normalizedCallArguments`) substitutes an `0` sentinel
    /// for every omitted parameter, which is only correct for `startIndex` and
    /// `throwOnInvalidSequence` here — `endIndex` must default to the receiver's
    /// size, not `0`.
    func materializeByteArrayToKStringDefaultArguments(
        _ defaultMask: Int64,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction],
        arguments: inout [KIRExprID]
    ) {
        guard arguments.count >= 4 else {
            return
        }

        let endIndexMaskBit = Int64(1) << 1
        guard (defaultMask & endIndexMaskBit) != 0 else {
            return
        }
        let intType = sema.types.intType
        let sizeExpr = arena.appendTemporary(type: intType)
        emitNonThrowingCall(
            callee: interner.intern("__kk_array_size"),
            arg: arguments[0],
            result: sizeExpr,
            into: &instructions
        )
        arguments[2] = sizeExpr
    }

    func listIteratorInheritedDispatchCallee(
        selectedCallee: SymbolID?,
        receiverType: TypeID?,
        calleeName: InternedString,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID? {
        guard let receiverType,
              isExactListIteratorReceiverType(receiverType, sema: sema, interner: interner),
              calleeName == interner.intern("hasNext") || calleeName == interner.intern("next"),
              let selectedCallee,
              let selected = sema.symbols.symbol(selectedCallee)
        else {
            return nil
        }
        // Only a selected Iterator/ListIterator member needs inherited
        // itable dispatch. Ordinary nullable-receiver extensions can share
        // these names without owning a member slot.
        let knownNames = KnownCompilerNames(interner: interner)
        guard selected.fqName == knownNames.kotlinCollectionsIteratorFQName + [calleeName]
            || selected.fqName == knownNames.kotlinCollectionsListIteratorFQName + [calleeName]
        else { return nil }
        return sema.symbols.lookup(
            fqName: [
                interner.intern("kotlin"),
                interner.intern("collections"),
                interner.intern("Iterator"),
                calleeName,
            ]
        )
    }

    /// Range expression marks also describe interface-typed values. They
    /// are not sufficient evidence for an opaque carrier when the selected
    /// interface and member are actual user/project declarations.
    func suppressesVirtualDispatchForRuntimeRange(
        receiverExpr: ExprID,
        receiverType: TypeID,
        chosenCallee: SymbolID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard MemberRuntimeDispatch.rangeReceiverKind(
            receiverExpr: receiverExpr, receiverType: receiverType,
            sema: sema, interner: interner
        ) != nil else { return false }

        let symbols = sema.symbols
        guard let chosenCallee, let member = symbols.symbol(chosenCallee),
              let ownerID = symbols.parentSymbol(for: chosenCallee),
              let owner = symbols.symbol(ownerID), owner.kind == .interface,
              case let .classType(receiver) = sema.types.kind(of: sema.types.makeNonNullable(receiverType)),
              receiver.classSymbol == ownerID,
              !symbols.isSyntheticStubSymbol(chosenCallee),
              !symbols.isSyntheticStubSymbol(ownerID),
              !kirIsRuntimeBridgedCallee(chosenCallee, sema: sema)
        else { return true }

        // Both the exact interface and its selected member must have actual
        // user provenance. Imported stdlib and declarationless range boxes
        // retain their existing ABI route.
        if owner.flags.contains(.importedLibrary), member.flags.contains(.importedLibrary) {
            return symbols.isImportedStdlibSymbol(ownerID) || symbols.isImportedStdlibSymbol(chosenCallee)
        }
        guard let ownerSite = owner.declSite, let memberSite = member.declSite,
              let sourceManager = driver.ctx.sourceManager
        else { return true }
        return sourceManager.origin(of: symbols.sourceFileID(for: ownerID) ?? ownerSite.start.file) != .user
            || sourceManager.origin(of: symbols.sourceFileID(for: chosenCallee) ?? memberSite.start.file) != .user
    }

    func tryEmitVirtualDispatch(
        chosenCallee: SymbolID?,
        calleeName: InternedString,
        receiverExpr: ExprID?,
        loweredReceiverID: KIRExprID,
        isSuperCall: Bool,
        finalArguments: [KIRExprID],
        result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner
    ) -> KIRInstruction? {
        guard !isSuperCall, let chosenCallee else { return nil }
        let receiverTypeForDispatch = receiverExpr.flatMap { sema.bindings.exprTypes[$0] }
            ?? arena.exprType(loweredReceiverID)
        let isRuntimeRangeReceiver: Bool = {
            guard let receiverExpr, let receiverTypeForDispatch else { return false }
            return suppressesVirtualDispatchForRuntimeRange(
                receiverExpr: receiverExpr,
                receiverType: receiverTypeForDispatch,
                chosenCallee: chosenCallee,
                sema: sema,
                interner: interner
            )
        }()
        let listIteratorInheritedDispatch = listIteratorInheritedDispatchCallee(
            selectedCallee: chosenCallee,
            receiverType: receiverTypeForDispatch,
            calleeName: calleeName,
            sema: sema,
            interner: interner
        )
        let dispatchCallee = listIteratorInheritedDispatch ?? chosenCallee
        // Runtime ABI bridges are receiver-type-agnostic entry points even
        // when their declarations are imported interface members. Dispatching
        // those symbols through an itable is invalid for the built-in runtime
        // collection boxes; only source-backed/internal links may use virtual
        // dispatch here. A source-backed ListIterator's inherited Iterator
        // methods and Iterator bridges on source-backed class receivers are
        // deliberate exceptions because they must use the implementation's
        // itable slots. Clock bridges are another deliberate exception: their
        // receiver is represented by a runtime-backed virtual object.
        let usesIteratorRuntimeVirtualBridge = isIteratorRuntimeVirtualBridge(
            chosenCallee,
            receiverTypeID: receiverTypeForDispatch,
            sema: sema,
            interner: interner
        )
        let usesClassReceiverListGetRuntimeBridge = isClassReceiverListGetRuntimeBridge(
            chosenCallee,
            receiverTypeID: receiverTypeForDispatch,
            sema: sema
        )
        let usesJavaIOStreamVirtualBridge = isJavaIOStreamVirtualBridge(
            chosenCallee,
            sema: sema,
            interner: interner
        )
        let usesRuntimeSetContainsVirtualBridge = interner.resolve(calleeName) == "__kk_set_contains"
            && receiverTypeForDispatch.map {
                isSetLikeType($0, sema: sema, interner: interner)
            } == true
        // A source subclass of a runtime-box collection nominal is a real
        // `kk_object_new` object with a registered vtable; its inherited
        // `__kk_*` members (e.g. `ArrayList.get`) must dispatch through the
        // vtable slot so a Kotlin override is not bypassed (KUU-3669).
        let usesBoxedCollectionVirtualBridge = isRuntimeBoxedCollectionVirtualBridge(
            chosenCallee,
            receiverTypeID: receiverTypeForDispatch,
            sema: sema,
            interner: interner
        )
        let usesBroadcastChannelVirtualBridge =
            receiverTypeForDispatch.map {
                isBroadcastChannelReceiverType($0, sema: sema, interner: interner)
            } == true
            && isChannelRuntimeBridgeCallee(chosenCallee, sema: sema)
        guard listIteratorInheritedDispatch != nil
            || usesBroadcastChannelVirtualBridge
            || !kirIsRuntimeBridgedCallee(chosenCallee, sema: sema)
            || isClockRuntimeVirtualBridge(chosenCallee, sema: sema)
            || usesIteratorRuntimeVirtualBridge
            || usesClassReceiverListGetRuntimeBridge
            || usesRuntimeSetContainsVirtualBridge
            || usesBoxedCollectionVirtualBridge
            || usesJavaIOStreamVirtualBridge
        else { return nil }
        // A source-backed BroadcastChannel implements the runtime-bridged
        // SendChannel property surface; those getters have no ordinary
        // virtual dispatch target and must use the interface's property
        // itable slot instead (KUU-4376).
        if let receiverTypeForDispatch,
           let propertyDispatch = broadcastChannelInterfacePropertyGetterDispatch(
               callee: dispatchCallee,
               receiverType: receiverTypeForDispatch,
               sema: sema,
               interner: interner
           )
        {
            return .virtualCall(
                symbol: propertyDispatch.getterSymbol,
                callee: interner.intern("get"),
                receiver: loweredReceiverID,
                arguments: [],
                result: result,
                canThrow: false,
                dispatch: propertyDispatch.kind
            )
        }
        guard !isRuntimeRangeReceiver,
              let dispatchKind = resolveVirtualDispatch(
            callee: dispatchCallee, receiverTypeID: receiverTypeForDispatch, sema: sema, interner: interner
        ) else { return nil }
        var vcArguments = finalArguments
        if let sig = sema.symbols.functionSignature(for: dispatchCallee),
           sig.receiverType != nil, !vcArguments.isEmpty
        {
            vcArguments.removeFirst()
        }
        let virtualCalleeName = usesIteratorRuntimeVirtualBridge || usesClassReceiverListGetRuntimeBridge
            ? (sema.symbols.symbol(chosenCallee)?.name ?? calleeName)
            : calleeName
        return .virtualCall(
            symbol: usesIteratorRuntimeVirtualBridge ? chosenCallee : dispatchCallee,
            callee: virtualCalleeName,
            receiver: loweredReceiverID,
            arguments: vcArguments,
            result: result,
            canThrow: isThrowingBootstrapCallableMember(dispatchCallee, sema: sema)
                || isIteratorNextName(interner.resolve(calleeName))
                || isIteratorNextName(interner.resolve(virtualCalleeName))
                || sema.symbols.externalLinkName(for: dispatchCallee).map(isIteratorNextName) == true
                // `__kk_list_get` and friends declare outThrown in their ABI;
                // the indirect call must carry the channel to the looked-up
                // implementation and propagate a thrown exception (KUU-3669).
                || (usesBoxedCollectionVirtualBridge
                    && needsThrownChannel(calleeName: calleeName, interner: interner))
                || (usesJavaIOStreamVirtualBridge
                    && needsThrownChannel(calleeName: calleeName, interner: interner)),
            dispatch: dispatchKind
        )
    }

    /// The bootstrap reflection interface inherits the same throwing
    /// itable ABI as the runtime-supplied implementation. Use the
    /// selected declaration, not a short-name match on the source call.
    func isThrowingBootstrapCallableMember(_ symbol: SymbolID, sema: SemaModule) -> Bool {
        guard let owner = sema.types.kCallableInterfaceSymbol,
              sema.symbols.parentSymbol(for: symbol) == owner,
              sema.symbols.isSyntheticStubSymbol(symbol)
        else { return false }
        return sema.symbols.functionSignature(for: symbol)?.canThrow == true
    }

    func loweredMemberCalleeName(
        chosenCallee: SymbolID?,
        fallback: InternedString,
        receiverExpr: ExprID,
        argumentCount: Int,
        sourceArgumentCount: Int? = nil,
        hasHOFLambdaArg: Bool = false,
        sema: SemaModule,
        interner: StringInterner,
        receiverTypeOverride: TypeID? = nil
    ) -> InternedString {
        // A top-level extension loaded from a user library already has a
        // callable target. Receiver-based stdlib compatibility cannot replace it.
        if let chosenCallee,
           let symbol = sema.symbols.symbol(chosenCallee),
           symbol.kind == .function, symbol.flags.contains(.importedLibrary),
           sema.symbols.parentSymbol(for: chosenCallee).flatMap(sema.symbols.symbol)
               .map({ $0.kind == .package || $0.fqName + [symbol.name] != symbol.fqName }) ?? true,
           sema.symbols.memberExtensionOwnerSymbol(for: chosenCallee) == nil,
           !sema.symbols.isImportedStdlibSymbol(chosenCallee),
           !sema.symbols.isSyntheticStubSymbol(chosenCallee),
           sema.symbols.functionSignature(for: chosenCallee)?.receiverType != nil,
           let externalLinkName = sema.symbols.externalLinkName(for: chosenCallee),
           !externalLinkName.isEmpty
        {
            return interner.intern(externalLinkName)
        }
        if let sequenceBuilderCallee = sequenceBuilderRuntimeCalleeName(
            chosenCallee: chosenCallee,
            calleeName: fallback,
            sema: sema,
            interner: interner
        ) {
            return sequenceBuilderCallee
        }
        let callArgumentCount = sourceArgumentCount ?? argumentCount
        let fallbackName = interner.resolve(fallback)
        let knownNames = KnownCompilerNames(interner: interner)
        let receiverType = receiverTypeOverride ?? sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        if chosenCallee == nil,
           let compatibilityCallee = sequenceMemberCompatibilityCallee(
               memberName: fallback, receiverExpr: receiverExpr, receiverType: receiverType,
               sourceArgumentCount: callArgumentCount, sema: sema, interner: interner
           )
        {
            return compatibilityCallee
        }
        let rangeDispatchKey = MemberRuntimeDispatch.rangeReceiverKind(
            receiverExpr: receiverExpr,
            receiverType: receiverType,
            sema: sema,
            interner: interner
        ).map {
            MemberDispatchKey(
                receiverKind: $0,
                memberName: fallbackName,
                arity: callArgumentCount
            )
        }

        func isSelectedSourceDeclaration(_ symbol: SymbolID) -> Bool {
            sema.symbols.isSourceBackedSymbol(symbol) && !sema.symbols.isSyntheticStubSymbol(symbol)
        }

        if let rangeDispatchKey,
           fallback == knownNames.step,
           callArgumentCount == 1,
           chosenCallee.map({ !isSelectedSourceDeclaration($0) }) ?? true,
           let runtimeLinkName = MemberRuntimeDispatch.rangeRuntimeLinkName(for: rangeDispatchKey)
        {
            return interner.intern(runtimeLinkName)
        }

        let hasSelectedSourceRangeExtremum: Bool
        if let chosenCallee, fallbackName == "firstOrNull" || fallbackName == "lastOrNull" {
            hasSelectedSourceRangeExtremum = isSelectedSourceDeclaration(chosenCallee)
        } else {
            hasSelectedSourceRangeExtremum = false
        }
        if let rangeDispatchKey,
           !hasHOFLambdaArg,
           !hasSelectedSourceRangeExtremum,
           (fallbackName == "firstOrNull" || fallbackName == "lastOrNull"),
           let runtimeLinkName = MemberRuntimeDispatch.rangeRuntimeLinkName(for: rangeDispatchKey)
        {
            return interner.intern(runtimeLinkName)
        }

        // KSP-1523: `contains`/`isEmpty` are also declared directly on the
        // `ClosedRange<T>`/`ClosedFloatingPointRange<T>` interfaces UIntRange
        // conforms to, with no externalLinkName of their own. Overload resolution sometimes picks
        // that interface member over the per-type bundled/synthetic one (or leaves
        // no chosen callee for a scalar range representation), so check the
        // receiver's concrete element type before requiring `chosenCallee`.
        if let closedRangeRuntimeName = closedRangeInterfaceRuntimeName(
            memberName: fallbackName,
            receiverExpr: receiverExpr,
            receiverType: receiverType,
            chosenCallee: chosenCallee,
            sema: sema,
            interner: interner
        ) {
            return closedRangeRuntimeName
        }

        if let chosenCallee {
            if sema.symbols.isSourceBackedSymbol(chosenCallee),
               let declaration = sema.symbols.symbol(chosenCallee),
               declaration.fqName == Array(knownNames.kotlinNativeConcurrentWorkerFQName.dropLast()) + [fallback],
               let signature = sema.symbols.functionSignature(for: chosenCallee),
               let receiverType = signature.receiverType,
               let (_, receiverSymbol) = resolveClassTypeSymbol(
                   sema.types.makeNonNullable(receiverType),
                   sema: sema
               ),
               receiverSymbol.fqName == knownNames.kotlinNativeConcurrentWorkerFQName
            {
                switch fallbackName {
                case "execute":
                    return interner.intern("kk_worker_execute")
                // executeAfter is a Kotlin wrapper: its negative-delay
                // validation must run before the private external call.
                case "requestTermination":
                    return interner.intern("kk_worker_request_termination")
                default:
                    break
                }
            }
            if let setMember = runtimeBackedSetMemberCallee(
                memberName: fallback,
                receiverType: receiverType,
                chosenCallee: chosenCallee,
                sema: sema,
                interner: interner
            ) {
                return setMember
            }
            if let listMember = runtimeBackedListMemberCallee(
                memberName: fallback,
                receiverType: receiverType,
                chosenCallee: chosenCallee,
                sema: sema,
                interner: interner
            ) {
                return listMember
            }
            if let progressionMember = runtimeBackedULongProgressionMemberCallee(
                memberName: fallback,
                receiverType: receiverType,
                chosenCallee: chosenCallee,
                sema: sema,
                interner: interner
            ) {
                return progressionMember
            }
            if let externalLinkName = sema.symbols.externalLinkName(for: chosenCallee),
               !externalLinkName.isEmpty
            {
                // A source-backed ListIterator can be implemented by user code.
                // Its inherited synthetic Iterator members must therefore use
                // the same dynamic itable path as the four source-backed members
                // instead of calling the runtime list-iterator bridge directly.
                if isExactListIteratorReceiverType(receiverType, sema: sema, interner: interner),
                   let parentSymbol = sema.symbols.parentSymbol(for: chosenCallee)
                       .flatMap(sema.symbols.symbol),
                   (parentSymbol.fqName == knownNames.kotlinCollectionsIteratorFQName
                       || parentSymbol.fqName == knownNames.kotlinCollectionsListIteratorFQName),
                   fallbackName == "hasNext" || fallbackName == "next"
                {
                    return fallback
                }
                // An ordinary declaration on the exact receiver owns its ABI.
                // The compatibility remap below is only for inherited or
                // synthetic iterator links, not a selected declared member.
                if fallbackName == "iterator",
                   sema.symbols.isSourceBackedSymbol(chosenCallee),
                   !sema.symbols.isSyntheticStubSymbol(chosenCallee),
                   let owner = sema.symbols.parentSymbol(for: chosenCallee),
                   let (_, receiverSymbol) = resolveClassTypeSymbol(
                       sema.types.makeNonNullable(receiverType), sema: sema
                   ), owner == receiverSymbol.id
                {
                    return interner.intern(externalLinkName)
                }
                if fallbackName == "iterator",
                   let collectionIterator = unresolvedCollectionMemberCallee(
                       memberName: fallback,
                       receiverType: receiverType,
                       sema: sema,
                       interner: interner
                   )
                {
                    return collectionIterator
                }
                // Collection.size is source-declared but runtime-backed. When
                // it is inherited by a concrete List/Set/EnumEntries receiver,
                // retain the receiver-specific bridge instead of letting the
                // Collection declaration's generic link erase the nominal kind.
                if fallbackName == "size",
                   let ownerID = sema.symbols.parentSymbol(for: chosenCallee),
                   let owner = sema.symbols.symbol(ownerID),
                   owner.fqName == knownNames.kotlinCollectionsCollectionFQName,
                   let collectionSize = unresolvedCollectionMemberCallee(
                       memberName: fallback,
                       receiverType: receiverType,
                       sema: sema,
                       interner: interner
                   )
                {
                    return collectionSize
                }
                if fallbackName == "firstNotNullOf" || fallbackName == "firstNotNullOfOrNull",
                   sema.symbols.isSourceBackedSymbol(chosenCallee),
                   !sema.symbols.isSyntheticStubSymbol(chosenCallee),
                   let declaredReceiver = sema.symbols.functionSignature(for: chosenCallee)?.receiverType,
                   isGenericKotlinArrayType(
                       sema.types.makeNonNullable(declaredReceiver), sema: sema, interner: interner
                   ) {
                    return interner.intern(externalLinkName)
                }
                // A compiled Kotlin array method has a link from library
                // metadata, not an unresolved runtime-backed member name.
                let hasCompiledArrayMethod = callArgumentCount == 0
                    && sema.symbols.symbol(chosenCallee)?.kind == .function
                    && sema.symbols.isSourceBackedSymbol(chosenCallee)
                    && Self.isSourceBackedLinkName(externalLinkName)
                    && isConcreteArrayLikeType(
                        sema.types.makeNonNullable(receiverType), sema: sema, interner: interner
                    )
                if !hasCompiledArrayMethod,
                   let collectionProperty = unresolvedCollectionMemberCallee(
                    memberName: fallback,
                    receiverType: receiverType,
                    sema: sema,
                    interner: interner
                ) {
                    // The selected imported Iterable reduction has an
                    // executable Kotlin body. The old Sequence bridge has
                    // different empty-collection and iterator semantics.
                    if collectionProperty == interner.intern("kk_sequence_reduce"),
                       isSelectedSourceDeclaration(chosenCallee),
                       sema.symbols.isImportedStdlibSymbol(chosenCallee),
                       Self.isSourceBackedLinkName(externalLinkName),
                       sema.symbols.functionSignature(for: chosenCallee)?.receiverType != nil,
                       sema.importedInlineFunctions.hasBodyAvailable(for: chosenCallee)
                    {
                        return interner.intern(externalLinkName)
                    }
                    return collectionProperty
                }
                if isBroadcastChannelReceiverType(receiverType, sema: sema, interner: interner) {
                    return fallback
                }
                return interner.intern(externalLinkName)
            }
            if sema.symbols.isSourceBackedSymbol(chosenCallee) {
                return fallback
            }
            if let unresolvedSynthetic = unresolvedSyntheticMemberCallee(
                memberName: fallback,
                receiverExpr: receiverExpr,
                receiverType: receiverType,
                argumentCount: callArgumentCount,
                sema: sema,
                interner: interner
            ) {
                return unresolvedSynthetic
            }
            if let collectionProperty = unresolvedCollectionMemberCallee(
                memberName: fallback,
                receiverType: receiverType,
                sema: sema,
                interner: interner
            ) {
                return collectionProperty
            }
            return fallback
        }

        let receiverClassifier = ReceiverClassifier(sema: sema, interner: interner)
        if receiverClassifier.isCoroutineHandleReceiverType(receiverType) {
            switch fallbackName {
            case "await":
                return interner.intern("kk_kxmini_async_await")
            case "join":
                return interner.intern("kk_job_join")
            case "awaitCompletion":
                return interner.intern("kk_job_await_completion")
            case "cancel":
                return argumentCount > 1
                    ? interner.intern("kk_job_cancel_with_cause")
                    : interner.intern("kk_job_cancel")
            case "complete":
                return interner.intern("kk_job_complete")
            case "completeExceptionally":
                return interner.intern("kk_job_complete_exceptionally")
            case "isActive":
                return interner.intern("kk_job_is_active")
            case "isCompleted":
                return interner.intern("kk_job_is_completed")
            case "isCancelled":
                return interner.intern("kk_job_is_cancelled")
            default:
                break
            }
        }
        if receiverClassifier.isChannelReceiverType(receiverType) {
            switch fallbackName {
            case "send":
                return interner.intern("kk_channel_send")
            case "receive":
                return interner.intern("kk_channel_receive")
            default:
                break
            }
        }
        if let collectionProperty = unresolvedCollectionMemberCallee(
            memberName: fallback,
            receiverType: receiverType,
            sema: sema,
            interner: interner
        ) {
            return collectionProperty
        }
        if let mapMember = unresolvedMapMemberCallee(
            memberName: fallback,
            receiverType: receiverType,
            argumentCount: argumentCount,
            sema: sema,
            interner: interner
        ) {
            return mapMember
        }
        if let unresolvedSynthetic = unresolvedSyntheticMemberCallee(
            memberName: fallback,
            receiverExpr: receiverExpr,
            receiverType: receiverType,
            // Arity decisions inside (e.g. `add` vs `add(index,element)`)
            // count *source* arguments. `argumentCount` is the assembled
            // finalArguments count, which a prepended receiver inflates by
            // one and would misroute a one-arg `add` to `__kk_*_add_at`.
            argumentCount: callArgumentCount,
            sema: sema,
            interner: interner
        ) {
            return unresolvedSynthetic
        }
        return fallback
    }

    private func isExactListIteratorReceiverType(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let symbol = resolveClassTypeSymbol(receiverType, sema: sema)?.symbol else {
            return false
        }
        return symbol.kind == .interface
            && symbol.fqName == KnownCompilerNames(interner: interner).kotlinCollectionsListIteratorFQName
    }

    /// `BroadcastChannel` is the first source-backed `SendChannel` implementation.
    /// Its receivers must dispatch through the itable so Kotlin overrides run;
    /// the `kk_channel_*`/`__kk_channel_*` bridges expect a runtime channel
    /// handle and would misinterpret the object pointer (KUU-4376).
    func isBroadcastChannelReceiverType(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let symbol = resolveClassTypeSymbol(receiverType, sema: sema)?.symbol else {
            return false
        }
        return symbol.fqName == KnownCompilerNames(interner: interner).kotlinxCoroutinesBroadcastChannelFQName
    }

    func isChannelRuntimeBridgeCallee(_ callee: SymbolID, sema: SemaModule) -> Bool {
        isChannelRuntimeBridgeName(sema.symbols.externalLinkName(for: callee))
    }

    /// A source-backed `BroadcastChannel` implements the runtime-bridged
    /// `SendChannel`/`Channel` property surface (`isClosedForSend`, ...).
    /// Those getters have no ordinary virtual dispatch target — the interface
    /// excludes runtime-linked properties from its method itable — so the
    /// read must go through the interface's *property* itable slot instead
    /// (KUU-4376). Returns the getter symbol and dispatch kind, or nil when
    /// `callee` is not a channel-bridged interface property accessor.
    func broadcastChannelInterfacePropertyGetterDispatch(
        callee: SymbolID,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> (getterSymbol: SymbolID, kind: KIRDispatchKind)? {
        // Keep unrelated property reads off the per-call Lean FFI path.
        guard isBroadcastChannelReceiverType(receiverType, sema: sema, interner: interner) else {
            return nil
        }
        let receiverSymbol = resolveClassType(receiverType, sema: sema)?.classSymbol
        let broadcastChannelSymbol = sema.symbols.lookup(
            fqName: KnownCompilerNames(interner: interner).kotlinxCoroutinesBroadcastChannelFQName
        )
        let calleeInfo = sema.symbols.symbol(callee)
        let propertySymbol = sema.symbols.accessorOwnerProperty(for: callee)
            ?? (calleeInfo?.kind == .property ? callee : nil)
        let ownerSymbol = propertySymbol.flatMap { sema.symbols.parentSymbol(for: $0) }
        let propertyInfo = propertySymbol.flatMap { sema.symbols.symbol($0) }
        let ownerInfo = ownerSymbol.flatMap { sema.symbols.symbol($0) }
        let calleeKind: LeanBroadcastChannelPropertyGetterDispatchPlanner.CalleeKind = {
            guard let propertySymbol else { return .other }
            if callee == propertySymbol, calleeInfo?.kind == .property {
                return .property
            }
            if let decoded = SyntheticSymbolScheme.decodedPropertyAccessor(callee),
               decoded.property == propertySymbol
            {
                return decoded.kind == .getter ? .getterAccessor : .setterAccessor
            }
            if sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol) == callee {
                return .getterAccessor
            }
            if sema.symbols.extensionPropertySetterAccessor(for: propertySymbol) == callee {
                return .setterAccessor
            }
            return .other
        }()
        let getterSlot: Int? = {
            guard let propertySymbol, let ownerSymbol else { return nil }
            return kirInterfacePropertyGetterSlot(
                interfaceProperty: propertySymbol,
                interfaceSymbol: ownerSymbol,
                sema: sema,
                interner: interner,
                cache: driver.ctx.nominalDispatchCache
            )
        }()
        let extensionGetterSymbol = propertySymbol.flatMap {
            sema.symbols.extensionPropertyGetterAccessor(for: $0)
        }
        let syntheticGetterSymbol = propertySymbol.map {
            SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: $0)
        } ?? .invalid
        let interfaceTypeID = ownerSymbol.map {
            RuntimeTypeCheckToken.stableNominalTypeID(symbol: $0, sema: sema, interner: interner)
        } ?? 0
        guard let plan = LeanBroadcastChannelPropertyGetterDispatchPlanner.plan(
            receiverSymbol: receiverSymbol,
            broadcastChannelSymbol: broadcastChannelSymbol,
            ownerKind: ownerInfo?.kind == .interface ? .interface : .other,
            propertyKind: propertyInfo?.kind == .property ? .property : .other,
            calleeKind: calleeKind,
            propertyHasRuntimeChannelBridge: propertySymbol.map {
                isChannelRuntimeBridgeName(sema.symbols.externalLinkName(for: $0))
            } ?? false,
            accessorHasRuntimeChannelBridge: isChannelRuntimeBridgeCallee(callee, sema: sema),
            getterSlot: getterSlot,
            extensionGetterSymbol: extensionGetterSymbol,
            syntheticGetterSymbol: syntheticGetterSymbol,
            interfaceTypeID: interfaceTypeID
        ) else {
            return nil
        }
        return (
            plan.getterSymbol,
            .itableDynamic(interfaceTypeID: plan.interfaceTypeID, methodSlot: plan.methodSlot)
        )
    }

    func isChannelRuntimeBridgeName(_ linkName: String?) -> Bool {
        guard let linkName else { return false }
        return linkName.hasPrefix("kk_channel_") || linkName.hasPrefix("__kk_channel_")
    }
}
