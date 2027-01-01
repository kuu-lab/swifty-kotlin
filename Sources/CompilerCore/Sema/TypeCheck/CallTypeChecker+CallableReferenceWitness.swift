extension CallTypeChecker {
    func callableReferenceWitness(
        for expression: ExprID,
        parameter: TypeID,
        provisionalType: TypeID,
        signature: FunctionSignature,
        knownArguments: [Int: TypeID],
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let types = sema.types
        guard case let .callableRef(nil, name, _) = ctx.ast.arena.expr(expression),
              case let .functionType(function) = types.kind(of: parameter),
              case let .typeParam(result) = types.kind(of: function.returnType),
              signature.typeParameterSymbols.dropFirst(signature.classTypeParameterCount).contains(result.symbol),
              function.params.contains(where: { types.typeContainsTypeParam($0, symbol: result.symbol) }),
              knownArguments.keys.contains(where: {
                  signature.parameterTypes.indices.contains($0)
                      && signature.parameterTypes[$0] == function.returnType
              }),
              case let .functionType(provisional) = types.kind(of: provisionalType),
              provisional.receiver == nil, provisional.contextReceivers.isEmpty,
              !provisional.isSuspend, !types.typeContainsAnyTypeParamIncludingCaptured(provisionalType),
              ctx.implicitReceiverMemberLookupEntries().isEmpty
        else { return nil }

        let candidates = ctx.filterByVisibility(ctx.cachedScopeLookup(name)).visible
        guard !candidates.isEmpty, candidates.allSatisfy({ target in
            guard sema.symbols.symbol(target)?.kind == .function,
                  let declaration = sema.symbols.functionSignature(for: target)
            else { return false }
            return declaration.receiverType == nil && declaration.typeParameterSymbols.isEmpty
                && declaration.contextReceiverTypes.isEmpty && declaration.contextParameterTypes.isEmpty
                && !declaration.isSuspend && !declaration.valueParameterHasDefaultValues.contains(true)
                && !declaration.valueParameterIsVararg.contains(true)
        }) else { return nil }

        let inputExpectation = types.make(.functionType(FunctionType(
            params: provisional.params, returnType: types.nullableAnyType
        )))
        guard let target = driver.helpers.chooseCallableReferenceTarget(
            from: candidates, expectedType: inputExpectation, bindReceiver: false,
            interner: ctx.interner, sema: sema
        ), let declaration = sema.symbols.functionSignature(for: target)
        else { return nil }
        return driver.helpers.contextualCallableReferenceBinding(
            for: declaration, targetSymbol: target, bindReceiver: false,
            expectedFunctionType: nil, interner: ctx.interner, sema: sema
        )?.functionType
    }
}
