extension CallTypeChecker {
    struct RangeTransform {
        let leadingInputs: [TypeID]
        let filtersNulls: Bool

        func callback(element: TypeID, result: TypeID, types: TypeSystem) -> TypeID {
            types.make(.functionType(FunctionType(
                params: leadingInputs + [element],
                returnType: filtersNulls ? types.makeNullable(result) : result
            )))
        }

        func iterable(of element: TypeID, owner: SymbolID, types: TypeSystem) -> TypeID {
            types.make(.classType(ClassType(
                classSymbol: owner, args: [.out(element)], nullability: .nonNull
            )))
        }
    }

    private func rangeTransformDeclaration(
        _ transform: RangeTransform,
        name: InternedString,
        iterable: SymbolID,
        ctx: TypeInferenceContext
    ) -> SymbolID {
        let interner = ctx.interner
        let symbols = ctx.sema.symbols
        let types = ctx.sema.types
        let key = interner.intern("<range-transform:\(interner.resolve(name))>")
        if let existing = symbols.lookup(fqName: [key]) { return existing }
        let declaration = symbols.define(
            kind: .function, name: key, fqName: [key], declSite: nil, visibility: .private, flags: [.synthetic]
        )
        func parameter(_ name: InternedString, _ kind: SymbolKind) -> SymbolID {
            let symbol = symbols.define(
                kind: kind, name: name, fqName: [key, name], declSite: nil, visibility: .private, flags: [.synthetic]
            )
            symbols.setParentSymbol(declaration, for: symbol)
            return symbol
        }
        let input = parameter(interner.intern("T"), .typeParameter)
        let output = parameter(interner.intern("R"), .typeParameter)
        let t = types.make(.typeParam(TypeParamType(symbol: input, nullability: .nonNull)))
        let r = types.make(.typeParam(TypeParamType(symbol: output, nullability: .nonNull)))
        let argument = parameter(KnownCompilerNames(interner: interner).transform, .valueParameter)
        let callback = transform.callback(element: t, result: r, types: types)
        symbols.setPropertyType(callback, for: argument)
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: transform.iterable(of: t, owner: iterable, types: types),
            parameterTypes: [callback],
            returnType: makeSyntheticListType(symbols: symbols, types: types, interner: interner, elementType: r),
            valueParameterSymbols: [argument],
            valueParameterHasDefaultValues: [false],
            valueParameterIsVararg: [false],
            typeParameterSymbols: [input, output],
            typeParameterUpperBounds: [nil, transform.filtersNulls ? types.anyType : nil]
        ), for: declaration)
        return declaration
    }

    func resolveExplicitRangeTransform(
        _ id: ExprID,
        transform: RangeTransform,
        calleeName: InternedString,
        elementType: TypeID,
        argument: CallArgument,
        explicitTypeArgs: [TypeID],
        safeCall: Bool,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let names = KnownCompilerNames(interner: ctx.interner)
        guard let iterable = sema.symbols.lookupNominal(fqName: names.kotlinCollectionsIterableFQName),
              let range = ctx.ast.arena.exprRange(id)
        else { return nil }
        let declaration = rangeTransformDeclaration(transform, name: calleeName, iterable: iterable, ctx: ctx)
        let receiver = transform.iterable(of: elementType, owner: iterable, types: sema.types)
        guard let signature = sema.symbols.functionSignature(for: declaration) else { return nil }
        let expected: TypeID?
        if case .callableRef = ctx.ast.arena.expr(argument.expr) {
            expected = callableReferenceExpectedType(
                at: 0, argumentLabel: argument.label, args: [argument], callRange: range,
                candidates: [declaration], explicitTypeArgs: explicitTypeArgs,
                receiverType: receiver, resolver: ctx.resolver, ctx: ctx
            )
            if let expected, !sema.types.typeContainsAnyTypeParam(expected),
               !callableReferenceAcceptsArgumentType(
                   argument.expr, parameter: expected, ctx: ctx, locals: locals, requireConcreteFunctionTargetProof: true
               )
            {
                return nil
            }
        } else {
            expected = lambdaLiteralExpectedType(
                at: 0, args: [argument], callRange: range,
                candidates: [declaration], explicitTypeArgs: explicitTypeArgs,
                receiverType: receiver, resolver: ctx.resolver, sema: sema, ctx: ctx
            ).type
            if case .lambdaLiteral = ctx.ast.arena.expr(argument.expr) {
                sema.bindings.markSourceDeclaredExpectedType(argument.expr)
            }
        }
        let actual = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals, expectedType: expected)
        let resolved = ctx.resolver.resolveCall(
            candidates: [declaration],
            call: CallExpr(
                range: range, calleeName: calleeName,
                args: [CallArg.source(argument, type: actual, callRange: range, ast: ctx.ast)],
                explicitTypeArgs: explicitTypeArgs
            ),
            expectedType: nil, implicitReceiverType: receiver, ctx: sema
        )
        guard resolved.chosenCallee == declaration, resolved.diagnostic == nil else { return nil }
        let result = sema.types.substituteTypeParameters(
            in: signature.returnType, substitution: resolved.substitutedTypeArguments,
            typeVarBySymbol: sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        )
        let type = safeCall ? sema.types.makeNullable(result) : result
        sema.bindings.markCollectionExpr(id)
        sema.bindings.bindExprType(id, type: type)
        return type
    }
}
