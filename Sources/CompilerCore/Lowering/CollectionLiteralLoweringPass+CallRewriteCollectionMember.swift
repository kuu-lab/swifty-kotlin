
extension CollectionLiteralConstructionLoweringPass {

    func rewriteCollectionMemberCall(
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        let operation: LeanCollectionMemberRewritePlanner.Operation?
        switch callee {
        case lookup.sizeName: operation = .size
        case lookup.countName: operation = .count
        case lookup.isEmptyName: operation = .isEmpty
        default: operation = nil
        }

        if let operation {
            let receiverID = arguments.first
            let plan = LeanCollectionMemberRewritePlanner.plan(
                operation: operation,
                argumentCount: arguments.count,
                facts: LeanCollectionMemberRewritePlanner.TrackedFacts(
                    list: receiverID.map { state.listExprIDs.contains($0.rawValue) } ?? false,
                    map: receiverID.map { state.mapExprIDs.contains($0.rawValue) } ?? false,
                    set: receiverID.map { state.setExprIDs.contains($0.rawValue) } ?? false,
                    array: receiverID.map { state.arrayExprIDs.contains($0.rawValue) } ?? false,
                    range: receiverID.map { state.rangeExprIDs.contains($0.rawValue) } ?? false,
                    ulongRange: receiverID.map { state.ulongRangeExprIDs.contains($0.rawValue) } ?? false
                )
            )
            guard plan.target != .sourceFallback,
                  arguments.count == 1,
                  let receiverID
            else {
                return false
            }

            let replacementCallee: InternedString? = switch plan.target {
            case .listSize: lookup.kkListSizeName
            case .mapSize: lookup.kkMapSizeName
            case .setSize: lookup.kkSetSizeName
            case .arraySize: lookup.kkArraySizeName
            case .rangeCount: lookup.kkRangeCountName
            case .listIsEmpty: lookup.kkListIsEmptyName
            case .setIsEmpty: lookup.kkSetIsEmptyName
            case .mapIsEmpty: lookup.kkMapIsEmptyName
            case .rangeIsEmpty: lookup.kkRangeIsEmptyName
            case .sourceFallback: nil
            }
            guard let replacementCallee else { return false }
            loweredBody.append(.call(
                callee: replacementCallee,
                arguments: [receiverID],
                result: result,
                canThrow: false,
                thrownResult: plan.preserveThrownResult ? thrownResult : nil
            ))
            return true
        }

        if callee == lookup.firstName || callee == lookup.lastName
            || callee == lookup.endExclusiveName
        {
            if arguments.count == 1 {
                let receiverID = arguments[0]
                if state.rangeExprIDs.contains(receiverID.rawValue),
                   callee == lookup.firstName || callee == lookup.lastName || callee == lookup.endExclusiveName
                {
                    let kkName: InternedString = switch callee {
                    case lookup.firstName: lookup.kkRangeFirstName
                    case lookup.lastName: lookup.kkRangeLastName
                    case lookup.endExclusiveName: lookup.kkRangeEndExclusiveName
                    default: callee
                    }
                    loweredBody.append(.call(
                        callee: kkName,
                        arguments: [receiverID],
                        result: result,
                        canThrow: callee == lookup.endExclusiveName,
                        thrownResult: callee == lookup.endExclusiveName ? thrownResult : nil
                    ))
                    return true
                }
            }
        }

        if callee == lookup.getName {
            if arguments.count == 2 {
                let receiverID = arguments[0]
                if state.listExprIDs.contains(receiverID.rawValue) {
                    loweredBody.append(.call(
                        callee: lookup.kkListGetName,
                        arguments: arguments,
                        result: result,
                        canThrow: canThrow,
                        thrownResult: thrownResult
                    ))
                    return true
                }
                if state.mapExprIDs.contains(receiverID.rawValue) {
                    loweredBody.append(.call(
                        callee: lookup.kkMapGetName,
                        arguments: arguments,
                        result: result,
                        canThrow: canThrow,
                        thrownResult: thrownResult
                    ))
                    return true
                }
            }
        }

        if callee == lookup.containsName {
            if arguments.count == 2 {
                let receiverID = arguments[0]
                if state.setExprIDs.contains(receiverID.rawValue) {
                    loweredBody.append(.call(callee: lookup.kkSetContainsName, arguments: arguments, result: result, canThrow: false))
                    return true
                }
            }
        }

        if callee == lookup.addName {
            if arguments.count == 2 {
                let receiverID = arguments[0]
                if state.setExprIDs.contains(receiverID.rawValue) {
                    loweredBody.append(.call(callee: lookup.kkMutableSetAddName, arguments: arguments, result: result, canThrow: false))
                    return true
                }
            }
        }

        if callee == lookup.removeName {
            if arguments.count == 2 {
                let receiverID = arguments[0]
                if state.setExprIDs.contains(receiverID.rawValue) {
                    loweredBody.append(.call(callee: lookup.kkMutableSetRemoveName, arguments: arguments, result: result, canThrow: false))
                    return true
                }
            }
        }

        if callee == lookup.sumName {
            if arguments.count == 1 {
                let receiverID = arguments[0]
                if state.rangeExprIDs.contains(receiverID.rawValue) {
                    if state.ulongRangeExprIDs.contains(receiverID.rawValue) {
                        return false
                    }
                    loweredBody.append(.call(callee: lookup.kkRangeSumName, arguments: [receiverID], result: result, canThrow: false))
                    return true
                }
            }
        }

        return false
    }
}
