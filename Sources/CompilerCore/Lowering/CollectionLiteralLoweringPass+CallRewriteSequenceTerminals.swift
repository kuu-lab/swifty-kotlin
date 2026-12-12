extension CollectionLiteralConstructionLoweringPass {
    func rewriteSequenceTerminalCall(
        symbol: SymbolID?,
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?,
        module: KIRModule,
        ctx: KIRContext,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        let declaration = symbol.flatMap { ctx.sema?.symbols.symbol($0) }
        let declarationFQName = declaration?.fqName
            .map(ctx.interner.resolve)
            .joined(separator: ".")
        let receiverRepresentation = arguments.first.map { state.sequenceRuntimeRepresentation(of: $0) }
        let decision = LeanSequenceTerminalPlanner.authoritativeDecision(.init(
            calleeName: ctx.interner.resolve(callee),
            declarationFQName: declarationFQName,
            hasResolvedSymbol: symbol != nil,
            isFunctionSymbol: declaration?.kind == .function,
            sourceBackedSymbol: isSourceBacked(symbol: symbol, ctx: ctx),
            hasReceiver: !arguments.isEmpty,
            receiver: receiverRepresentation.map {
                switch $0 {
                case .runtimeBox: .runtimeBox
                case .sourceObject: .sourceObject
                case .notSequence: .notSequence
                case .unknown: .unknown
                }
            } ?? .notSequence,
            argumentCount: arguments.count
        ))
        if decision.action == .preserveSourceCall {
            return false
        }
        if decision.action == .rewriteRuntimeCall,
           let terminal = decision.terminal,
           let receiverID = arguments.first
        {
            loweredBody.append(.call(
                callee: ctx.interner.intern(terminal.runtimeCallee),
                arguments: [receiverID],
                result: result,
                canThrow: true,
                thrownResult: thrownResult
            ))
            return true
        }

    if callee == lookup.toSetName, arguments.count == 1 {
        let receiverID = arguments[0]
        if state.sequenceExprIDs.contains(receiverID.rawValue) {
            appendCallWithTrackedResult(
                callee: lookup.kkSequenceToSetName,
                arguments: [receiverID],
                result: result,
                canThrow: false,
                thrownResult: nil,
                trackedAs: .set,
                module: module,
                state: &state,
                loweredBody: &loweredBody
            )
            return true
        }
    }

    if callee == lookup.toMapName, arguments.count == 1 {
        let receiverID = arguments[0]
        if state.sequenceExprIDs.contains(receiverID.rawValue) {
            let thrownExpr = thrownResult ?? module.arena.appendTemporary(type: nil)
            appendCallWithTrackedResult(
                callee: lookup.kkSequenceToMapName,
                arguments: [receiverID],
                result: result,
                canThrow: true,
                thrownResult: thrownExpr,
                trackedAs: .map,
                module: module,
                state: &state,
                loweredBody: &loweredBody
            )
            return true
        }
    }

    if callee == lookup.maxName || callee == lookup.maxOrNullName || callee == lookup.minOrNullName {
        if arguments.count == 1 {
            let receiverID = arguments[0]
            if state.sequenceExprIDs.contains(receiverID.rawValue) {
                let kkName: InternedString
                if callee == lookup.maxName {
                    kkName = lookup.kkSequenceMaxName
                } else {
                    kkName = callee == lookup.maxOrNullName
                        ? lookup.kkSequenceMaxOrNullName
                        : lookup.kkSequenceMinOrNullName
                }
                let hofResult = module.arena.appendTemporary(type: nil
                )
                loweredBody.append(.call(callee: kkName, arguments: [receiverID], result: hofResult, canThrow: canThrow, thrownResult: thrownResult))
                if let result {
                    loweredBody.append(.copy(from: hofResult, to: result))
                }
                return true
            }
        }
    }

    if callee == lookup.flattenName, arguments.count == 1 {
        let receiverID = arguments[0]
        if state.sequenceExprIDs.contains(receiverID.rawValue) {
            loweredBody.append(.call(callee: lookup.kkSequenceFlattenName, arguments: [receiverID], result: result, canThrow: false))
            if let result { state.sequenceExprIDs.insert(result.rawValue) }
            return true
        }
    }

    if callee == lookup.reversedName || callee == lookup.asReversedName, arguments.count == 1 {
        let receiverID = arguments[0]
        if callee == lookup.reversedName, state.rangeExprIDs.contains(receiverID.rawValue) {
            if state.ulongRangeExprIDs.contains(receiverID.rawValue) {
                return false
            }
            let transformResult = module.arena.appendTemporary(type: nil
            )
            let reversedName = lookup.kkRangeReversedName
            loweredBody.append(.call(callee: reversedName, arguments: [receiverID], result: transformResult, canThrow: false))
            if let result {
                state.rangeExprIDs.insert(result.rawValue)
                state.rangeExprIDs.insert(transformResult.rawValue)
                if state.ulongRangeExprIDs.contains(receiverID.rawValue) {
                    state.ulongRangeExprIDs.insert(transformResult.rawValue)
                    state.ulongRangeExprIDs.insert(result.rawValue)
                }
                loweredBody.append(.copy(from: transformResult, to: result))
            }
            return true
        }
    }

    if callee == lookup.toListName, arguments.count == 1 {
        let receiverID = arguments[0]
        if state.sequenceExprIDs.contains(receiverID.rawValue),
           !state.arrayExprIDs.contains(receiverID.rawValue)
        {
            appendCallWithTrackedResult(
                callee: lookup.kkSequenceToListName,
                arguments: [receiverID],
                result: result,
                canThrow: true,
                thrownResult: nil,
                trackedAs: .list,
                module: module,
                state: &state,
                loweredBody: &loweredBody
            )
            return true
        }
        if state.arrayExprIDs.contains(receiverID.rawValue) {
            appendCallWithTrackedResult(
                callee: lookup.kkArrayToListName,
                arguments: [receiverID],
                result: result,
                canThrow: false,
                thrownResult: nil,
                trackedAs: .list,
                module: module,
                state: &state,
                loweredBody: &loweredBody
            )
            return true
        }
        if state.rangeExprIDs.contains(receiverID.rawValue) {
            if state.ulongRangeExprIDs.contains(receiverID.rawValue) {
                return false
            }
            let toListResult = module.arena.appendTemporary(type: nil
            )
            let rangeToListCallee: InternedString
            if state.charRangeExprIDs.contains(receiverID.rawValue) {
                rangeToListCallee = lookup.kkCharRangeToListName
            } else {
                rangeToListCallee = lookup.kkRangeToListName
            }
            loweredBody.append(.call(callee: rangeToListCallee, arguments: [receiverID], result: toListResult, canThrow: false))
            if let result {
                state.listExprIDs.insert(result.rawValue)
                state.listExprIDs.insert(toListResult.rawValue)
                loweredBody.append(.copy(from: toListResult, to: result))
            }
            return true
        }
    }

        return false
    }
}
