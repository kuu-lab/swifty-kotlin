
extension CallLowerer {
    func lowerSuspendCoroutineUninterceptedOrReturnCallExpr(
        _ exprID: ExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard let specialKind = sema.bindings.stdlibSpecialCallKind(for: exprID),
              specialKind == .suspendCoroutineUninterceptedOrReturn,
              args.count == 1
        else {
            return nil
        }

        let resultType = sema.bindings.exprType(for: exprID) ?? sema.types.anyType
        let blockExpr = lowerSuspendBlockArgument(
            args[0].expr, ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions
        )
        let blockResultExpr = arena.appendTemporary(type: sema.types.anyType)
        let thrownResult = arena.appendTemporary(type: sema.types.nullableAnyType)
        instructions.append(.call(
            callee: interner.intern("<suspendCoroutineUninterceptedOrReturn>"),
            arguments: [blockExpr],
            result: blockResultExpr,
            canThrow: true,
            thrownResult: thrownResult
        ))
        let continueLabel = driver.ctx.makeLoopLabel()
        let rethrowLabel = driver.ctx.makeLoopLabel()
        instructions.append(.jumpIfNotNull(value: thrownResult, target: rethrowLabel))
        instructions.append(.jump(continueLabel))
        instructions.append(.label(rethrowLabel))
        instructions.append(.rethrow(value: thrownResult))
        instructions.append(.label(continueLabel))

        let suspendedExpr = arena.appendTemporary(type: sema.types.anyType
        )
        instructions.append(.call(callee: interner.intern("kk_coroutine_suspended"), arguments: [], result: suspendedExpr, canThrow: false))

        let suspendLabel = driver.ctx.makeLoopLabel()
        let resumeLabel = driver.ctx.makeLoopLabel()
        instructions.append(.jumpIfEqual(
            lhs: blockResultExpr,
            rhs: suspendedExpr,
            target: suspendLabel
        ))
        instructions.append(.jump(resumeLabel))
        instructions.append(.label(suspendLabel))
        instructions.append(.returnValue(blockResultExpr))
        instructions.append(.label(resumeLabel))

        let resultExpr = arena.appendTemporary(type: resultType)
        instructions.append(.copy(from: blockResultExpr, to: resultExpr))
        return resultExpr
    }

    private func lowerSuspendBlockArgument(
        _ blockExprID: ExprID, ast: ASTModule, sema: SemaModule,
        arena: KIRArena, interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        var blockExpr = driver.lowerExpr(
            blockExprID,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        if let blockType = sema.bindings.exprType(for: blockExprID),
           case let .functionType(functionType) = sema.types.kind(of: blockType)
        {
            blockExpr = materializeFunctionValueArgument(
                loweredArgID: blockExpr,
                argExprID: blockExprID,
                functionType: functionType,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
        }
        return blockExpr
    }

    func lowerSuspendLambdaLiteralCallExpr(
        _ exprID: ExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard sema.bindings.stdlibSpecialCallKind(for: exprID) == .suspendLambdaLiteral,
              args.count == 1
        else {
            return nil
        }
        return lowerSuspendBlockArgument(
            args[0].expr, ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions
        )
    }
}
