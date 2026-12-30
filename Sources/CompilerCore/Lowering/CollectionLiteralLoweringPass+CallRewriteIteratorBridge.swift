
extension CollectionLiteralConstructionLoweringPass {

    func rewriteArrayAndIteratorBridgeCall(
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
        if arguments.count == 1,
           isSourceBackedPrimitiveArrayFactory(symbol, sema: ctx.sema, interner: ctx.interner),
           let sema = ctx.sema,
           let argumentType = module.arena.exprType(arguments[0]),
           isPrimitiveArrayType(argumentType, sema: sema, interner: ctx.interner)
        {
            let copiedArray = module.arena.appendTemporary(type: argumentType)
            loweredBody.append(.call(callee: lookup.kkArrayCopyOfName, arguments: [arguments[0]], result: copiedArray, canThrow: false))
            let taggedArray = tagArrayValueIfNeeded(
                copiedArray,
                type: result.flatMap { module.arena.exprType($0) } ?? argumentType,
                module: module,
                ctx: ctx,
                loweredBody: &loweredBody
            )
            if let result {
                loweredBody.append(.copy(from: taggedArray, to: result))
            }
            return true
        }

        if isStdlibArrayFactoryCall(symbol: symbol, callee: callee, lookup: lookup, ctx: ctx) {
            let (arrayExpr, _) = appendRuntimeArrayStorage(
                arguments: arguments,
                boxPrimitiveElements: false,
                arrayType: result.flatMap { module.arena.exprType($0) },
                module: module,
                ctx: ctx,
                lookup: lookup,
                loweredBody: &loweredBody
            )
            let taggedArray = tagArrayValueIfNeeded(
                arrayExpr,
                type: result.flatMap { module.arena.exprType($0) },
                module: module,
                ctx: ctx,
                loweredBody: &loweredBody
            )
            if let result {
                loweredBody.append(.copy(from: taggedArray, to: result))
            }
            return true
        }

        guard arguments.count == 1 else { return false }
        let receiver = arguments[0]
        if rewriteIteratorBridgeCall(
            callee: callee,
            receiver: receiver,
            result: result,
            canThrow: canThrow,
            thrownResult: thrownResult,
            module: module,
            ctx: ctx,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        ) {
            return true
        }

        if state.listIteratorExprIDs.contains(receiver.rawValue),
           callee == lookup.hasPreviousName || callee == lookup.previousName
                || callee == lookup.nextIndexName || callee == lookup.previousIndexName {
            let runtimeCallee: InternedString = switch callee {
            case lookup.hasPreviousName:
                lookup.kkListIteratorHasPreviousName
            case lookup.previousName:
                lookup.kkListIteratorPreviousName
            case lookup.nextIndexName:
                lookup.kkListIteratorNextIndexName
            default:
                lookup.kkListIteratorPreviousIndexName
            }
            if callee == lookup.previousName {
                appendListIteratorNextWithUnboxing(
                    callee: runtimeCallee,
                    arguments: arguments,
                    result: result,
                    canThrow: true,
                    thrownResult: thrownResult,
                    module: module,
                    ctx: ctx,
                    loweredBody: &loweredBody
                )
            } else {
                loweredBody.append(.call(callee: runtimeCallee, arguments: arguments, result: result, canThrow: false))
            }
            return true
        }

        return false
    }

