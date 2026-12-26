extension CollectionLiteralConstructionLoweringPass {
    private func shouldPreserveSourceBackedCall(
        symbol: SymbolID?,
        arguments: [KIRExprID],
        module: KIRModule,
        state: CollectionRewriteState,
        ctx: KIRContext
    ) -> Bool {
        sourceBackedPreservation.preserves(
            resolution: SourceBackedCalleeResolution(symbol: symbol, sema: ctx.sema),
            sequenceRuntimeRepresentation: sequenceRuntimeRepresentationForCall(
                symbol: symbol,
                receiver: arguments.first,
                state: state,
                module: module,
                sema: ctx.sema,
                interner: ctx.interner
            )
        )
    }

    func lowerCallInstruction(
        instruction: KIRInstruction,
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
    ) {
        if callee == lookup.kkSequenceRequireNoNullsName, let result {
            state.sequenceExprIDs.insert(result.rawValue)
        }
        if rewriteFactoryAndBuilderCall(
            symbol: symbol,
            callee: callee,
            arguments: arguments,
            result: result,
            thrownResult: thrownResult,
            module: module,
            ctx: ctx,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        ) {
            // Concrete-class collection constructors (`LinkedHashSet()`,
            // `HashMap()`, ...) are rewritten to runtime factories whose
            // returned boxes never pass `kk_object_new`, so the
            // constructor-site vtable registrations never ran for them.
            // Register the nominal vtable implementations on the box so an
            // open member dispatch (e.g. `LinkedHashSet.size`) resolves
            // instead of trapping at `kk_vtable_lookup`. No-ops for
            // interface-typed results.
            appendFactoryResultVtableRegistrations(
                result: result,
                module: module,
                ctx: ctx,
                loweredBody: &loweredBody
            )
            return
        }

        if rewriteFileCall(
            symbol: symbol,
            callee: callee,
            arguments: arguments,
            result: result,
            canThrow: canThrow,
            thrownResult: thrownResult,
            module: module,
            lookup: lookup,
            loweredBody: &loweredBody
        ) {
            return
        }

        // An explicit argument to a selected ordinary declaration is not a
        // member or extension receiver. Keep these calls out of shape-based
        // collection pipeline, terminal and HOF rewrites. Calls already
        // bound to a distinct runtime entry point keep their adapter path.
        if let symbol, let symbols = ctx.sema?.symbols,
           symbols.symbol(symbol)?.name == callee,
           !symbols.isSyntheticStubSymbol(symbol),
           // Source-backed primitive factories deliberately defer vararg packing
           // to the array construction rewrite below. Even one scalar is a
           // vararg element, not a normalized argument for the inline body.
           !isSourceBackedPrimitiveArrayFactory(symbol, sema: ctx.sema, interner: ctx.interner),
           let signature = symbols.functionSignature(for: symbol),
           signature.receiverType == nil, signature.parameterTypes.count == arguments.count {
            loweredBody.append(instruction)
            return
        }

        // The nullable receiver is part of a selected source extension's
        // signature. The receiver's non-null collection representation cannot
        // turn that ordinary iterator call into a runtime bridge.
        let isMarkedBackwardIteratorCall = arguments.count == 1
            && state.listIteratorExprIDs.contains(arguments[0].rawValue)
            && (callee == lookup.hasPreviousName || callee == lookup.previousName
                || callee == lookup.nextIndexName || callee == lookup.previousIndexName)
        if callee == lookup.iteratorName || callee == lookup.listIteratorMemberName || isMarkedBackwardIteratorCall,
           let symbol, let sema = ctx.sema,
           sema.symbols.isSourceBackedSymbol(symbol),
           !sema.symbols.isSyntheticStubSymbol(symbol),
           let receiver = sema.symbols.functionSignature(for: symbol)?.receiverType,
           sema.types.canHoldNull(receiver)
        {
            loweredBody.append(instruction)
            return
        }

        if rewriteArrayAndIteratorBridgeCall(
            symbol: symbol,
            callee: callee,
            arguments: arguments,
            result: result,
            canThrow: canThrow,
            thrownResult: thrownResult,
            module: module,
            ctx: ctx,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        ) {
            return
        }

        // A resolved destination extension owns its call. In particular, a
        // user extension on a runtime-backed Sequence is not an unresolved
        // collection operation just because it has the same short name.
        if (callee == lookup.toCollectionName && symbol != nil) || shouldPreserveSourceBackedCall(
            symbol: symbol,
            arguments: arguments,
            module: module,
            state: state,
            ctx: ctx
        ) {
            loweredBody.append(instruction)
            return
        }

        if rewriteCollectionMemberCall(
            callee: callee,
            arguments: arguments,
            result: result,
            canThrow: canThrow,
            thrownResult: thrownResult,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        ) {
            return
        }

        if rewriteSequenceCollectionCall(
            symbol: symbol,
            callee: callee,
            arguments: arguments,
            result: result,
            canThrow: canThrow,
            thrownResult: thrownResult,
            instruction: instruction,
            module: module,
            ctx: ctx,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        ) {
            return
        }

        if rewriteHigherOrderCollectionCall(
            callee: callee,
            arguments: arguments,
            result: result,
            canThrow: canThrow,
            thrownResult: thrownResult,
            module: module,
            ctx: ctx,
            lookup: lookup,
            state: &state,
            loweredBody: &loweredBody
        ) {
            return
        }

        loweredBody.append(instruction)
    }
}
