
extension CallTypeChecker {
    func sourceLevelRangeArgumentType(
        _ expr: ExprID,
        inferredType: TypeID,
        ctx: TypeInferenceContext
    ) -> TypeID {
        let sema = ctx.sema
        guard sema.bindings.isRangeExpr(expr) || sema.bindings.isFloatingPointRangeExpr(expr),
              case .primitive = sema.types.kind(of: sema.types.makeNonNullable(inferredType)),
              let rangeType = floatingPointRangeArgumentType(
                  expr, ast: ctx.ast, sema: sema, interner: ctx.interner
              ) ?? sourceLevelRangeMemberLookupType(
                  receiverExpr: expr,
                  receiverType: inferredType,
                  sema: sema,
                  interner: ctx.interner
              )
        else {
            return inferredType
        }
        return sema.types.nullability(of: inferredType) == .nullable
            ? sema.types.makeNullable(rangeType)
            : rangeType
    }

    func integerLiteralValues(
        _ exprID: ExprID,
        ast: ASTModule
    ) -> (signed: Int64?, unsigned: UInt64?) {
        switch ast.arena.expr(exprID) {
        case let .intLiteral(value, _):
            return (value, nil)
        case let .uintLiteral(value, _):
            return (nil, value)
        case let .unaryExpr(op, operand, _) where op == .unaryMinus || op == .unaryPlus:
            guard case let .intLiteral(value, _) = ast.arena.expr(operand) else {
                return (integerConstantExpressionValue(exprID, ast: ast), nil)
            }
            if op == .unaryMinus {
                let (negated, overflow) = value.multipliedReportingOverflow(by: -1)
                return (overflow ? nil : negated, nil)
            }
            return (value, nil)
        default:
            if let value = integerConstantExpressionValue(exprID, ast: ast) {
                return (value, nil)
            }
            return (nil, nil)
        }
    }

    func integerArgumentValues(
        _ exprID: ExprID,
        ctx: TypeInferenceContext
    ) -> (signed: Int64?, unsigned: UInt64?) {
        let literal = integerLiteralValues(exprID, ast: ctx.ast)
        if literal.signed != nil || literal.unsigned != nil {
            return literal
        }

        let sema = ctx.sema
        let callee = sema.bindings.callBinding(for: exprID)?.chosenCallee
        let property = callee.flatMap {
            sema.symbols.accessorOwnerProperty(for: $0) ?? sema.symbols.parentSymbol(for: $0)
        }
        guard let symbol = sema.bindings.identifierSymbol(for: exprID) ?? property,
              let info = sema.symbols.symbol(symbol),
              info.kind == .property,
              info.flags.contains(.constValue),
              hasImplicitIntegerCoercionAnnotation(
                  sema.symbols.annotations(for: symbol), forParameter: false
              ),
              let constant = sema.symbols.constValueExprKind(for: symbol)
        else {
            return (nil, nil)
        }
        switch constant {
        case let .intLiteral(value), let .longLiteral(value):
            return (value, nil)
        default:
            return (nil, nil)
        }
    }

    func integerConstantExpressionValue(_ exprID: ExprID, ast: ASTModule) -> Int64? {
        switch ast.arena.expr(exprID) {
        case .binary, .memberCall, .unaryExpr:
            guard isIntegerLiteralOnlyExpression(exprID, ast: ast) else { return nil }
            let collector = ConstantCollector(canFoldMemberCall: { _ in true })
            guard case let .intLiteral(value) = collector.literalConstantExpr(exprID, ast: ast, interner: driver.interner) else {
                return nil
            }
            return value
        default:
            return nil
        }
    }

    private func isIntegerLiteralOnlyExpression(_ exprID: ExprID, ast: ASTModule) -> Bool {
        switch ast.arena.expr(exprID) {
        case .intLiteral:
            return true
        case let .unaryExpr(op, operand, _):
            return (op == .unaryMinus || op == .unaryPlus) && isIntegerLiteralOnlyExpression(operand, ast: ast)
        case let .binary(op, lhs, rhs, _):
            switch op {
            case .add, .subtract, .multiply, .divide, .modulo:
                return isIntegerLiteralOnlyExpression(lhs, ast: ast) && isIntegerLiteralOnlyExpression(rhs, ast: ast)
            default:
                return false
            }
        case let .memberCall(receiver, callee, typeArgs, args, _):
            guard typeArgs.isEmpty, args.count == 1, args[0].label == nil, !args[0].isSpread else { return false }
            let knownNames = KnownCompilerNames(interner: driver.interner)
            switch callee {
            case knownNames.shl, knownNames.shr, knownNames.ushr, knownNames.and, knownNames.or, knownNames.xor:
                return isIntegerLiteralOnlyExpression(receiver, ast: ast)
                    && isIntegerLiteralOnlyExpression(args[0].expr, ast: ast)
            default:
                return false
            }
        default:
            return false
        }
    }

