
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

        guard let receiverID = arguments.first else { return false }
        let rewrite: (callee: InternedString, arguments: [KIRExprID], canThrow: Bool, thrownResult: KIRExprID?)
        if (callee == lookup.firstName || callee == lookup.lastName || callee == lookup.endExclusiveName),
           arguments.count == 1, state.rangeExprIDs.contains(receiverID.rawValue)
        {
            let kkName: InternedString = switch callee {
            case lookup.firstName: lookup.kkRangeFirstName
            case lookup.lastName: lookup.kkRangeLastName
            case lookup.endExclusiveName: lookup.kkRangeEndExclusiveName
            default: callee
            }
            rewrite = (
                kkName, [receiverID], callee == lookup.endExclusiveName,
                callee == lookup.endExclusiveName ? thrownResult : nil
            )
        } else if callee == lookup.getName, arguments.count == 2,
                  state.listExprIDs.contains(receiverID.rawValue)
        {
            rewrite = (lookup.kkListGetName, arguments, canThrow, thrownResult)
        } else if callee == lookup.getName, arguments.count == 2,
                  state.mapExprIDs.contains(receiverID.rawValue)
        {
            rewrite = (lookup.kkMapGetName, arguments, canThrow, thrownResult)
        } else if callee == lookup.containsName, arguments.count == 2,
                  state.setExprIDs.contains(receiverID.rawValue)
        {
            rewrite = (lookup.kkSetContainsName, arguments, false, nil)
        } else if callee == lookup.addName, arguments.count == 2,
                  state.setExprIDs.contains(receiverID.rawValue)
        {
            rewrite = (lookup.kkMutableSetAddName, arguments, false, nil)
        } else if callee == lookup.removeName, arguments.count == 2,
                  state.setExprIDs.contains(receiverID.rawValue)
        {
            rewrite = (lookup.kkMutableSetRemoveName, arguments, false, nil)
        } else if callee == lookup.sumName, arguments.count == 1,
                  state.rangeExprIDs.contains(receiverID.rawValue)
        {
            guard !state.ulongRangeExprIDs.contains(receiverID.rawValue) else { return false }
            rewrite = (lookup.kkRangeSumName, [receiverID], false, nil)
        } else {
            return false
        }

        loweredBody.append(.call(
            callee: rewrite.callee,
            arguments: rewrite.arguments,
            result: result,
            canThrow: rewrite.canThrow,
            thrownResult: rewrite.thrownResult
        ))
        return true
    }
}
