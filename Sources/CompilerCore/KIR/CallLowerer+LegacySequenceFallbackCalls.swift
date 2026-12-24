extension CallLowerer {

    private static let throwingSequenceSingleArgCallees: Set<String> = [
        "kk_sequence_elementAt",
        "kk_sequence_min", "kk_sequence_max",
        "kk_sequence_none",
        "kk_sequence_onEach", "kk_sequence_onEachIndexed",
        "kk_sequence_reduceOrNull", "kk_sequence_reduce",
        "kk_sequence_reduceRight", "kk_sequence_reduceRightIndexed",
        "kk_sequence_reduceRightOrNull", "kk_sequence_reduceRightIndexedOrNull",
    ]

    private static let lambdaSplitSequenceSingleArgCallees: Set<String> = [
        "kk_sequence_reduceOrNull",
        "kk_sequence_reduceRightIndexed", "kk_sequence_reduceRightOrNull",
        "kk_sequence_reduceRight", "kk_sequence_reduce",
        "kk_sequence_reduceRightIndexedOrNull",
    ]

    func lowerLegacySequenceIterableSingleArgFallback(
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        isSourceBackedTerminalCall: Bool,
        loweredReceiverID: KIRExprID,
        normalizedArgIDs: [KIRExprID],
        result: KIRExprID,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard args.count == 1, !isSourceBackedTerminalCall else { return nil }
        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        let useSequenceRuntimeForCollectionFallback = isSequenceLikeType(nonNullReceiverType, sema: sema, interner: interner)
        let useIterableRuntimeForCollectionFallback = (sema.bindings.isCollectionExpr(receiverExpr)
                || isIterableOrCollectionInterfaceType(nonNullReceiverType, sema: sema, interner: interner))
            && !isConcreteCollectionLikeType(nonNullReceiverType, sema: sema, interner: interner)
        if useSequenceRuntimeForCollectionFallback || useIterableRuntimeForCollectionFallback {
            let runtimeCallee: String?
            switch interner.resolve(calleeName) {
            case "elementAt": runtimeCallee = "kk_sequence_elementAt"
            case "min": runtimeCallee = "kk_sequence_min"
            case "max": runtimeCallee = "kk_sequence_max"
            case "none": runtimeCallee = "kk_sequence_none"
            case "requireNoNulls": runtimeCallee = "kk_sequence_requireNoNulls"
            case "onEach": runtimeCallee = "kk_sequence_onEach"
            case "onEachIndexed": runtimeCallee = "kk_sequence_onEachIndexed"
            case "plus":
                if let firstArg = args.first {
                    let argType = sema.types.makeNonNullable(
                        sema.bindings.exprTypes[firstArg.expr] ?? sema.types.anyType
                    )
                    runtimeCallee = (sema.bindings.isCollectionExpr(firstArg.expr)
                        || isSequenceLikeType(argType, sema: sema, interner: interner)
                        || isIterableOrCollectionInterfaceType(argType, sema: sema, interner: interner)
                        || isConcreteCollectionLikeType(argType, sema: sema, interner: interner))
                        ? "kk_sequence_plus"
                        : "kk_sequence_plus_element"
                } else {
                    runtimeCallee = "kk_sequence_plus_element"
                }
            case "reduceOrNull": runtimeCallee = "kk_sequence_reduceOrNull"
            case "reduceRight": runtimeCallee = "kk_sequence_reduceRight"
            case "reduce": runtimeCallee = "kk_sequence_reduce"
            case "reduceRightIndexed": runtimeCallee = "kk_sequence_reduceRightIndexed"
            case "reduceRightOrNull": runtimeCallee = "kk_sequence_reduceRightOrNull"
            case "reduceRightIndexedOrNull": runtimeCallee = "kk_sequence_reduceRightIndexedOrNull"
            case "shuffled":
                // The single source argument is retained or expanded by HOF adaptation.
                runtimeCallee = normalizedArgIDs.count == 1 ? "kk_sequence_shuffled_random" : nil
            default: runtimeCallee = nil
            }
            if let runtimeCallee {
                let canThrow = Self.throwingSequenceSingleArgCallees.contains(runtimeCallee)
                var runtimeArguments = [loweredReceiverID] + normalizedArgIDs
                if Self.lambdaSplitSequenceSingleArgCallees.contains(runtimeCallee),
                   normalizedArgIDs.count == 1
                {
                    let (fnPtrExpr, envPtrExpr) = splitCallableLambdaArgument(
                        normalizedArgIDs[0],
                        sema: sema,
                        arena: arena,
                        interner: interner,
                        instructions: &instructions
                    )
                    runtimeArguments = [loweredReceiverID, fnPtrExpr, envPtrExpr]
                }
                instructions.append(.call(callee: interner.intern(runtimeCallee), arguments: runtimeArguments, result: result, canThrow: canThrow))
                return result
            }
        }
        return nil
    }

    func lowerLegacySequenceIterableZeroArgFallback(
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        isSourceBackedTerminalCall: Bool,
        loweredReceiverID: KIRExprID,
        result: KIRExprID,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard args.isEmpty, !isSourceBackedTerminalCall else { return nil }
        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        let useSequenceRuntimeForTerminalFallback = isSequenceLikeType(
                nonNullReceiverType,
                sema: sema,
                interner: interner
            )
        let useIterableRuntimeForTerminalFallback = (sema.bindings.isCollectionExpr(receiverExpr)
            || isIterableOrCollectionInterfaceType(nonNullReceiverType, sema: sema, interner: interner))
            && !isConcreteCollectionLikeType(nonNullReceiverType, sema: sema, interner: interner)
        if useSequenceRuntimeForTerminalFallback || useIterableRuntimeForTerminalFallback {
            let toListID = interner.intern("toList")
            let firstID = interner.intern("first")
            let lastOrNullID = interner.intern("lastOrNull")

            let seqFirstCallee = interner.intern("kk_sequence_first")
            let seqLastOrNullCallee = interner.intern("kk_sequence_lastOrNull")
            let seqToListCallee = interner.intern("kk_sequence_to_list")

            let runtimeCallee: InternedString? = switch calleeName {
            case toListID:
                useIterableRuntimeForTerminalFallback
                    ? interner.intern("__kk_collection_toList")
                    : seqToListCallee
            case firstID:
                seqFirstCallee
            case lastOrNullID:
                seqLastOrNullCallee
            default:
                nil
            }
            if let runtimeCallee {
                let canThrow = runtimeCallee == seqFirstCallee
                    || runtimeCallee == seqLastOrNullCallee
                    || runtimeCallee == seqToListCallee
                if runtimeCallee == interner.intern("__kk_collection_toList") {
                    let thrown = arena.appendTemporary(type: sema.types.nullableAnyType)
                    instructions.append(.call(callee: runtimeCallee, arguments: [loweredReceiverID], result: result, canThrow: true, thrownResult: thrown))
                    let continueLabel = driver.ctx.makeLoopLabel()
                    let rethrowLabel = driver.ctx.makeLoopLabel()
                    instructions.append(.jumpIfNotNull(value: thrown, target: rethrowLabel))
                    instructions.append(.jump(continueLabel))
                    instructions.append(.label(rethrowLabel))
                    instructions.append(.rethrow(value: thrown))
                    instructions.append(.label(continueLabel))
                } else {
                    instructions.append(.call(callee: runtimeCallee, arguments: [loweredReceiverID], result: result, canThrow: canThrow))
                }
                return result
            }
        }
        return nil
    }

}
