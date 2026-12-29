extension CollectionLiteralConstructionLoweringPass {
    func rewriteCoreHigherOrderCollectionCall(
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?,
        module: KIRModule,
        lookup: CollectionLiteralLookupTables,
        state: inout CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        // Only List.forEach and Range.map/forEach are handled here.
        // Other collection operations continue through the later rewrite routes.
        guard callee == lookup.mapName || callee == lookup.forEachName,
              arguments.count == 2 || arguments.count == 3
        else { return false }
        let receiverID = arguments[0]
        let lambdaID = arguments[1]

        // List.forEach has precedence over the Range fallback even when
        // both classifications are present.
        let listRuntimeName = callee == lookup.forEachName && state.listExprIDs.contains(receiverID.rawValue)
            ? lookup.collectionHOFRuntimeName(ownerKind: .list, callee: callee, arity: 1)
            : nil
        guard listRuntimeName != nil || state.rangeExprIDs.contains(receiverID.rawValue) else { return false }

        let closureRawID: KIRExprID
        if arguments.count == 3 {
            closureRawID = arguments[2]
        } else {
            let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
            closureRawID = zeroExpr
        }

        let runtimeCallee: InternedString
        if let listRuntimeName {
            runtimeCallee = listRuntimeName
        } else {
            let isCharRange = state.charRangeExprIDs.contains(receiverID.rawValue)
            if callee == lookup.mapName {
                runtimeCallee = lookup.kkRangeMapName
            } else {
                runtimeCallee = isCharRange ? lookup.kkCharRangeForEachName : lookup.kkRangeForEachName
            }
        }
        appendCallWithTrackedResult(
            callee: runtimeCallee, arguments: [receiverID, lambdaID, closureRawID],
            result: result, canThrow: canThrow, thrownResult: thrownResult,
            trackedAs: listRuntimeName == nil && callee == lookup.mapName ? .list : nil,
            module: module, state: &state, loweredBody: &loweredBody
        )
        return true
    }
}
