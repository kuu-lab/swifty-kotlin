// swiftlint:disable file_length

extension CollectionVirtualCallRewriteLoweringPass {
    func rewriteSequenceVirtualCall(
        symbol: SymbolID?,
        callee: InternedString,
        receiver: KIRExprID,
        arguments: [KIRExprID],
        result: KIRExprID?,
        origCanThrow: Bool,
        origThrownResult: KIRExprID?,
        module: KIRModule,
        lookup: CollectionLiteralLookupTables,
        context: VirtualCallRewriteContext,
        state: inout CollectionRewriteState,
        loweredBody: inout KIRLoweringEmitContext
    ) -> Bool {
        if SourceBackedCalleeResolution(symbol: symbol, sema: context.sema) == .sourceBacked {
            return false
        }

        let sequencePlusMinusCallees = SequencePlusMinusRuntimeCallees(
            plus: lookup.kkSequencePlusName,
            minus: lookup.kkSequenceMinusName,
            ofSingle: lookup.kkSequenceOfSingleName
        )

        if callee == lookup.plusMemberName, arguments.count == 1, state.contains(.sequence, receiver) {
            let argID = arguments[0]
            let isArgCollection = state.contains(.list, argID)
                || state.contains(.sequence, argID)
                || state.contains(.array, argID)
            emitSequencePlusMinusRewrite(
                operation: .plus,
                receiver: receiver,
                argument: argID,
                argumentIsCollection: isArgCollection,
                result: result,
                arena: module.arena,
                callees: sequencePlusMinusCallees,
                instructions: &loweredBody
            )
            state.tagResult(.sequence, result)
            return true
        }

        if callee == lookup.plusElementName, arguments.count == 1, state.contains(.sequence, receiver) {
            loweredBody.append(.call(callee: lookup.kkSequencePlusElementName, arguments: [receiver, arguments[0]], result: result, canThrow: false))
            state.tagResult(.sequence, result)
            return true
        }

        // Iterable.minusElement(element) returns a List, even when the receiver
        // is tracked through the generic Iterable interface.
        if callee == lookup.minusMemberName || callee == lookup.minusElementName,
           arguments.count == 1,
           state.contains(.sequence, receiver)
        {
            let argID = arguments[0]
            let isArgCollection = state.contains(.list, argID)
                || state.contains(.sequence, argID)
                || state.contains(.array, argID)
            let rewriteResult = emitSequencePlusMinusRewrite(
                operation: .minus,
                receiver: receiver,
                argument: argID,
                argumentIsCollection: isArgCollection,
                result: result,
                arena: module.arena,
                callees: sequencePlusMinusCallees,
                instructions: &loweredBody
            )
            guard case .emitted = rewriteResult else {
                return false
            }
            state.tagResult(.sequence, result)
            return true
        }

        return false
    }
}
