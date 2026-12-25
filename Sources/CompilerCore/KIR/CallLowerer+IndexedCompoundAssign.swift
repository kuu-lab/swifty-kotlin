
extension CallLowerer {

    func lowerIndexedCompoundAssignExpr(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        indices: [ExprID],
        valueExpr: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        guard let expr = ast.arena.expr(exprID),
              case let .indexedCompoundAssign(op, _, _, _, _) = expr
        else {
            let unit = arena.appendExpr(.unit, type: sema.types.unitType)
            instructions.append(.constValue(result: unit, value: .unit))
            return unit
        }

        let receiverID = driver.lowerExpr(
            receiverExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )

        // KSWIFTK-BUG: when Sema resolved a custom (or source-backed member,
        // e.g. MutableList) get()/set() pair for this compound assign, both
        // halves must dispatch through those member calls instead of the raw
        // array runtime below — otherwise the write silently lands on the
        // receiver's own raw memory layout instead of the container it
        // actually indexes into (bindIndexedCompoundAssignSetOperator only
        // binds this for a non-array-like receiver, so genuine
        // Array<T>/IntArray/... always fall through to the raw path).
        let elementOperator = sema.bindings.indexedCompoundAssignElementOperatorBinding(for: exprID)
        let operatorBinding = sema.bindings.indexedCompoundAssignOperatorBinding(for: exprID)
        let usesInPlaceElementOperatorWithoutSet = elementOperator?.kind == .inPlace
            && !isConcreteArrayLikeType(
                sema.types.makeNonNullable(sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType),
                sema: sema,
                interner: interner
            )
        if let getCallBinding = sema.bindings.callBinding(for: exprID),
           operatorBinding != nil || usesInPlaceElementOperatorWithoutSet
        {
            return lowerIndexedCompoundAssignExprViaCustomOperator(
                exprID,
                op: op,
                receiverExpr: receiverExpr,
                indices: indices,
                valueExpr: valueExpr,
                receiverID: receiverID,
                getCallBinding: getCallBinding,
                operatorBinding: operatorBinding,
                elementOperator: elementOperator,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        }

        assert(!indices.isEmpty, "indices must not be empty for indexed compound assign")
        let rawIndexID = driver.lowerExpr(
            indices[0],
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        let indexID = needsEvaluationOrderFreeze(indices[0], ast: ast, sema: sema)
            && expressionMayMutateState(valueExpr, ast: ast)
            ? freezeEvaluationOrderOperand(rawIndexID, arena: arena, instructions: &instructions)
            : rawIndexID
        let receiverBoundType = sema.bindings.exprTypes[receiverExpr]
        // keep storing raw primitives directly. Without unbox-before-op and
        // box-before-store here, a[i] += v on Array<Double>/Array<Boolean>/... reads
        // a boxed pointer as if it were a raw primitive and corrupts the slot with a
        // raw value, breaking every later boxed-aware read of that element.
        let compoundReceiverIsGenericArray = isGenericArrayReceiverType(receiverBoundType, sema: sema, interner: interner)
        let boxingTable = BoxingCalleeTable(interner: interner)
        // Prefer the receiver's own type argument (Array<T>'s T) over the RHS
        // value's type: the RHS may be a narrower type that gets implicitly
        // widened (e.g. an Int literal assigned into an Array<Long> slot), and
        // boxing/unboxing must use the slot's actual element type, not the
        // operand's.
        let receiverElementType = receiverBoundType.flatMap {
            TypeCheckHelpers().arrayElementType(for: $0, sema: sema, interner: interner)
        }
        let compoundPrimitiveElementType: TypeID? = compoundReceiverIsGenericArray
            ? (genericArrayElementType(of: receiverBoundType, sema: sema) ?? sema.bindings.exprTypes[valueExpr])
            : nil

        let rawGetResult = arena.appendTemporary(type: sema.types.anyType)
        instructions.append(.call(callee: interner.intern("kk_array_get"), arguments: [receiverID, indexID], result: rawGetResult, canThrow: false))
        let checkedRawGetResult = driver.exprLowerer.checkedErasedGenericCallResult(
            rawGetResult,
            exprID: exprID,
            boundType: receiverElementType,
            sema: sema,
            interner: interner,
            arena: arena,
            instructions: &instructions
        )
        let getResult: KIRExprID
        if let elementType = compoundPrimitiveElementType,
           let unboxCallee = boxingTable.unboxCallee(for: elementType, types: sema.types, requireNonNull: true)
        {
            getResult = emitNonThrowingCall(
                callee: unboxCallee,
                arg: checkedRawGetResult,
                resultType: elementType,
                arena: arena,
                into: &instructions
            )
        } else {
            getResult = checkedRawGetResult
        }
        let valueID: KIRExprID
        var valueType = sema.bindings.exprTypes[valueExpr] ?? sema.types.anyType
        if ast.arena.isIncrementDecrement(exprID), elementOperator == nil,
           let receiverElementType
        {
            let one: KIRExprKind?
            switch sema.types.kind(of: receiverElementType) {
            case .primitive(.float, .nonNull): one = .floatLiteral(1.0)
            case .primitive(.double, .nonNull): one = .doubleLiteral(1.0)
            default: one = nil
            }
            if let one {
                valueType = receiverElementType
                valueID = arena.appendExpr(one, type: receiverElementType)
                instructions.append(.constValue(result: valueID, value: one))
            } else {
                valueID = driver.lowerExpr(
                    valueExpr,
                    ast: ast,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers,
                    instructions: &instructions
                )
            }
        } else {
            valueID = driver.lowerExpr(
                valueExpr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
        }
        if let elementOperator {
            guard let newElement = emitIndexedElementOperatorCall(
                elementOperator,
                element: getResult,
                valueID: valueID,
                callExprID: exprID,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            ) else {
                let unit = arena.appendExpr(.unit, type: sema.types.unitType)
                instructions.append(.constValue(result: unit, value: .unit))
                return unit
            }
            if let operatorBinding {
                emitIndexedCompoundSetter(
                    operatorBinding.setCall, receiverExpr: receiverExpr, receiverID: receiverID,
                    arguments: [indexID, newElement], isSuperCall: sema.bindings.isSuperCallExpr(exprID),
                    ast: ast, sema: sema, arena: arena, interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions
                )
            } else {
                instructions.append(.call(
                    callee: interner.intern("kk_array_set"),
                    arguments: [receiverID, indexID, newElement],
                    result: nil,
                    canThrow: false
                ))
            }
            let unit = arena.appendExpr(.unit, type: sema.types.unitType)
            instructions.append(.constValue(result: unit, value: .unit))
            return unit
        }
        let opResult = emitBuiltinIndexedCompoundOp(
            op: op, elementType: receiverElementType,
            current: getResult, valueID: valueID, valueType: valueType,
            resultType: compoundPrimitiveElementType ?? receiverElementType ?? sema.types.anyType,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
        if let operatorBinding {
            emitIndexedCompoundSetter(
                operatorBinding.setCall, receiverExpr: receiverExpr, receiverID: receiverID,
                arguments: [indexID, opResult], isSuperCall: sema.bindings.isSuperCallExpr(exprID),
                ast: ast, sema: sema, arena: arena, interner: interner,
                propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions
            )
            let unit = arena.appendExpr(.unit, type: sema.types.unitType)
            instructions.append(.constValue(result: unit, value: .unit))
            return unit
        }
        let storedOpResult: KIRExprID
        if let elementType = compoundPrimitiveElementType,
           let boxCallee = boxingTable.boxCallee(for: elementType, types: sema.types, requireNonNull: false)
        {
            storedOpResult = emitNonThrowingCall(
                callee: boxCallee,
                arg: opResult,
                resultType: sema.types.anyType,
                arena: arena,
                into: &instructions
            )
        } else {
            storedOpResult = opResult
        }
        instructions.append(.call(
            callee: interner.intern("kk_array_set"),
            arguments: [receiverID, indexID, storedOpResult],
            result: nil,
            canThrow: false
        ))
        let unit = arena.appendExpr(.unit, type: sema.types.unitType)
        instructions.append(.constValue(result: unit, value: .unit))
        return unit
    }

    private func lowerIndexedCompoundAssignExprViaCustomOperator(
        _ exprID: ExprID,
        op: CompoundAssignOp,
        receiverExpr: ExprID,
        indices: [ExprID],
        valueExpr: ExprID,
        receiverID: KIRExprID,
        getCallBinding: CallBinding,
        operatorBinding: IndexedCompoundAssignOperatorBinding?,
        elementOperator: IndexedCompoundAssignElementOperatorBinding?,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        var loweredIndices: [KIRExprID] = []
        for (position, indexExpr) in indices.enumerated() {
            let rawIndex = driver.lowerExpr(
                indexExpr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            let laterOperands = indices.dropFirst(position + 1) + [valueExpr]
            let shouldFreeze = needsEvaluationOrderFreeze(indexExpr, ast: ast, sema: sema)
                && anyExpressionMayMutateState(laterOperands, ast: ast)
            loweredIndices.append(shouldFreeze
                ? freezeEvaluationOrderOperand(rawIndex, arena: arena, instructions: &instructions)
                : rawIndex)
        }

        let isSuperCall = sema.bindings.isSuperCallExpr(exprID)
        guard let elementType = operatorBinding?.elementType ?? elementOperator?.elementType else {
            let unit = arena.appendExpr(.unit, type: sema.types.unitType)
            instructions.append(.constValue(result: unit, value: .unit))
            return unit
        }

        let preservesErasedGenericResult = kirShouldCheckErasedGenericCallResult(
            exprID: exprID,
            boundType: elementType,
            sema: sema,
            erasedLambdaReturnClaims: driver.ctx.erasedLambdaReturnClaimStack
        )
        let getResult = arena.appendTemporary(
            type: preservesErasedGenericResult ? sema.types.nullableAnyType : elementType
        )
        let normalizedGetArguments = driver.callSupportLowerer.normalizedCallArguments(
            providedArguments: loweredIndices,
            callBinding: getCallBinding,
            chosenCallee: getCallBinding.chosenCallee,
            spreadFlags: Array(repeating: false, count: loweredIndices.count),
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        emitMemberCallInstruction(
            normalized: normalizedGetArguments,
            callBinding: getCallBinding,
            chosenCallee: getCallBinding.chosenCallee,
            calleeName: interner.intern("get"),
            receiver: MemberCallReceiver(expr: receiverExpr, loweredID: receiverID),
            result: getResult,
            isSuperCall: isSuperCall,
            qualifiedSuperType: nil,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions,
            arguments: [receiverID] + normalizedGetArguments.arguments
        )
        let checkedGetResult = driver.exprLowerer.checkedErasedGenericCallResult(
            getResult,
            exprID: exprID,
            boundType: elementType,
            sema: sema,
            interner: interner,
            arena: arena,
            instructions: &instructions
        )

        let valueID = driver.lowerExpr(
            valueExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )

        let newElement: KIRExprID
        if let elementOperator {
            guard let operatorResult = emitIndexedElementOperatorCall(
                elementOperator,
                element: checkedGetResult,
                valueID: valueID,
                callExprID: exprID,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            ) else {
                let unit = arena.appendExpr(.unit, type: sema.types.unitType)
                instructions.append(.constValue(result: unit, value: .unit))
                return unit
            }
            newElement = operatorResult
        } else {
            newElement = emitBuiltinIndexedCompoundOp(
                op: op, elementType: elementType, current: checkedGetResult, valueID: valueID,
                valueType: sema.bindings.exprTypes[valueExpr] ?? sema.types.anyType,
                resultType: elementType, sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
        }

        guard let operatorBinding else {
            let unit = arena.appendExpr(.unit, type: sema.types.unitType)
            instructions.append(.constValue(result: unit, value: .unit))
            return unit
        }
        emitIndexedCompoundSetter(
            operatorBinding.setCall, receiverExpr: receiverExpr, receiverID: receiverID,
            arguments: loweredIndices + [newElement], isSuperCall: isSuperCall,
            ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions
        )

        let unit = arena.appendExpr(.unit, type: sema.types.unitType)
        instructions.append(.constValue(result: unit, value: .unit))
        return unit
    }

    private func emitIndexedCompoundSetter(
        _ setCallBinding: CallBinding,
        receiverExpr: ExprID,
        receiverID: KIRExprID,
        arguments setArguments: [KIRExprID],
        isSuperCall: Bool,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) {
        let normalizedSetArguments = driver.callSupportLowerer.normalizedCallArguments(
            providedArguments: setArguments,
            callBinding: setCallBinding,
            chosenCallee: setCallBinding.chosenCallee,
            spreadFlags: Array(repeating: false, count: setArguments.count),
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        let setResult = arena.appendTemporary(type: sema.types.unitType)
        emitMemberCallInstruction(
            normalized: normalizedSetArguments,
            callBinding: setCallBinding,
            chosenCallee: setCallBinding.chosenCallee,
            calleeName: interner.intern("set"),
            receiver: MemberCallReceiver(expr: receiverExpr, loweredID: receiverID),
            result: setResult,
            isSuperCall: isSuperCall,
            qualifiedSuperType: nil,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions,
            arguments: [receiverID] + normalizedSetArguments.arguments
        )
    }

    private func emitBuiltinIndexedCompoundOp(
        op: CompoundAssignOp,
        elementType: TypeID?,
        current getResult: KIRExprID,
        valueID: KIRExprID,
        valueType: TypeID,
        resultType: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let plan = requireLeanResult(LeanParser.indexedCompoundOperation(
            op, elementType: elementType, valueType: valueType, resultType: resultType, sema: sema
        ))
        let element = emitIndexedCompoundConversion(
            plan.elementConversion, value: getResult, type: elementType ?? resultType,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
        let value = emitIndexedCompoundConversion(
            plan.valueConversion, value: valueID, type: valueType,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
        let operationType = plan.callee == .concat ? sema.types.stringType : resultType
        let result = arena.appendTemporary(type: operationType)
        instructions.append(.call(
            callee: interner.intern(plan.callee.runtimeName),
            arguments: [element, value], result: result, canThrow: false
        ))
        return emitIndexedCompoundConversion(
            plan.resultConversion, value: result, type: operationType,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
    }

    private func emitIndexedCompoundConversion(
        _ conversion: IndexedCompoundOperation.Conversion,
        value: KIRExprID,
        type: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let callee: String
        let resultType: TypeID
        switch conversion {
        case .identity:
            return value
        case .stringify:
            return emitAnyToStringWithNullGuard(
                valueID: value, valueType: type, sema: sema,
                arena: arena, interner: interner, instructions: &instructions
            )
        case .floatToDouble: (callee, resultType) = ("__kk_float_to_double_bits", sema.types.doubleType)
        case .intToFloat: (callee, resultType) = ("kk_int_to_float_bits", sema.types.floatType)
        case .intToDouble: (callee, resultType) = ("kk_int_to_double_bits", sema.types.doubleType)
        case .longToFloat: (callee, resultType) = ("kk_long_to_float", sema.types.floatType)
        case .longToDouble: (callee, resultType) = ("kk_long_to_double", sema.types.doubleType)
        case .toByte: (callee, resultType) = ("kk_int_to_byte", type)
        case .toShort: (callee, resultType) = ("kk_int_to_short", type)
        case .toUByte: (callee, resultType) = ("kk_int_to_ubyte", type)
        case .toUShort: (callee, resultType) = ("kk_int_to_ushort", type)
        }
        return emitNonThrowingCall(
            callee: interner.intern(callee), arg: value, resultType: resultType,
            arena: arena, into: &instructions
        )
    }

    private func emitIndexedElementOperatorCall(
        _ binding: IndexedCompoundAssignElementOperatorBinding,
        element: KIRExprID,
        valueID: KIRExprID,
        callExprID: ExprID?,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        let callee = binding.call.chosenCallee
        if binding.kind == .incrementDecrement {
            let callResult = arena.appendTemporary(type: binding.resultType)
            emitIncrementDecrementOperatorCall(
                callBinding: binding.call,
                operatorName: sema.symbols.symbol(callee)
                    .map { interner.resolve($0.name) } ?? "inc",
                receiverArgument: element,
                callExprID: callExprID,
                result: callResult,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            return callResult
        }
        var arguments = [element]
        let normalized = driver.callSupportLowerer.normalizedCallArguments(
            providedArguments: [valueID],
            callBinding: binding.call,
            chosenCallee: callee,
            spreadFlags: [false],
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        arguments.append(contentsOf: normalized.arguments)
        if let signature = sema.symbols.functionSignature(for: callee),
           !signature.contextParameterTypes.isEmpty
        {
            let contextArguments = contextArgumentValues(
                for: signature,
                callExprID: callExprID,
                callBinding: binding.call,
                sema: sema,
                arena: arena
            )
            arguments.insert(contentsOf: contextArguments, at: min(1, arguments.count))
        }
        let loweredCalleeName: InternedString = if let externalLinkName = sema.symbols.externalLinkName(for: callee),
                                                   !externalLinkName.isEmpty
        {
            interner.intern(externalLinkName)
        } else {
            sema.symbols.symbol(callee)?.name ?? interner.intern("plus")
        }
        let callResult = arena.appendTemporary(type: binding.resultType)
        instructions.append(.call(symbol: callee, callee: loweredCalleeName, arguments: arguments, result: callResult, canThrow: false))
        return binding.kind == .inPlace ? nil : callResult
    }

    func genericArrayElementType(of receiverType: TypeID?, sema: SemaModule) -> TypeID? {
        guard let receiverType,
              case let .classType(classType) = sema.types.kind(of: receiverType),
              let firstArg = classType.args.first
        else {
            return nil
        }
        switch firstArg {
        case let .invariant(t), let .out(t), let .in(t): return t
        case .star: return nil
        }
    }
}