    func contextualizeResolvedIntegerArguments(
        args: [CallArgument],
        resolved: ResolvedCall,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) {
        guard let chosen = resolved.chosenCallee,
              let signature = ctx.sema.symbols.functionSignature(for: chosen)
        else { return }
        let typeVarBySymbol = ctx.sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        for (index, argument) in args.enumerated() where !argument.isSpread {
            let literal = integerArgumentValues(argument.expr, ctx: ctx)
            guard literal.signed != nil || literal.unsigned != nil,
                  let parameterIndex = resolved.parameterMapping[index],
                  signature.parameterTypes.indices.contains(parameterIndex)
            else { continue }
            let parameterType = ctx.sema.types.substituteTypeParameters(
                in: signature.parameterTypes[parameterIndex],
                substitution: resolved.substitutedTypeArguments,
                typeVarBySymbol: typeVarBySymbol
            )
            if ctx.sema.implicitSignedToUnsignedIntegerConversionEnabled,
               let value = literal.signed,
               signature.valueParameterSymbols.indices.contains(parameterIndex),
               hasImplicitIntegerCoercionAnnotation(
                   ctx.sema.symbols.annotations(for: signature.valueParameterSymbols[parameterIndex]),
                   forParameter: true
               ),
               let coercion = implicitSignedIntegerCoercion(
                   value, parameterType: parameterType, types: ctx.sema.types
               )
            {
                ctx.sema.bindings.bindExprType(argument.expr, type: coercion.type)
                ctx.sema.bindings.bindConstExprValue(argument.expr, value: coercion.constant)
                continue
            }
            _ = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals, expectedType: parameterType)
        }
    }

    /// Returns the expected numeric type (Long/Byte/Short) for an unsuffixed
    /// int-literal argument if every applicable candidate agrees on that
    /// parameter being one of those types, so the literal can be widened before
    /// overload resolution instead of defaulting to Int and rejecting every
    /// candidate. Unsigned parameters are deliberately excluded: Kotlin
    /// requires the `u`/`uL` suffix for UInt/ULong arguments, so leaving the
    /// literal as Int makes such calls fail resolution like kotlinc does
    /// (KUU-3890). Returns nil (leaving the literal as Int) when applicable
    /// candidates disagree or none expect a wideable numeric type — the normal
    /// Int-literal path and existing overload resolution still handle those cases.
    func uniformNumericLiteralParameterType(
        at index: Int,
        argumentLabel: InternedString?,
        candidates: [SymbolID],
        sema: SemaModule
    ) -> TypeID? {
        uniformIntegerLiteralParameterType(
            at: index, argumentLabel: argumentLabel, candidates: candidates, sema: sema,
            defaultPrimitive: .int, ignoresCandidatesWithoutParameter: true,
            canWidenTo: { $0 == .long || $0 == .byte || $0 == .short }
        )
    }

    private func uniformIntegerLiteralParameterType(
        at index: Int,
        argumentLabel: InternedString?,
        candidates: [SymbolID],
        sema: SemaModule,
        defaultPrimitive: PrimitiveType,
        ignoresCandidatesWithoutParameter: Bool,
        canWidenTo: (PrimitiveType) -> Bool
    ) -> TypeID? {
        var result: TypeID?
        for candidate in candidates {
            guard let signature = sema.symbols.functionSignature(for: candidate) else {
                return nil
            }
            guard let parameterType = parameterTypeForArgument(
                at: index,
                argumentLabel: argumentLabel,
                in: signature,
                sema: sema
            ) else {
                if ignoresCandidatesWithoutParameter { continue }
                return nil
            }
            let nonNullParameterType = sema.types.makeNonNullable(parameterType)
            guard let primitive = sema.types.primitiveTypeForIntegerLiteralContext(parameterType) else {
                continue
            }
            if primitive == defaultPrimitive {
                return nil
            }
            guard canWidenTo(primitive) else { continue }
            if let result, result != nonNullParameterType {
                return nil
            }
            result = nonNullParameterType
        }
        return result
    }

    func parameterTypeForArgument(
        at index: Int,
        argumentLabel: InternedString?,
        in signature: FunctionSignature,
        sema: SemaModule
    ) -> TypeID? {
        guard let argumentLabel else {
            return parameterTypeForArgument(at: index, in: signature)
        }
        for (parameterIndex, parameterSymbol) in signature.valueParameterSymbols.enumerated() {
            if sema.symbols.symbol(parameterSymbol)?.name == argumentLabel,
               parameterIndex < signature.parameterTypes.count
            {
                return signature.parameterTypes[parameterIndex]
            }
        }
        return nil
    }

    func parameterMappingForCallArguments(
        _ args: [CallArgument],
        in signature: FunctionSignature,
        callRange: SourceRange,
        ctx: TypeInferenceContext
    ) -> [Int: Int]? {
        let sema = ctx.sema
        let callArgs = args.map { argument in
            CallArg.source(
                argument, type: sema.bindings.exprTypes[argument.expr] ?? sema.types.anyType,
                callRange: callRange, ast: ctx.ast
            )
        }
        return ctx.resolver.buildParameterMapping(
            signature: signature,
            callArgs: callArgs,
            symbols: sema.symbols,
            typeSystem: sema.types,
            isCallableArgument: { index in
                guard args.indices.contains(index) else { return false }
                if ctx.ast.arena.isAnonymousFunction(args[index].expr) {
                    return true
                }
                if case .lambdaLiteral = ctx.ast.arena.expr(args[index].expr) {
                    return true
                }
                if case .callableRef = ctx.ast.arena.expr(args[index].expr) {
                    return true
                }
                guard let type = sema.bindings.exprTypes[args[index].expr] else {
                    return false
                }
                if case .functionType = sema.types.kind(of: type) {
                    return true
                }
                return false
            }
        )
    }

    func contextualCallArgumentType(
        _ argument: CallArgument,
        parameterIndex: Int,
        in signature: FunctionSignature,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        guard signature.parameterTypes.indices.contains(parameterIndex) else {
            return nil
        }
        let parameterType = signature.parameterTypes[parameterIndex]
        let isVararg = signature.valueParameterIsVararg.indices.contains(parameterIndex)
            && signature.valueParameterIsVararg[parameterIndex]
        guard isVararg, argument.isSpread || argument.label != nil else {
            return parameterType
        }
        if let primitiveArrayType = primitiveVarargArrayType(
            elementType: parameterType,
            sema: ctx.sema,
            interner: ctx.interner
        ) {
            return primitiveArrayType
        }
        let arrayName = ctx.interner.intern("Array")
        guard let arraySymbol = ctx.sema.symbols.lookup(fqName: [ctx.interner.intern("kotlin"), arrayName]) else {
            return nil
        }
        return ctx.sema.types.make(.classType(ClassType(
            classSymbol: arraySymbol,
            args: [.out(parameterType)],
            nullability: .nonNull
        )))
    }

    func uniformContextualParameterType(
        for argument: CallArgument,
        at index: Int,
        candidates: [SymbolID],
        receiverType: TypeID? = nil,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        var commonType: TypeID?
        for candidate in candidates {
            guard let signature = ctx.sema.symbols.functionSignature(for: candidate),
                  let parameterIndex = parameterIndexForCallArgument(
                      at: index,
                      label: argument.label,
                      in: signature,
                      sema: ctx.sema
                  ),
                  let declaredParameterType = contextualCallArgumentType(
                      argument,
                      parameterIndex: parameterIndex,
                      in: signature,
                      ctx: ctx
                  )
            else {
                return nil
            }
            let parameterType = applyReceiverClassTypeArgs(
                to: declaredParameterType,
                signature: signature,
                candidate: candidate,
                receiverType: receiverType,
                sema: ctx.sema
            )
            let typeVarBySymbol = ctx.sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            guard !ctx.resolver.containsTypeVariable(
                parameterType,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: ctx.sema.types
            ) else {
                return nil
            }
            if let commonType, commonType != parameterType {
                return nil
            }
            commonType = parameterType
        }
        return commonType
    }

    // Every mapped ordinary receiverless candidate must fix the
    // exact same literal parameter. This is a contextual type only: the
    // ordinary resolver still decides applicability and ambiguity.
    func uniformNumericConditionalParameterType(
        at index: Int,
        args: [CallArgument],
        candidates: [SymbolID],
        explicitTypeArgs: [TypeID],
        inferredNonLambdaArgTypes: [Int: TypeID],
        fixedFunctionArguments: [Int: FixedFunctionArgument],
        callRange: SourceRange,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        guard !candidates.isEmpty,
              !explicitTypeArgs.isEmpty || (candidates.count > 1 && ctx.builderInference == nil),
              !explicitTypeArgs.contains(TypeID.invalid),
              args.indices.contains(index),
              !args.contains(where: { $0.isSpread || $0.isTrailingLambda }),
              case let .ifExpr(condition, thenExpr, elseExpr?, _) = ctx.ast.arena.expr(args[index].expr),
              ctx.sema.bindings.exprType(for: condition) == ctx.sema.types.booleanType,
              isContextualizableIntegerLiteral(thenExpr, ast: ctx.ast),
              isContextualizableIntegerLiteral(elseExpr, ast: ctx.ast)
        else { return nil }
        let sema = ctx.sema
        var common: TypeID?
        for candidate in candidates {
            guard sema.symbols.symbol(candidate)?.kind == .function,
                  let signature = sema.symbols.functionSignature(for: candidate),
                  signature.receiverType == nil,
                  signature.classTypeParameterCount == 0,
                  signature.contextParameterSymbols.isEmpty,
                  !signature.valueParameterIsVararg.contains(true),
                  (explicitTypeArgs.isEmpty
                      || signature.typeParameterSymbols.count == explicitTypeArgs.count),
                  let mapping = parameterMappingForCallArguments(args, in: signature, callRange: callRange, ctx: ctx),
                  mapping.count == args.count,
                  let parameterIndex = mapping[index],
                  let parameterType = contextualCallArgumentType(
                      args[index], parameterIndex: parameterIndex, in: signature, ctx: ctx
                  ),
                  case let .typeParam(parameter) = sema.types.kind(of: parameterType),
                  parameter.capture == nil, parameter.nullability == .nonNull,
                  let typeIndex = signature.typeParameterSymbols.firstIndex(of: parameter.symbol)
            else { return nil }
            let fixed: TypeID
            if !explicitTypeArgs.isEmpty {
                fixed = explicitTypeArgs[typeIndex]
            } else {
                guard let proved = fixedSiblingNumericConditionalType(
                    index: index, args: args, signature: signature, mapping: mapping,
                    conditionalParameterType: parameterType, parameter: parameter,
                    inferredNonLambdaArgTypes: inferredNonLambdaArgTypes,
                    fixedFunctionArguments: fixedFunctionArguments, callRange: callRange, ctx: ctx
                ) else { return nil }
                fixed = proved
            }
            guard integerLiteralFitsParameter(thenExpr, parameterType: fixed, ctx: ctx),
                  integerLiteralFitsParameter(elseExpr, parameterType: fixed, ctx: ctx),
                  common == nil || common == fixed
            else { return nil }
            common = fixed
        }
        return common
    }

    // Only a fixed ordinary function-value sibling whose input and output
    // prove the very same type variable supplies implicit numeric context.
    // Unrelated slots do not establish that variable and remain the final
    // resolver's responsibility; we do not remove any candidate.
    func fixedSiblingNumericConditionalType(
        index: Int,
        args: [CallArgument],
        signature: FunctionSignature,
        mapping: [Int: Int],
        conditionalParameterType: TypeID,
        parameter: TypeParamType,
        inferredNonLambdaArgTypes: [Int: TypeID],
        fixedFunctionArguments: [Int: FixedFunctionArgument],
        callRange: SourceRange,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let types = sema.types
        guard signature.typeParameterSymbols == [parameter.symbol],
              signature.contextReceiverTypes.isEmpty,
              signature.contextParameterTypes.isEmpty
        else { return nil }
        var known: [Int: TypeID] = [:]
        var concrete: TypeID?
        for sibling in args.indices where sibling != index {
            guard let slot = mapping[sibling],
                  let formal = contextualCallArgumentType(
                      args[sibling], parameterIndex: slot, in: signature, ctx: ctx
                  )
            else { return nil }
            guard types.typeContainsTypeParam(formal, symbol: parameter.symbol) else { continue }
            guard case let .functionType(declared) = types.kind(of: formal),
                  declared.receiver == nil, declared.contextReceivers.isEmpty,
                  !declared.isSuspend, !declared.isCallableReference, declared.throws.isEmpty,
                  declared.nullability == .nonNull,
                  declared.params == [conditionalParameterType],
                  declared.returnType == conditionalParameterType,
                  let local = fixedFunctionArguments[sibling],
                  sema.bindings.identifierSymbol(for: args[sibling].expr) == local.symbol,
                  let actualType = inferredNonLambdaArgTypes[sibling], actualType == local.type,
                  case let .functionType(actual) = types.kind(of: actualType),
                  actual.receiver == nil, actual.contextReceivers.isEmpty,
                  !actual.isSuspend, !actual.isCallableReference, actual.throws.isEmpty,
                  actual.nullability == .nonNull,
                  actual.params == [actual.returnType],
                  concrete == nil || concrete == actual.returnType
            else { return nil }
            concrete = actual.returnType
            known[slot] = actualType
        }
        guard let concrete, !known.isEmpty else { return nil }
        let variables = types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        guard let variable = variables[parameter.symbol] else { return nil }
        let substitution = ctx.resolver.probeArgumentTypeSubstitution(
            signature: signature, typeVarBySymbol: variables,
            knownArgumentTypes: known, typeSystem: types, blameRange: callRange
        )
        guard substitution[variable] == concrete,
              !ctx.resolver.containsTypeVariable(concrete, typeVarBySymbol: variables, typeSystem: types),
              !types.typeContainsAnyTypeParam(concrete)
        else { return nil }
        return concrete
    }

    struct FixedFunctionArgument {
        let symbol: SymbolID
        let type: TypeID
    }

    func fixedFunctionArgument(
        at index: Int, args: [CallArgument], inferredType: TypeID,
        locals: LocalBindings, ctx: TypeInferenceContext
    ) -> FixedFunctionArgument? {
        let sema = ctx.sema
        let expression = args[index].expr
        guard case let .functionType(actual) = sema.types.kind(of: inferredType),
              actual.nullability == .nonNull,
              case let .nameRef(name, _) = ctx.ast.arena.expr(expression),
              let local = locals[name], local.isInitialized, local.type == inferredType,
              !locals.delegatedLocalSymbols.contains(local.symbol),
              sema.bindings.identifierSymbol(for: expression) == local.symbol,
              let symbol = ctx.cachedSymbol(local.symbol),
              symbol.kind == .local || symbol.kind == .valueParameter else { return nil }
        let fixed = FixedFunctionArgument(symbol: local.symbol, type: local.type)
        guard local.isMutable else { return fixed }
        guard symbol.kind == .local, let storage = sema.symbols.propertyType(for: local.symbol) else { return nil }
        if storage == inferredType { return fixed }
        guard case let .functionType(declared) = sema.types.kind(of: storage),
              declared.nullability == .nullable, sema.types.makeNonNullable(storage) == inferredType,
              let declaration = ctx.dataFlow.localDeclarations[local.symbol],
              !args[..<index].contains(where: { ctx.dataFlow.localStability.isReassigned(declaration, within: $0.expr) }),
              let reference = ctx.dataFlow.resolveStableReference(
                  expression, locals: locals, ast: ctx.ast, sema: sema,
                  interner: ctx.interner, narrowingType: inferredType
              ),
              reference.isStable, reference.symbol.root == local.symbol, reference.type == inferredType
        else { return nil }
        return fixed
    }

    func uniformUnsignedLiteralParameterType(
        at index: Int,
        argumentLabel: InternedString?,
        candidates: [SymbolID],
        sema: SemaModule
    ) -> TypeID? {
        uniformIntegerLiteralParameterType(
            at: index, argumentLabel: argumentLabel, candidates: candidates, sema: sema,
            defaultPrimitive: .uint, ignoresCandidatesWithoutParameter: false,
            canWidenTo: { $0 == .ubyte || $0 == .ushort || $0 == .ulong }
        )
    }

    func integerLiteralFitsParameter(
        _ exprID: ExprID,
        parameterType: TypeID,
        ctx: TypeInferenceContext
    ) -> Bool {
        let values = integerLiteralValues(exprID, ast: ctx.ast)
        let types = ctx.sema.types
        guard let primitive = types.primitiveTypeForIntegerLiteralContext(parameterType) else {
            return false
        }
        if let value = values.signed {
            switch primitive {
            case .byte: return (-128...127).contains(value)
            case .short: return (-32768...32767).contains(value)
            case .long: return true
            default: return false
            }
        }
        if let value = values.unsigned {
            switch primitive {
            case .ubyte: return value <= UInt64(UInt8.max)
            case .ushort: return value <= UInt64(UInt16.max)
            case .ulong: return true
            default: return false
            }
        }
        return false
    }
}
