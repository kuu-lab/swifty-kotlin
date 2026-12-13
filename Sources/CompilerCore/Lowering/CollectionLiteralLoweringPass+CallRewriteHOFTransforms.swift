
extension CollectionLiteralLoweringSupport {
    private func isGenericKotlinArrayExpr(
        _ expr: KIRExprID,
        module: KIRModule,
        sema: SemaModule?,
        interner: StringInterner
    ) -> Bool {
        guard let sema,
              let typeID = module.arena.exprType(expr),
              let (_, symbol) = resolveClassTypeSymbol(
                  sema.types.makeNonNullable(typeID),
                  sema: sema
              )
        else {
            return false
        }
        let kotlinArrayFQName = [interner.intern("kotlin"), interner.intern("Array")]
        return symbol.fqName == kotlinArrayFQName
    }

    func makeWindowedTransformBridgeArguments(
        receiver: KIRExprID,
        windowedArguments: [KIRExprID],
        module: KIRModule,
        sema: SemaModule?,
        loweredBody: inout KIRLoweringEmitContext
    ) -> [KIRExprID]? {
        func zeroLiteral() -> KIRExprID {
            let expr = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: expr, value: .intLiteral(0)))
            return expr
        }

        func oneLiteral() -> KIRExprID {
            let expr = module.arena.appendExpr(.intLiteral(1), type: nil)
            loweredBody.append(.constValue(result: expr, value: .intLiteral(1)))
            return expr
        }

        let callableFlags = windowedArguments.map { exprID in
            if module.arena.callableValueInfoByExprID[exprID] != nil {
                return true
            }
            if let sema,
               let type = module.arena.exprType(exprID),
               case .functionType = sema.types.kind(of: sema.types.makeNonNullable(type))
            {
                return true
            }
            if case .externSymbolAddress? = module.arena.expr(exprID) {
                return true
            }
            return false
        }

        guard case let .accepted(plan) = LeanWindowedTransformBridgePlanner.decision(
            callableFlags: callableFlags
        ) else {
            return nil
        }

        let closureRawID = plan.closureArgumentIndex.map { windowedArguments[$0] } ?? zeroLiteral()
        let sizeID = windowedArguments[0]
        let stepID = plan.stepArgumentIndex.map { windowedArguments[$0] } ?? oneLiteral()
        let partialID = plan.partialWindowsArgumentIndex.map { windowedArguments[$0] } ?? zeroLiteral()

        return [receiver, sizeID, stepID, partialID, windowedArguments[plan.callableIndex], closureRawID]
    }

    func rewriteTransformHigherOrderCollectionCall(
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
    let listGroupingCallee: ListGroupingRewriteCallee? = if callee == lookup.groupByName {
        .groupBy
    } else if callee == lookup.associateByName {
        .associateBy
    } else {
        nil
    }
    if let listGroupingCallee,
       let plan = ListGroupingRewritePlan.make(
           callee: listGroupingCallee,
           argumentCount: arguments.count,
           receiverIsList: arguments.first.map { state.listExprIDs.contains($0.rawValue) } ?? false,
           hasDestination: result != nil
       )
    {
        var orderedArguments: [KIRExprID] = []
        orderedArguments.reserveCapacity(plan.arguments.count)
        for argument in plan.arguments {
            switch argument {
            case let .source(index):
                orderedArguments.append(arguments[index])
            case .zero:
                let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
                loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
                orderedArguments.append(zeroExpr)
            }
        }

        let runtimeCallee: InternedString = switch plan.target {
        case .groupBy: lookup.kkListGroupByName
        case .groupByTransform: lookup.kkListGroupByTransformName
        case .associateBy: lookup.kkListAssociateByName
        case .associateByTransform: lookup.kkListAssociateByTransformName
        }
        let callResult = module.arena.appendTemporary(type: nil)
        loweredBody.append(.call(
            callee: runtimeCallee,
            arguments: orderedArguments,
            result: callResult,
            canThrow: canThrow,
            thrownResult: thrownResult
        ))
        for step in plan.postCallSteps {
            switch step {
            case .trackDestinationAsMap:
                guard let result else {
                    preconditionFailure("Lean requested List grouping destination tracking without a destination")
                }
                plan.resultKind.insert(result, into: &state)
            case .trackCallResultAsMap:
                plan.resultKind.insert(callResult, into: &state)
            case .copyToDestination:
                guard let result else {
                    preconditionFailure("Lean requested a List grouping copy without a destination")
                }
                loweredBody.append(.copy(from: callResult, to: result))
            }
        }
        return true
    }

    if callee == lookup.associateWithName || callee == lookup.associateName {
        if arguments.count == 2 || arguments.count == 3 {
            let receiverID = arguments[0]
            let lambdaID = arguments[1]
            if state.listExprIDs.contains(receiverID.rawValue) {
                let closureRawID: KIRExprID
                if arguments.count == 3 {
                    closureRawID = arguments[2]
                } else {
                    let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
                    loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
                    closureRawID = zeroExpr
                }
                let kkName: InternedString = switch callee {
                case lookup.associateWithName: lookup.kkListAssociateWithName
                case lookup.associateName: lookup.kkListAssociateName
                default: callee
                }
                let hofResult = module.arena.appendTemporary(type: nil
                )
                loweredBody.append(.call(
                    callee: kkName,
                    arguments: [receiverID, lambdaID, closureRawID],
                    result: hofResult,
                    canThrow: canThrow,
                    thrownResult: thrownResult
                ))

                if let result {
                    state.mapExprIDs.insert(result.rawValue)
                    state.mapExprIDs.insert(hofResult.rawValue)
                }
                if let result {
                    loweredBody.append(.copy(from: hofResult, to: result))
                }
                return true
            }
        }
    }

    if callee == lookup.toCollectionName, arguments.count == 2 {
        let receiverID = arguments[0]
        let destID = arguments[1]
        let plan = LeanToCollectionRewritePlanner.plan(.init(
            receiverIsList: state.listExprIDs.contains(receiverID.rawValue),
            receiverIsSet: state.setExprIDs.contains(receiverID.rawValue),
            receiverIsArray: state.arrayExprIDs.contains(receiverID.rawValue),
            receiverIsSequence: state.sequenceExprIDs.contains(receiverID.rawValue),
            destinationIsList: state.listExprIDs.contains(destID.rawValue),
            destinationIsSet: state.setExprIDs.contains(destID.rawValue)
        ))
        let runtimeCallee: InternedString
        switch plan.runtime {
        case .collection:
            runtimeCallee = lookup.kkCollectionToCollectionName
        case .sequence:
            runtimeCallee = lookup.kkSequenceToCollectionName
        case .none:
            return false
        }
        guard plan.aliasesDestination else { return false }

        let hofResult = module.arena.appendTemporary(type: nil)
        loweredBody.append(.call(callee: runtimeCallee, arguments: [receiverID, destID], result: hofResult, canThrow: false))
        if let result {
            switch plan.resultKind {
            case .list:
                state.listExprIDs.insert(result.rawValue)
                state.listExprIDs.insert(hofResult.rawValue)
            case .set:
                state.setExprIDs.insert(result.rawValue)
                state.setExprIDs.insert(hofResult.rawValue)
            case .untracked:
                break
            }
            loweredBody.append(.copy(from: hofResult, to: result))
        }
        return true
    }

    // list *To variants with [receiver, dest, lambda, closureRaw?]
    if callee == lookup.associateByToName || callee == lookup.associateWithToName
        || callee == lookup.groupByToName
    {
        if arguments.count == 3 || arguments.count == 4,
           state.listExprIDs.contains(arguments[0].rawValue)
        {
            let receiverID = arguments[0]
            let destID = arguments[1]
            let lambdaID = arguments[2]
            let closureRawID: KIRExprID
            if arguments.count == 4 {
                closureRawID = arguments[3]
            } else {
                let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
                loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
                closureRawID = zeroExpr
            }
            let kkName: InternedString = switch callee {
            case lookup.associateByToName: lookup.kkListAssociateByToName
            case lookup.associateWithToName: lookup.kkListAssociateWithToName
            case lookup.groupByToName: lookup.kkListGroupByToName
            default: callee
            }
            let hofResult = module.arena.appendTemporary(type: nil
            )
            loweredBody.append(.call(
                callee: kkName,
                arguments: [receiverID, destID, lambdaID, closureRawID],
                result: hofResult,
                canThrow: canThrow,
                thrownResult: thrownResult
            ))
            if let result {
                state.mapExprIDs.insert(result.rawValue)
                state.mapExprIDs.insert(hofResult.rawValue)
                loweredBody.append(.copy(from: hofResult, to: result))
            }
            return true
        }
    }

    if callee == lookup.windowedName, arguments.count >= 3 {
        let receiverID = arguments[0]
        let supportsReceiver = state.listExprIDs.contains(receiverID.rawValue)
            || state.setExprIDs.contains(receiverID.rawValue)
            || state.arrayExprIDs.contains(receiverID.rawValue)
        if supportsReceiver,
           let bridgeArguments = makeWindowedTransformBridgeArguments(
               receiver: receiverID,
               windowedArguments: Array(arguments.dropFirst()),
               module: module,
               sema: ctx.sema,
               loweredBody: &loweredBody
           )
        {
            let hofResult = module.arena.appendTemporary(type: nil
            )
            loweredBody.append(.call(
                callee: lookup.kkListWindowedTransformBridgeName,
                arguments: bridgeArguments,
                result: hofResult,
                canThrow: canThrow,
                thrownResult: thrownResult
            ))
            if let result {
                state.listExprIDs.insert(result.rawValue)
                state.listExprIDs.insert(hofResult.rawValue)
                loweredBody.append(.copy(from: hofResult, to: result))
            }
            return true
        }
    }

    let operation: LeanCollectionHOFRewritePlanner.Operation?
    if callee == lookup.zipName {
        operation = .zip
    } else if callee == lookup.zipWithNextName {
        operation = .zipWithNext
    } else if callee == lookup.unzipName {
        operation = .unzip
    } else {
        operation = nil
    }
    guard let operation, let receiverID = arguments.first else {
        return false
    }

    let otherIsGenericKotlinArray = operation == .zip && arguments.count > 1
        ? isGenericKotlinArrayExpr(arguments[1], module: module, sema: ctx.sema, interner: ctx.interner)
        : false
    let rewritePlan = LeanCollectionHOFRewritePlanner.plan(
        operation: operation,
        argumentCount: arguments.count,
        receiverIsTrackedList: state.listExprIDs.contains(receiverID.rawValue),
        otherIsGenericKotlinArray: otherIsGenericKotlinArray,
        hasResult: result != nil,
        canThrow: canThrow,
        hasThrownResult: thrownResult != nil
    )
    guard rewritePlan.rewrite != .none else {
        return false
    }

    func argument(at index: Int?) -> KIRExprID? {
        guard let index, arguments.indices.contains(index) else { return nil }
        return arguments[index]
    }

    var bridgeArguments = [receiverID]
    if let otherIndex = rewritePlan.otherArgumentIndex {
        guard let other = argument(at: otherIndex) else { return false }
        bridgeArguments.append(other)
    }
    if let transformIndex = rewritePlan.transformArgumentIndex {
        guard let transform = argument(at: transformIndex) else { return false }
        bridgeArguments.append(transform)
    }
    if rewritePlan.synthesizeEnvironment {
        let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
        loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
        bridgeArguments.append(zeroExpr)
    } else if let environmentIndex = rewritePlan.environmentArgumentIndex {
        guard let environment = argument(at: environmentIndex) else { return false }
        bridgeArguments.append(environment)
    }

    let bridge: InternedString
    switch rewritePlan.rewrite {
    case .zip: bridge = lookup.kkListZipBridgeName
    case .zipTransform: bridge = lookup.kkListZipTransformBridgeName
    case .unzip: bridge = lookup.kkListUnzipName
    case .zipWithNext: bridge = lookup.kkListZipWithNextBridgeName
    case .zipWithNextTransform: bridge = lookup.kkListZipWithNextTransformBridgeName
    case .none: return false
    }
    let hofResult = module.arena.appendTemporary(type: nil)
    loweredBody.append(.call(
        callee: bridge,
        arguments: bridgeArguments,
        result: hofResult,
        canThrow: rewritePlan.canThrow,
        thrownResult: rewritePlan.forwardsThrownResult ? thrownResult : nil
    ))
    if let result {
        if rewritePlan.tracksListResult {
            state.listExprIDs.insert(result.rawValue)
            state.listExprIDs.insert(hofResult.rawValue)
        }
        if rewritePlan.copiesResult {
            loweredBody.append(.copy(from: hofResult, to: result))
        }
    }
    return true
    }
}
