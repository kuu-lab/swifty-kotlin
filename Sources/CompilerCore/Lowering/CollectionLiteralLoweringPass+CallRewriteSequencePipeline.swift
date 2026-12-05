extension CollectionLiteralConstructionLoweringPass {
    func rewriteSequencePipelineCall(
        symbol: SymbolID?,
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        instruction: KIRInstruction,
        module: KIRModule,
        ctx: KIRContext,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        if callee == lookup.asSequenceName {
            let receiverID = arguments.first
            let receiverRaw = receiverID?.rawValue
            let receiverHasTrackedClassification: Bool
            if let receiverRaw {
                receiverHasTrackedClassification = state.listExprIDs.contains(receiverRaw)
                    || state.setExprIDs.contains(receiverRaw)
                    || state.mapExprIDs.contains(receiverRaw)
                    || state.arrayExprIDs.contains(receiverRaw)
                    || state.sequenceExprIDs.contains(receiverRaw)
                    || state.stringExprIDs.contains(receiverRaw)
                    || state.sequenceTypeExprIDs.contains(receiverRaw)
            } else {
                receiverHasTrackedClassification = false
            }
            let staticKind = receiverID.flatMap { receiver in
                receiverHasTrackedClassification ? nil : trackedStaticTypeKind(
                    of: receiver,
                    module: module,
                    sema: ctx.sema,
                    lookup: lookup
                )
            }
            let isResolvedSymbol = symbol.flatMap { ctx.sema?.symbols.symbol($0) } != nil
            let externalLinkNameIsEmpty: Bool
            if let symbol, isResolvedSymbol, let sema = ctx.sema {
                externalLinkNameIsEmpty = (sema.symbols.externalLinkName(for: symbol) ?? "").isEmpty
            } else {
                externalLinkNameIsEmpty = false
            }
            let decision = LeanSequenceAsSequencePlanner.authoritativeDecision(.init(
                isAsSequence: true,
                argumentCount: arguments.count,
                receiverHasTrackedClassification: receiverHasTrackedClassification,
                receiverArrayTracked: receiverRaw.map(state.arrayExprIDs.contains) ?? false,
                receiverListTracked: receiverRaw.map(state.listExprIDs.contains) ?? false,
                receiverStaticKind: staticKind,
                sourceBackedSymbol: isSourceBacked(symbol: symbol, ctx: ctx),
                receiverRuntimeBox: receiverID.map {
                    state.sequenceRuntimeRepresentation(of: $0) == .runtimeBox
                } ?? false,
                symbolResolved: isResolvedSymbol,
                externalLinkNameIsEmpty: externalLinkNameIsEmpty,
                resultExists: result != nil
            ))

            if decision.trackReceiverStaticKind {
                guard let receiverID, let staticKind else {
                    preconditionFailure("Lean selected static collection tracking without a receiver type")
                }
                state.tag(receiverID, as: staticKind)
            }

            switch decision.action {
            case .arrayBridge:
                guard let receiverID else {
                    preconditionFailure("Lean selected the array sequence bridge without a receiver")
                }
                loweredBody.append(.call(
                    callee: lookup.kkArrayAsSequenceName,
                    arguments: [receiverID],
                    result: result,
                    canThrow: false
                ))
                if decision.trackSequenceResult {
                    guard let result else {
                        preconditionFailure("Lean selected sequence result tracking without a result")
                    }
                    state.sequenceExprIDs.insert(result.rawValue)
                }
                return true
            case .listBridge:
                guard let receiverID else {
                    preconditionFailure("Lean selected the list sequence bridge without a receiver")
                }
                loweredBody.append(.call(
                    callee: lookup.kkListAsSequenceName,
                    arguments: [receiverID],
                    result: result,
                    canThrow: false
                ))
                if decision.trackSequenceResult {
                    guard let result else {
                        preconditionFailure("Lean selected sequence result tracking without a result")
                    }
                    state.sequenceExprIDs.insert(result.rawValue)
                }
                return true
            case .deferToSource:
                return false
            case .preserveUnboundCall, .preserveResolvedCall, .preserveResolvedUnlinkedCall:
                loweredBody.append(instruction)
                return true
            case .notApplicable:
                break
            }
        }

        // STDLIB-pipeline §5 / KSP-441〜447: If the resolved callee is a bundled
        // Kotlin source declaration, only a confirmed RuntimeSequenceBox may
        // enter the runtime bridge path. A source object, a non-Sequence
        // receiver, or unknown provenance must keep the original source call;
        // static `Sequence` type alone is not enough to select a bridge.
        if isSourceBacked(symbol: symbol, ctx: ctx),
           let receiverID = arguments.first,
           state.sequenceRuntimeRepresentation(of: receiverID) != .runtimeBox {
            return false
        }

    if callee == lookup.kkListAsSequenceName || callee == lookup.kkArrayAsSequenceName
        || callee == lookup.kkSequenceMapName || callee == lookup.kkSequenceFilterName
        || callee == lookup.kkSequenceFlatMapName
        || callee == lookup.kkSequenceFlatMapIndexedName
        || callee == lookup.kkSequenceConstrainOnceName
        || callee == lookup.kkSequenceShuffledName || callee == lookup.kkSequenceShuffledRandomName
        || callee == lookup.kkSequencePlusName || callee == lookup.kkSequenceMinusName
        || callee == lookup.kkSequenceTakeName || callee == lookup.kkSequenceDropName
        || callee == lookup.kkSequenceTakeWhileName || callee == lookup.kkSequenceDropWhileName
    {
        loweredBody.append(instruction)
        if let result { state.sequenceExprIDs.insert(result.rawValue) }
        return true
    }

    if callee == lookup.constrainOnceName, arguments.count == 1 {
        let receiverID = arguments[0]
        if state.sequenceExprIDs.contains(receiverID.rawValue) {
            loweredBody.append(.call(callee: lookup.kkSequenceConstrainOnceName, arguments: [receiverID], result: result, canThrow: false))
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return true
        }
    }

    // The bundled source iterator cannot propagate an exception thrown from
    // hasNext(), so the runtime pipeline step (which sets outThrown) is kept.
    if callee == lookup.requireNoNullsName, arguments.count == 1,
       let kkName = lookup.collectionHOFRuntimeName(ownerKind: .sequence, callee: callee, arity: 0) {
        loweredBody.append(.call(callee: kkName, arguments: arguments, result: result, canThrow: false))
        if let result { state.sequenceExprIDs.insert(result.rawValue) }
        return true
    }

    if callee == lookup.mapName || callee == lookup.filterName,
       arguments.count == 2 || arguments.count == 3
    {
        let receiverID = arguments[0]
        if state.sequenceRuntimeRepresentation(of: receiverID) == .runtimeBox,
           !state.arrayExprIDs.contains(receiverID.rawValue)
        {
            let kkName = lookup.collectionHOFRuntimeName(ownerKind: .sequence, callee: callee, arity: 1) ?? callee
            let expanded = expandSequenceLambdaArgument(
                lambdaExpr: arguments[1],
                module: module,
                ctx: ctx,
                loweredBody: &loweredBody
            )
            loweredBody.append(.call(callee: kkName, arguments: [receiverID, expanded.fnPtr, expanded.closureRaw], result: result, canThrow: false))
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return true
        }
    }

    // KUU-3850: `take`/`drop`/`takeWhile`/`dropWhile` would otherwise run the
    // bundled `object : Sequence`/`object : Iterator` wrappers — a generated
    // GC-framed hasNext/next pair per element on top of the underlying
    // iterator dispatch. The runtime step forms stay lazy, keep the eager
    // `require(n >= 0)` contract via outThrown, and propagate producer
    // exceptions through the same outThrown channel.
    //
    // kklib-imported stdlib callees arrive as `kk_fn_*` link names, so the
    // resolved `kotlin.sequences`/`kotlin.collections` declaration is matched
    // as well as the plain callee name.
    let sequenceDeclName = sequenceExtensionSimpleName(
        symbol: symbol,
        sema: ctx.sema,
        interner: ctx.interner
    )
    let isTakeCall = sequenceDeclName == lookup.takeName
        || (symbol == nil && callee == lookup.takeName)
    let isDropCall = sequenceDeclName == lookup.dropName
        || (symbol == nil && callee == lookup.dropName)
    if isTakeCall || isDropCall, arguments.count == 2 {
        let receiverID = arguments[0]
        if state.sequenceRuntimeRepresentation(of: receiverID) == .runtimeBox,
           !state.arrayExprIDs.contains(receiverID.rawValue)
        {
            var origThrownResult: KIRExprID?
            if case let .call(_, _, _, _, _, thrownResult, _, _) = instruction {
                origThrownResult = thrownResult
            }
            let kkName = isTakeCall
                ? lookup.kkSequenceTakeName : lookup.kkSequenceDropName
            loweredBody.append(.call(
                callee: kkName,
                arguments: [receiverID, arguments[1]],
                result: result,
                canThrow: true,
                thrownResult: origThrownResult
            ))
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return true
        }
    }

    let isTakeWhileCall = sequenceDeclName == lookup.takeWhileName
        || (symbol == nil && callee == lookup.takeWhileName)
    let isDropWhileCall = sequenceDeclName == lookup.dropWhileName
        || (symbol == nil && callee == lookup.dropWhileName)
    if isTakeWhileCall || isDropWhileCall,
       arguments.count == 2 || arguments.count == 3
    {
        let receiverID = arguments[0]
        if state.sequenceRuntimeRepresentation(of: receiverID) == .runtimeBox,
           !state.arrayExprIDs.contains(receiverID.rawValue)
        {
            let kkName = isTakeWhileCall
                ? lookup.kkSequenceTakeWhileName : lookup.kkSequenceDropWhileName
            let expanded = expandSequenceLambdaArgument(
                lambdaExpr: arguments[1],
                module: module,
                ctx: ctx,
                loweredBody: &loweredBody
            )
            loweredBody.append(.call(
                callee: kkName,
                arguments: [receiverID, expanded.fnPtr, expanded.closureRaw],
                result: result,
                canThrow: false
            ))
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return true
        }
    }

    if callee == lookup.flatMapName || callee == lookup.flatMapIndexedName,
       arguments.count == 2 || arguments.count == 3
    {
        let receiverID = arguments[0]
        if state.sequenceExprIDs.contains(receiverID.rawValue),
           !state.arrayExprIDs.contains(receiverID.rawValue)
        {
            let arity = callee == lookup.flatMapIndexedName ? 2 : 1
            let kkName = lookup.collectionHOFRuntimeName(ownerKind: .sequence, callee: callee, arity: arity) ?? callee
            let expanded = expandSequenceLambdaArgument(
                lambdaExpr: arguments[1],
                module: module,
                ctx: ctx,
                loweredBody: &loweredBody
            )
            loweredBody.append(.call(callee: kkName, arguments: [receiverID, expanded.fnPtr, expanded.closureRaw], result: result, canThrow: false))
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return true
        }
    }

    if callee == lookup.flatMapName,
       arguments.count == 2 || arguments.count == 3
    {
        let receiverID = arguments[0]
        if state.sequenceExprIDs.contains(receiverID.rawValue) {
            loweredBody.append(.call(callee: lookup.kkSequenceFlatMapName, arguments: arguments, result: result, canThrow: false))
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return true
        }
    }

    if callee == lookup.flatMapIndexedName,
       arguments.count == 2 || arguments.count == 3
    {
        let receiverID = arguments[0]
        if state.sequenceExprIDs.contains(receiverID.rawValue) {
            loweredBody.append(.call(callee: lookup.kkSequenceFlatMapIndexedName, arguments: arguments, result: result, canThrow: false))
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return true
        }
    }

    if callee == lookup.shuffledName, arguments.count == 1 || arguments.count == 2 {
        let receiverID = arguments[0]
        if state.sequenceExprIDs.contains(receiverID.rawValue) {
            let kkName = arguments.count == 2
                ? lookup.kkSequenceShuffledRandomName
                : lookup.kkSequenceShuffledName
            loweredBody.append(.call(callee: kkName, arguments: arguments, result: result, canThrow: false))
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return true
        }
    }

    let sequencePlusMinusCallees = SequencePlusMinusRuntimeCallees(
        plus: lookup.kkSequencePlusName,
        minus: lookup.kkSequenceMinusName,
        ofSingle: lookup.kkSequenceOfSingleName
    )

    if callee == lookup.plusMemberName, arguments.count == 2 {
        let receiverID = arguments[0]
        if state.sequenceExprIDs.contains(receiverID.rawValue) {
            let argID = arguments[1]
            // Only sequence/list/array are supported by
            // kk_sequence_plus at the ABI level (not Set/Map).
            let isArgCollection = state.listExprIDs.contains(argID.rawValue)
                || state.sequenceExprIDs.contains(argID.rawValue)
                || state.arrayExprIDs.contains(argID.rawValue)
            emitSequencePlusMinusRewrite(
                operation: .plus,
                receiver: receiverID,
                argument: argID,
                argumentIsCollection: isArgCollection,
                result: result,
                arena: module.arena,
                callees: sequencePlusMinusCallees,
                instructions: &loweredBody
            )
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return true
        }
    }

    if callee == lookup.plusElementName, arguments.count == 2 {
        let receiverID = arguments[0]
        if state.sequenceExprIDs.contains(receiverID.rawValue) {
            loweredBody.append(.call(callee: lookup.kkSequencePlusElementName, arguments: arguments, result: result, canThrow: false))
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return true
        }
    }

    if callee == lookup.minusMemberName || callee == lookup.minusElementName, arguments.count == 2 {
        let receiverID = arguments[0]
        if state.sequenceExprIDs.contains(receiverID.rawValue) {
            let argID = arguments[1]
            let isArgCollection = state.listExprIDs.contains(argID.rawValue)
                || state.sequenceExprIDs.contains(argID.rawValue)
                || state.arrayExprIDs.contains(argID.rawValue)
            let rewriteResult = emitSequencePlusMinusRewrite(
                operation: .minus,
                receiver: receiverID,
                argument: argID,
                argumentIsCollection: isArgCollection,
                result: result,
                arena: module.arena,
                callees: sequencePlusMinusCallees,
                instructions: &loweredBody
            )
            guard case .emitted = rewriteResult else {
                loweredBody.append(instruction)
                return true
            }
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return true
        }
    }

        return false
    }

    private func expandSequenceLambdaArgument(
        lambdaExpr: KIRExprID,
        module: KIRModule,
        ctx: KIRContext,
        loweredBody: inout KIRLoweringEmitContext
    ) -> (fnPtr: KIRExprID, closureRaw: KIRExprID) {
        if let sema = ctx.sema,
           let info = module.arena.callableValueInfo(for: lambdaExpr) {
            let intType = sema.types.intType
            let fnPtrExpr = module.arena.appendExpr(.symbolRef(info.symbol), type: intType)
            loweredBody.append(.constValue(result: fnPtrExpr, value: .symbolRef(info.symbol)))
            if let closureRaw = info.captureArguments.first {
                return (fnPtrExpr, closureRaw)
            }
            let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: intType)
            loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
            return (fnPtrExpr, zeroExpr)
        }

        let intType = ctx.sema?.types.intType
        let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: intType)
        if intType != nil {
            loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
        }
        return (lambdaExpr, zeroExpr)
    }
}
