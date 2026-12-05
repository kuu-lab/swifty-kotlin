extension CollectionLiteralConstructionLoweringPass {
    func rewriteAccumulationHigherOrderCollectionCall(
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
        let operation: LeanSequenceAccumulationRewritePlanner.Operation
        if callee == lookup.kkSequenceReduceIndexedName {
            operation = .reduceIndexed
        } else if callee == lookup.kkSequenceReduceIndexedOrNullName {
            operation = .reduceIndexedOrNull
        } else {
            return false
        }

        let isTrackedRuntimeSequence = arguments.first.map {
            state.sequenceExprIDs.contains($0.rawValue)
        } ?? false
        guard let argumentCount = UInt8(exactly: arguments.count) else { return false }
        let decision = LeanSequenceAccumulationRewritePlanner.authoritativeDecision(
            .init(
                operation: operation,
                isTrackedRuntimeSequence: isTrackedRuntimeSequence,
                argumentCount: Int(argumentCount)
            )
        )

        let kkName: InternedString
        switch decision.action {
        case .notApplicable:
            return false
        case .reduceIndexed:
            kkName = lookup.kkSequenceReduceIndexedName
        case .reduceIndexedOrNull:
            kkName = lookup.kkSequenceReduceIndexedOrNullName
        }

        guard arguments.count >= 2, let receiverID = arguments.first else { return false }
        let lambdaID = arguments[1]
        let closureRawID: KIRExprID
        switch decision.closureEnvironment {
        case .synthesizeZero:
            let emptyEnvironment = module.arena.appendExpr(.intLiteral(0), type: nil)
            loweredBody.append(.constValue(result: emptyEnvironment, value: .intLiteral(0)))
            closureRawID = emptyEnvironment
        case .forwardArgument:
            guard arguments.count == 3 else { return false }
            closureRawID = arguments[2]
        }

        let callResult = result ?? module.arena.appendTemporary(type: nil)
        loweredBody.append(.call(
            callee: kkName,
            arguments: [receiverID, lambdaID, closureRawID],
            result: callResult,
            canThrow: canThrow,
            thrownResult: thrownResult
        ))
        return true
    }
}