    private func rewriteIteratorBridgeCall(
        callee: InternedString,
        receiver: KIRExprID,
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?,
        module: KIRModule,
        ctx: KIRContext,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        let inputCallee: LeanParser.IteratorBridgeCallee
        switch callee {
        case lookup.kkListIteratorName: inputCallee = .listIterator
        case lookup.kkRangeIteratorName: inputCallee = .rangeIterator
        case lookup.kkRangeHasNextName: inputCallee = .rangeHasNext
        case lookup.kkIteratorBuilderHasNextName: inputCallee = .iteratorHasNext
        case lookup.kkRangeNextName: inputCallee = .rangeNext
        case lookup.kkIteratorNextName: inputCallee = .iteratorNext
        case lookup.listIteratorMemberName: inputCallee = .listIteratorMember
        case lookup.iteratorName: inputCallee = .iteratorMember
        default: return false
        }

        let id = receiver.rawValue
        let plan = requireLeanResult(LeanParser.iteratorBridgePlan(
            inputCallee,
            ulongRange: state.ulongRangeExprIDs.contains(id),
            uintType: module.arena.exprType(receiver) == ctx.sema?.types.uintType,
            list: state.listExprIDs.contains(id),
            set: state.setExprIDs.contains(id),
            map: state.mapExprIDs.contains(id),
            ulongRangeIterator: state.ulongRangeIteratorExprIDs.contains(id),
            listIterator: state.listIteratorExprIDs.contains(id),
            mapIterator: state.mapIteratorExprIDs.contains(id),
            builder: state.iteratorBuilderExprIDs.contains(id)
        ))
        if let result {
            switch plan.kind {
            case .none: break
            case .list: state.listIteratorExprIDs.insert(result.rawValue)
            case .map: state.mapIteratorExprIDs.insert(result.rawValue)
            case .ulongRange: state.ulongRangeIteratorExprIDs.insert(result.rawValue)
            case .builder: state.iteratorBuilderExprIDs.insert(result.rawValue)
            }
        }

        let runtimeCallee: InternedString
        switch plan.action {
        case .unchanged:
            return false
        case .copyReceiver:
            if let result { loweredBody.append(.copy(from: receiver, to: result)) }
            return true
        case .listIterator: runtimeCallee = lookup.kkListIteratorName
        case .mapIterator: runtimeCallee = lookup.kkMapIteratorName
        case .ulongRangeIterator: runtimeCallee = lookup.kkULongRangeIteratorName
        case .uintRangeIterator: runtimeCallee = ctx.interner.intern("__kk_uint_range_iterator")
        case .listHasNext: runtimeCallee = lookup.kkListIteratorHasNextName
        case .mapHasNext: runtimeCallee = lookup.kkMapIteratorHasNextName
        case .ulongRangeHasNext: runtimeCallee = lookup.kkULongRangeHasNextName
        case .builderHasNext: runtimeCallee = lookup.kkIteratorBuilderHasNextName
        case .listNext: runtimeCallee = lookup.kkListIteratorNextName
        case .mapNext: runtimeCallee = lookup.kkMapIteratorNextName
        case .ulongRangeNext: runtimeCallee = lookup.kkULongRangeNextName
        case .builderNext: runtimeCallee = lookup.kkIteratorBuilderNextName
        case .iteratorNext: runtimeCallee = lookup.kkIteratorNextName
        }

        let bridgeCanThrow = plan.thrownChannel == .preserve && canThrow
        let bridgeThrownResult = plan.thrownChannel == .discard ? nil : thrownResult
        if plan.action == .listNext {
            appendListIteratorNextWithUnboxing(
                callee: runtimeCallee,
                arguments: [receiver],
                result: result,
                canThrow: bridgeCanThrow,
                thrownResult: bridgeThrownResult,
                module: module,
                ctx: ctx,
                loweredBody: &loweredBody
            )
        } else {
            loweredBody.append(.call(
                callee: runtimeCallee,
                arguments: [receiver],
                result: result,
                canThrow: bridgeCanThrow,
                thrownResult: bridgeThrownResult
            ))
        }
        return true
    }

    private func tagArrayValueIfNeeded(
        _ array: KIRExprID,
        type: TypeID?,
        module: KIRModule,
        ctx: KIRContext,
        loweredBody: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        guard let sema = ctx.sema,
              let typeID = runtimeArrayNominalTypeID(type, sema: sema, interner: ctx.interner)
        else {
            return array
        }
        let intType = sema.types.intType
        let typeIDExpr = module.arena.appendExpr(.intLiteral(typeID), type: intType)
        loweredBody.append(.constValue(result: typeIDExpr, value: .intLiteral(typeID)))
        let taggedArray = module.arena.appendTemporary(type: module.arena.exprType(array))
        loweredBody.append(.call(
            callee: ctx.interner.intern("kk_array_tag_type"),
            arguments: [array, typeIDExpr],
            result: taggedArray,
            canThrow: false
        ))
        return appendRuntimeArrayComponentTag(
            taggedArray, arrayType: type, sema: sema, arena: module.arena,
            interner: ctx.interner, instructions: &loweredBody
        )
    }

    private func appendListIteratorNextWithUnboxing(
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?,
        module: KIRModule,
        ctx: KIRContext,
        loweredBody: inout KIRLoweringEmitContext
    ) {
        if let result,
           let resultTypeID = module.arena.exprType(result),
           let types = ctx.sema?.types,
           let unboxCallee = BoxingCalleeTable(interner: ctx.interner).unboxCallee(
               for: resultTypeID,
               types: types,
               requireNonNull: true
           )
        {
            let tempBoxed = module.arena.appendTemporary(type: nil
            )
            loweredBody.append(.call(callee: callee, arguments: arguments, result: tempBoxed, canThrow: canThrow, thrownResult: thrownResult))
            emitNonThrowingCall(
                callee: unboxCallee,
                arg: tempBoxed,
                result: result,
                into: &loweredBody
            )
        } else {
            loweredBody.append(.call(callee: callee, arguments: arguments, result: result, canThrow: canThrow, thrownResult: thrownResult))
        }
    }
}
