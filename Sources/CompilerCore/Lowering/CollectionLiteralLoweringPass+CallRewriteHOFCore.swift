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
        guard callee == lookup.mapName || callee == lookup.forEachName,
              arguments.count == 2 || arguments.count == 3
        else { return false }
        let receiverID = arguments[0]
        let lambdaID = arguments[1]

        guard state.contains(.range, receiverID),
              callee == lookup.mapName || !state.contains(.list, receiverID)
        else { return false }

        let closureRawID: KIRExprID
        if arguments.count == 3 {
            closureRawID = arguments[2]
        } else {
            let zeroExpr = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
            closureRawID = zeroExpr
        }

        let runtimeCallee = callee == lookup.mapName ? lookup.kkRangeMapName
            : (state.contains(.charRange, receiverID) ? lookup.kkCharRangeForEachName : lookup.kkRangeForEachName)
        appendCallWithTrackedResult(
            callee: runtimeCallee, arguments: [receiverID, lambdaID, closureRawID],
            result: result, canThrow: canThrow, thrownResult: thrownResult,
            trackedAs: callee == lookup.mapName ? .list : nil,
            module: module, state: &state, loweredBody: &loweredBody
        )
        return true
    }
}
