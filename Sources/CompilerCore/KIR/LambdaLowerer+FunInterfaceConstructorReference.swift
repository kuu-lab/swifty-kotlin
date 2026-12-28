extension LambdaLowerer {
    func lowerFunInterfaceConstructorCallableReference(
        _ expression: ExprID,
        memberName: InternedString,
        interfaceSymbol: SymbolID,
        interfaceType: TypeID,
        samFunctionType: FunctionType,
        boundType: TypeID?,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard let boundType,
              case let .functionType(callableFunctionType) = sema.types.kind(of: boundType),
              callableFunctionType.params.count == 1,
              let interface = sema.symbols.symbol(interfaceSymbol),
              interface.kind == .interface,
              interface.flags.contains(.funInterface),
              case let .classType(classType) = sema.types.kind(of: interfaceType),
              classType.classSymbol == interfaceSymbol
        else {
            return nil
        }

        let callableSymbol = driver.ctx.syntheticLambdaSymbol(for: expression)
        let callableName = syntheticLambdaName(for: expression, interner: interner)
        let closureParam = sema.bindings.isCollectionHOFLambdaExpr(expression)
            ? KIRParameter(symbol: syntheticLambdaClosureParamSymbol(lambdaExprID: expression), type: sema.types.intType)
            : nil
        let valueParam = KIRParameter(
            symbol: syntheticLambdaParamSymbol(lambdaExprID: expression, paramIndex: 0),
            type: callableFunctionType.params[0]
        )

        var thunk = CallableRefThunkBuilder(
            symbol: callableSymbol, name: callableName, closureParam: closureParam,
            captureParams: [], valueParams: [valueParam],
            returnType: callableFunctionType.returnType,
            isSuspend: callableFunctionType.isSuspend, arena: arena
        )
        let value = thunk.loadParameter(valueParam)
        let samValue = thunk.emit { body in
            lowerFunctionValueSamWrapper(
                expression,
                value: value,
                functionType: samFunctionType,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &body
            )
        }
        guard let samValue else { return nil }
        thunk.returnValue(samValue)
        thunk.finish(in: driver.ctx)

        let callableExpr = arena.appendExpr(.symbolRef(callableSymbol), type: boundType)
        instructions.append(.constValue(result: callableExpr, value: .symbolRef(callableSymbol)))
        let isCollectionHOFReference = sema.bindings.isCollectionHOFLambdaExpr(expression)
        driver.ctx.registerCallableValue(
            callableExpr,
            symbol: callableSymbol,
            callee: callableName,
            captureArguments: [],
            hasClosureParam: isCollectionHOFReference
        )
        if isCollectionHOFReference {
            emitFunctionValueTypeTag(
                callableExpr,
                functionType: callableFunctionType,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            return callableExpr
        }

        let taggedExpr = emitCallableRefTypeTag(
            callableExpr: callableExpr,
            callableType: boundType,
            refKind: .functionRef,
            memberName: memberName,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        emitCallableReferenceIdentity(
            callableExpr: taggedExpr,
            targetSymbol: interfaceSymbol,
            identityTargetRaw: RuntimeTypeCheckToken.stableNominalTypeID(
                symbol: interfaceSymbol,
                sema: sema,
                interner: interner
            ),
            captures: [],
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        registerCallableReflection(
            value: taggedExpr,
            callableSymbol: callableSymbol,
            callableName: callableName,
            targetSymbol: nil,
            parameterTypes: callableFunctionType.params,
            returnType: callableFunctionType.returnType,
            captures: [],
            receiverCount: 0,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        driver.ctx.registerCallableValue(
            taggedExpr,
            symbol: callableSymbol,
            callee: callableName,
            captureArguments: []
        )
        return taggedExpr
    }
}
