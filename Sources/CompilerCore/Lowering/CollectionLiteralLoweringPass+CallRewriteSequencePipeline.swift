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

        let sequenceDeclName = sequenceExtensionSimpleName(
            symbol: symbol,
            sema: ctx.sema,
            interner: ctx.interner
        )
        let sequencePlusMinusName = sequenceDeclName ?? callee
        let isSequencePlusMinusCall = sequencePlusMinusName == lookup.plusMemberName
            || sequencePlusMinusName == lookup.plusElementName
            || sequencePlusMinusName == lookup.minusMemberName
            || sequencePlusMinusName == lookup.minusElementName

    if callee == lookup.kkListAsSequenceName || callee == lookup.kkArrayAsSequenceName
        || callee == lookup.kkSequenceMapName || callee == lookup.kkSequenceFilterName
        || callee == lookup.kkSequenceFlatMapName
        || callee == lookup.kkSequenceFlatMapIndexedName
        || callee == lookup.kkSequenceConstrainOnceName
        || callee == lookup.kkSequenceShuffledName || callee == lookup.kkSequenceShuffledRandomName
        || ((callee == lookup.kkSequencePlusName || callee == lookup.kkSequenceMinusName)
            && !isSequencePlusMinusCall)
        || callee == lookup.kkSequenceTakeName || callee == lookup.kkSequenceDropName
        || callee == lookup.kkSequenceTakeWhileName || callee == lookup.kkSequenceDropWhileName
    {
        loweredBody.append(instruction)
        if let result { state.sequenceExprIDs.insert(result.rawValue) }
        return true
    }

    let symbolOperation: LeanSequencePipelineRewritePlanner.Operation?
    if sequenceDeclName == lookup.takeName {
        symbolOperation = .take
    } else if sequenceDeclName == lookup.dropName {
        symbolOperation = .drop
    } else if sequenceDeclName == lookup.takeWhileName {
        symbolOperation = .takeWhile
    } else if sequenceDeclName == lookup.dropWhileName {
        symbolOperation = .dropWhile
    } else {
        symbolOperation = nil
    }
    let calleeOperation: LeanSequencePipelineRewritePlanner.Operation?
    if callee == lookup.takeName {
        calleeOperation = .take
    } else if callee == lookup.dropName {
        calleeOperation = .drop
    } else if callee == lookup.takeWhileName {
        calleeOperation = .takeWhile
    } else if callee == lookup.dropWhileName {
        calleeOperation = .dropWhile
    } else {
        calleeOperation = nil
    }
    let isSequenceLimitCandidate = symbolOperation != nil || (symbol == nil && calleeOperation != nil)
    let receiverID = arguments.first
    let limitPlan: LeanSequencePipelineRewritePlanner.Plan?
    if isSequenceLimitCandidate {
        let lambdaHasCapture = arguments.dropFirst().first.map {
            module.arena.callableValueInfo(for: $0)?.captureArguments.first != nil
        } ?? false
        let hasThrownResult: Bool
        if case let .call(_, _, _, _, _, thrownResult, _, _) = instruction {
            hasThrownResult = thrownResult != nil
        } else {
            hasThrownResult = false
        }
        limitPlan = LeanSequencePipelineRewritePlanner.plan(.init(
            symbolOperation: symbolOperation,
            calleeOperation: calleeOperation,
            hasSymbol: symbol != nil,
            sourceBacked: isSourceBacked(symbol: symbol, ctx: ctx),
            runtimeBox: receiverID.map { state.sequenceRuntimeRepresentation(of: $0) == .runtimeBox } ?? false,
            receiverIsArray: receiverID.map { state.arrayExprIDs.contains($0.rawValue) } ?? false,
            argumentCount: UInt8(clamping: arguments.count),
            lambdaHasCapture: lambdaHasCapture,
            hasThrownResult: hasThrownResult
        ))
    } else {
        limitPlan = nil
    }
    if let limitPlan, let operation = limitPlan.operation {
        guard limitPlan.usesRuntimeBridge, let receiverID else { return false }
        switch operation {
        case .take, .drop:
            let kkName = operation == .take ? lookup.kkSequenceTakeName : lookup.kkSequenceDropName
            let thrownResult: KIRExprID?
            if limitPlan.forwardsThrownResult,
               case let .call(_, _, _, _, _, originalThrownResult, _, _) = instruction {
                thrownResult = originalThrownResult
            } else {
                thrownResult = nil
            }
            loweredBody.append(.call(
                callee: kkName,
                arguments: [receiverID, arguments[1]],
                result: result,
                canThrow: true,
                thrownResult: thrownResult
            ))
        case .takeWhile, .dropWhile:
            guard arguments.count > 1, limitPlan.lambdaContext != .unused else { return false }
            let kkName = operation == .takeWhile ? lookup.kkSequenceTakeWhileName : lookup.kkSequenceDropWhileName
            let expanded = expandSequenceLambdaArgument(
                lambdaExpr: arguments[1],
                module: module,
                ctx: ctx,
                closureContext: limitPlan.lambdaContext,
                loweredBody: &loweredBody
            )
            loweredBody.append(.call(
                callee: kkName,
                arguments: [receiverID, expanded.fnPtr, expanded.closureRaw],
                result: result,
                canThrow: false
            ))
        }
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

    let flatMapOperation = sequenceFlatMapOperation(
        symbol: symbol,
        callee: callee,
        sema: ctx.sema,
        interner: ctx.interner,
        lookup: lookup
    )
    if let operation = flatMapOperation,
       arguments.count == 2 || arguments.count == 3
    {
        let receiverID = arguments[0]
        let callableInfo = module.arena.callableValueInfo(for: arguments[1])
        let callbackForm: LeanSequenceFlatMapPlanner.CallbackForm =
            arguments.count == 3 || (callableInfo != nil && callableInfo?.isFunctionValueBox == false)
            ? .expandedCalleeEnvironment
            : .packedFunctionValue
        let plan = LeanSequenceFlatMapPlanner.authoritativePlan(
            operation: operation,
            callbackForm: callbackForm,
            receiverIsSequence: state.sequenceExprIDs.contains(receiverID.rawValue),
            receiverIsArray: state.arrayExprIDs.contains(receiverID.rawValue),
            isSequenceStdlibFunction: isSequenceFlatMapFunction(
                symbol: symbol,
                operation: operation,
                sema: ctx.sema,
                interner: ctx.interner
            )
        )
        guard plan.action != .preserve else { return false }

        let fnPtr: KIRExprID
        let closureRaw: KIRExprID
        switch plan.action {
        case .preserve:
            return false
        case .unpackPackedFunctionValue:
            let intType = ctx.sema?.types.intType
            fnPtr = module.arena.appendTemporary(type: intType)
            closureRaw = module.arena.appendTemporary(type: intType)
            loweredBody.append(.call(
                callee: ctx.interner.intern("kk_function_value_fn_ptr"),
                arguments: [arguments[1]],
                result: fnPtr,
                canThrow: false
            ))
            loweredBody.append(.call(
                callee: ctx.interner.intern("kk_function_value_closure_raw"),
                arguments: [arguments[1]],
                result: closureRaw,
                canThrow: false
            ))
        case .useExpandedCalleeEnvironment:
            if arguments.count == 3 {
                fnPtr = arguments[1]
                closureRaw = arguments[2]
            } else {
                let expanded = expandSequenceLambdaArgument(
                    lambdaExpr: arguments[1],
                    module: module,
                    ctx: ctx,
                    loweredBody: &loweredBody
                )
                fnPtr = expanded.fnPtr
                closureRaw = expanded.closureRaw
            }
        }

        let runtimeCallee = lookup.collectionHOFRuntimeName(
            ownerKind: .sequence,
            callee: operation == .flatMap ? lookup.flatMapName : lookup.flatMapIndexedName,
            arity: operation == .flatMapIndexed ? 2 : 1
        ) ?? (operation == .flatMap
            ? lookup.kkSequenceFlatMapName
            : lookup.kkSequenceFlatMapIndexedName)
        loweredBody.append(.call(
            callee: runtimeCallee,
            arguments: [receiverID, fnPtr, closureRaw],
            result: result,
            canThrow: false
        ))
        if let result, plan.resultIsSequence {
            state.sequenceExprIDs.insert(result.rawValue)
        }
        return true
    }

    if callee == lookup.shuffledName, arguments.count == 1 || arguments.count == 2 {
        // Representation tracking must not replace a resolved source extension.
        // It may be a user overload with a completely different return type.
        if isSourceBacked(symbol: symbol, ctx: ctx) { return false }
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

    let sequencePlusMinusOperation: LeanSequencePlusMinusRewritePlanner.Operation?
    if sequencePlusMinusName == lookup.plusMemberName {
        sequencePlusMinusOperation = .plus
    } else if sequencePlusMinusName == lookup.plusElementName {
        sequencePlusMinusOperation = .plusElement
    } else if sequencePlusMinusName == lookup.minusMemberName {
        sequencePlusMinusOperation = .minus
    } else if sequencePlusMinusName == lookup.minusElementName {
        sequencePlusMinusOperation = .minusElement
    } else {
        sequencePlusMinusOperation = nil
    }

    if let operation = sequencePlusMinusOperation, arguments.count == 2 {
        let receiverID = arguments[0]
        let argumentID = arguments[1]
        classifyTrackedExprByStaticType(
            argumentID,
            module: module,
            sema: ctx.sema,
            lookup: lookup,
            state: &state
        )
        let argument: LeanSequencePlusMinusRewritePlanner.Argument
        // A resolved `Sequence<T>.plus(element: T)` appends one value,
        // even when T itself is a collection. Its declared (unsubstituted)
        // parameter shape takes precedence over runtime argument tracking.
        if case .plus = operation,
           let symbol, let sema = ctx.sema,
           sema.symbols.isSourceBackedSymbol(symbol),
           sema.symbols.symbol(symbol)?.fqName == [ctx.interner.intern("kotlin"), ctx.interner.intern("sequences"), lookup.plusMemberName],
           let signature = sema.symbols.functionSignature(for: symbol),
           signature.parameterTypes.count == 1,
           case .typeParam = sema.types.kind(of: signature.parameterTypes[0]) {
            argument = .element
        } else if state.sequenceExprIDs.contains(argumentID.rawValue)
            || state.sequenceTypeExprIDs.contains(argumentID.rawValue) {
            argument = .sequence
        } else if state.listExprIDs.contains(argumentID.rawValue) {
            argument = .list
        } else if state.arrayExprIDs.contains(argumentID.rawValue) {
            argument = .array
        } else if state.setExprIDs.contains(argumentID.rawValue) {
            argument = .set
        } else if state.mapExprIDs.contains(argumentID.rawValue) {
            argument = .map
        } else {
            argument = .element
        }
        let plan = LeanSequencePlusMinusRewritePlanner.decide(
            operation: operation,
            receiverIsTracked: state.sequenceExprIDs.contains(receiverID.rawValue),
            argument: argument,
            hasResult: result != nil
        )
        let sequencePlusMinusCallees = SequencePlusMinusRuntimeCallees(
            plus: lookup.kkSequencePlusName,
            minus: lookup.kkSequenceMinusName,
            ofSingle: lookup.kkSequenceOfSingleName
        )

        switch plan.action {
        case .notApplicable:
            return false
        case .preserveSourceCall:
            loweredBody.append(instruction)
        case .plusCollection:
            emitSequencePlusMinusRewrite(
                operation: .plus,
                receiver: receiverID,
                argument: argumentID,
                argumentIsCollection: true,
                result: result,
                arena: module.arena,
                callees: sequencePlusMinusCallees,
                instructions: &loweredBody
            )
        case .plusSingleElement:
            emitSequencePlusMinusRewrite(
                operation: .plus,
                receiver: receiverID,
                argument: argumentID,
                argumentIsCollection: false,
                result: result,
                arena: module.arena,
                callees: sequencePlusMinusCallees,
                instructions: &loweredBody
            )
        case .plusElement:
            loweredBody.append(.call(
                callee: lookup.kkSequencePlusElementName,
                arguments: arguments,
                result: result,
                canThrow: false
            ))
        case .minusElement:
            emitSequencePlusMinusRewrite(
                operation: .minus,
                receiver: receiverID,
                argument: argumentID,
                argumentIsCollection: false,
                result: result,
                arena: module.arena,
                callees: sequencePlusMinusCallees,
                instructions: &loweredBody
            )
        }
        if plan.tracksSequenceResult, let result {
            state.sequenceExprIDs.insert(result.rawValue)
        }
        return true
    }

        return false
    }

    private func expandSequenceLambdaArgument(
        lambdaExpr: KIRExprID,
        module: KIRModule,
        ctx: KIRContext,
        closureContext: LeanSequencePipelineRewritePlanner.LambdaContext? = nil,
        loweredBody: inout KIRLoweringEmitContext
    ) -> (fnPtr: KIRExprID, closureRaw: KIRExprID) {
        if let sema = ctx.sema,
           let info = module.arena.callableValueInfo(for: lambdaExpr) {
            let intType = sema.types.intType
            let fnPtrExpr = module.arena.appendExpr(.symbolRef(info.symbol), type: intType)
            loweredBody.append(.constValue(result: fnPtrExpr, value: .symbolRef(info.symbol)))
            if closureContext == .captured {
                guard let closureRaw = info.captureArguments.first else {
                    preconditionFailure("Lean sequence pipeline plan expected a lambda capture")
                }
                return (fnPtrExpr, closureRaw)
            }
            if closureContext == nil, let closureRaw = info.captureArguments.first {
                return (fnPtrExpr, closureRaw)
            }
            let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: intType)
            loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
            return (fnPtrExpr, zeroExpr)
        }

        if closureContext == .captured {
            preconditionFailure("Lean sequence pipeline plan expected callable lambda metadata")
        }
        let intType = ctx.sema?.types.intType
        let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: intType)
        if intType != nil {
            loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
        }
        return (lambdaExpr, zeroExpr)
    }

    private func isSequenceFlatMapFunction(
        symbol: SymbolID?,
        operation: LeanSequenceFlatMapPlanner.Operation,
        sema: SemaModule?,
        interner: StringInterner
    ) -> Bool {
        guard let symbol,
              let sema,
              let declaration = sema.symbols.symbol(symbol)
        else {
            return true
        }
        let name = operation == .flatMap ? "flatMap" : "flatMapIndexed"
        let expectedName = interner.intern(name)
        return declaration.kind == .function
            && declaration.name == expectedName
            && declaration.fqName == [
                interner.intern("kotlin"),
                interner.intern("sequences"),
                expectedName,
            ]
    }

    private func sequenceFlatMapOperation(
        symbol: SymbolID?,
        callee: InternedString,
        sema: SemaModule?,
        interner: StringInterner,
        lookup: CollectionLiteralLookupTables
    ) -> LeanSequenceFlatMapPlanner.Operation? {
        if callee == lookup.flatMapName { return .flatMap }
        if callee == lookup.flatMapIndexedName { return .flatMapIndexed }

        guard let symbol,
              let sema,
              let declaration = sema.symbols.symbol(symbol),
              declaration.kind == .function,
              declaration.fqName.count == 3,
              declaration.fqName[0] == interner.intern("kotlin"),
              declaration.fqName[1] == interner.intern("sequences")
        else {
            return nil
        }
        if declaration.name == lookup.flatMapName { return .flatMap }
        if declaration.name == lookup.flatMapIndexedName { return .flatMapIndexed }
        return nil
    }
}
