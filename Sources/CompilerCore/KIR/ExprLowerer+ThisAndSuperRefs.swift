extension ExprLowerer {
    func lowerSuperRefExpr(
        exprID: ExprID,
        label: InternedString?,
        boundType: TypeID?,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        if let label,
           let ownerSymbol = sema.bindings.identifierSymbol(for: exprID)
        {
            if let receiverExprID = driver.ctx.qualifiedThisReceiverExprID(for: label) {
                return receiverExprID
            }
            if let receiverExprID = driver.ctx.localValue(for: ownerSymbol) {
                return receiverExprID
            }
            let outerChainStart = memberExtensionDispatchReceiverExprID(sema: sema)
                ?? driver.ctx.capturedOuterReceiverExprID(reaching: ownerSymbol, sema: sema)
                ?? driver.ctx.activeImplicitReceiverExprID()
            if let receiverExprID = outerChainStart,
               let outerReceiverExprID = resolveOuterChainValue(
                   from: receiverExprID,
                   to: ownerSymbol,
                   sema: sema,
                   arena: arena,
                   interner: interner,
                   instructions: &instructions
               )
            {
                return outerReceiverExprID
            }
        }
        if let boundType,
           let (_, superClassSymbol) = resolveClassTypeSymbol(boundType, sema: sema),
           let dispatchReceiver = memberExtensionDispatchReceiverExprID(sema: sema)
               ?? driver.ctx.capturedOuterReceiverExprID(reaching: superClassSymbol.id, sema: sema)
        {
            return dispatchReceiver
        }
        if let dispatchReceiver = memberExtensionDispatchReceiverExprID(sema: sema) {
            return dispatchReceiver
        }
        if let receiverExprID = driver.ctx.activeImplicitReceiverExprID() {
            return receiverExprID
        }
        return emitConstant(.unit, type: boundType ?? sema.types.errorType, arena: arena, into: &instructions)
    }

    func lowerThisRefExpr(
        label: InternedString?,
        exprID: ExprID,
        boundType: TypeID?,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        if let receiverSymbol = sema.bindings.identifierSymbol(for: exprID),
           let receiverExprID = driver.ctx.localValue(for: receiverSymbol)
        {
            return receiverExprID
        }
        if let receiverSymbol = sema.bindings.identifierSymbol(for: exprID),
           sema.symbols.symbol(receiverSymbol)?.kind == .object
        {
            driver.emitObjectLazyInitGuardIfNeeded(
                objectSymbol: receiverSymbol,
                arena: arena,
                sema: sema,
                interner: interner,
                instructions: &instructions
            )
            let receiverType = boundType ?? sema.symbols.propertyType(for: receiverSymbol) ?? sema.types.anyType
            return emitConstant(.symbolRef(receiverSymbol), type: receiverType, arena: arena, into: &instructions)
        }
        if let label,
           let receiverExprID = driver.ctx.qualifiedThisReceiverExprID(for: label)
        {
            return receiverExprID
        }
        if label != nil,
           let implicitReceiverExprID = driver.ctx.activeImplicitReceiverExprID(),
           let thisRefType = sema.bindings.exprTypes[exprID],
           let (_, targetClassSymbol) = resolveClassTypeSymbol(thisRefType, sema: sema),
           let outerValue = resolveOuterChainValue(
               from: memberExtensionDispatchReceiverExprID(sema: sema)
                   ?? driver.ctx.capturedOuterReceiverExprID(reaching: targetClassSymbol.id, sema: sema)
                   ?? implicitReceiverExprID,
               to: targetClassSymbol.id,
               allowSubtypeMatch: false,
               sema: sema,
               arena: arena,
               interner: interner,
               instructions: &instructions
           )
        {
            return outerValue
        }
        if let receiverExprID = driver.ctx.activeImplicitReceiverExprID() {
            return receiverExprID
        }
        return emitConstant(.unit, type: boundType ?? sema.types.errorType, arena: arena, into: &instructions)
    }

    private func memberExtensionDispatchReceiverExprID(sema: SemaModule) -> KIRExprID? {
        guard let functionSymbol = driver.ctx.activeFunctionSymbol(),
              let ownerSymbol = sema.symbols.memberExtensionOwnerSymbol(for: functionSymbol)
        else {
            return nil
        }
        return driver.ctx.localValue(for: ownerSymbol)
            ?? driver.ctx.capturedOuterReceiverExprID(for: ownerSymbol)
    }
}
