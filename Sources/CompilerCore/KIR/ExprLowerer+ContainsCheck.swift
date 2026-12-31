extension ExprLowerer {
    /// `when` branch conditions (`ControlFlowLowerer+WhenExpr.swift`) reuse the
    /// subject's single lowering here instead of re-lowering `lhsExpr`, which
    /// would re-evaluate a side-effecting subject once per `in`/`!in` branch.
    /// Standalone membership evaluates the container (`rhsExpr`) before the
    /// element (`lhsExpr`), matching the desugared `rhs.contains(lhs)` call.
    func lowerContainsCheck(
        exprID: ExprID,
        preLoweredLhsID: KIRExprID? = nil,
        lhsExpr: ExprID,
        rhsExpr: ExprID,
        negated: Bool,
        boundType: TypeID?,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let boolType = sema.types.make(.primitive(.boolean, .nonNull))
        let rawContainerID = lowerExpr(
            rhsExpr, ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions
        )
        let containerID: KIRExprID
        // The standalone receiver is evaluated before its element, which may
        // reassign the original local before the selected extension consumes it.
        if preLoweredLhsID == nil,
           !sema.symbols.isRecordingOverloadReads,
           driver.callLowerer.needsEvaluationOrderFreeze(rhsExpr, ast: ast, sema: sema),
           driver.callLowerer.expressionMayMutateState(lhsExpr, ast: ast),
           let localSymbol = sema.bindings.identifierSymbol(for: rhsExpr),
           driver.ctx.localValue(for: localSymbol) == rawContainerID,
           let containerType = sema.bindings.exprTypes[rhsExpr],
           driver.ctx.localDeclaredType(for: localSymbol) == containerType,
           arena.exprType(rawContainerID) == containerType,
           case let .classType(nominal) = sema.types.kind(of: containerType),
           nominal.nullability == .nonNull,
           nominal.args.isEmpty,
           let container = sema.symbols.symbol(nominal.classSymbol),
           container.kind == .class,
           !container.flags.contains(.valueType),
           sema.bindings.floatingPointRangeElementType(forExpr: rhsExpr) == nil,
           sema.bindings.floatingPointRangeElementType(forSymbol: localSymbol) == nil,
           let binding = sema.bindings.callBinding(for: exprID),
           binding.parameterMapping[0] == 0,
           binding.contextParameterArgumentMapping.isEmpty,
           binding.contextParameterReceiverSymbols.isEmpty,
           binding.boundContextParameterTypes.isEmpty,
           binding.dispatchReceiverSymbol == nil,
           let selected = sema.symbols.symbol(binding.chosenCallee),
           selected.kind == .function,
           selected.flags.contains(.operatorFunction),
           !selected.flags.contains(.localFunction),
           sema.symbols.isSourceBackedSymbol(binding.chosenCallee),
           sema.symbols.memberExtensionOwnerSymbol(for: binding.chosenCallee) == nil,
           sema.symbols.externalLinkNameIfKnown(for: binding.chosenCallee) == nil,
           let signature = sema.symbols.functionSignature(for: binding.chosenCallee),
           signature.receiverType == containerType,
           signature.typeParameterSymbols.isEmpty,
           signature.contextReceiverTypes.isEmpty,
           signature.contextParameterTypes.isEmpty,
           !signature.isSuspend,
           signature.parameterTypes == [sema.types.intType],
           sema.bindings.exprTypes[lhsExpr] == sema.types.intType,
           signature.returnType == boolType,
           !signature.valueParameterIsVararg.contains(true),
           driver.ctx.callableValueInfo(for: rawContainerID) == nil,
           arena.callableValueInfo(for: rawContainerID) == nil,
           arena.platformNullAssertMessages[rawContainerID] == nil,
           !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(rawContainerID)
        {
            containerID = driver.callLowerer.freezeEvaluationOrderOperand(rawContainerID, arena: arena, instructions: &instructions)
        } else {
            containerID = rawContainerID
        }
        let elementID = preLoweredLhsID ?? lowerExpr(
            lhsExpr, ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions
        )
        let floatingPointPlan = floatingPointRangeContainsPlan(
            for: rhsExpr, value: lhsExpr, sema: sema, ast: ast)

        let containsResult = arena.appendTemporary(type: negated ? boolType : (boundType ?? boolType))
        if let chosen = sema.bindings.callBinding(for: exprID)?.chosenCallee,
           sema.symbols.externalLinkName(for: chosen) == "__kk_range_contains",
           let receiverType = sema.bindings.exprTypes[rhsExpr],
           driver.callLowerer.emitLinkedFloatingOpenRangeDispatch(
               chosenCallee: chosen, receiverExpr: rhsExpr,
               receiverType: receiverType, receiverID: containerID, ast: ast,
               arguments: [containerID, elementID], result: containsResult,
               sema: sema, arena: arena, interner: interner, instructions: &instructions
           ) {
            // The existing negation and when-subject handling below are shared.
        } else if let floatingPointPlan {
            emitFloatingPointRangeContains(
                floatingPointPlan, rangeID: containerID, valueID: elementID,
                valueExpr: lhsExpr, resultID: containsResult, sema: sema,
                arena: arena, interner: interner, instructions: &instructions
            )
        } else {
            appendContainsCall(
                exprID: exprID,
                elementID: elementID,
                containerID: containerID,
                containerExpr: rhsExpr,
                resultID: containsResult,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
        }
        guard negated else { return containsResult }
        let result = arena.appendTemporary(type: boundType ?? boolType)
        let falseValue = arena.appendExpr(.boolLiteral(false), type: boolType)
        instructions.append(.constValue(result: falseValue, value: .boolLiteral(false)))
        instructions.append(.binary(op: .equal, lhs: containsResult, rhs: falseValue, result: result))
        return result
    }

    private func appendContainsCall(
        exprID: ExprID,
        elementID: KIRExprID,
        containerID: KIRExprID,
        containerExpr: ExprID,
        resultID: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        if
           let callBinding = sema.bindings.callBindings[exprID],
           callBinding.chosenCallee != .invalid,
           let signature = sema.symbols.functionSignature(for: callBinding.chosenCallee),
           signature.receiverType != nil
              || isRangeObjectReceiver(containerExpr, sema: sema, interner: interner)
        {
            let calleeName: InternedString
            // Set when `calleeName` is a concrete runtime range bridge rather
            // than the member itself; such callees must never be dispatched
            // through a vtable/itable (mirrors the remap gate in
            // `CallLowerer+MemberCallEmission`).
            var remappedToRangeBridge = false
            if let linkName = sema.symbols.externalLinkName(for: callBinding.chosenCallee),
               !linkName.isEmpty
            {
                let declaredLink = interner.intern(linkName)
                // As in direct and safe member calls, the selected OpenEndRange
                // declaration's generic link can require a typed carrier ABI.
                if linkName == "__kk_range_contains",
                   let receiverType = sema.bindings.exprTypes[containerExpr],
                   let specializedLink = driver.callLowerer.closedRangeInterfaceRuntimeName(
                       memberName: "contains",
                       receiverExpr: containerExpr,
                       receiverType: receiverType,
                       chosenCallee: callBinding.chosenCallee,
                       requireLinkedOpenEndRangeMember: true,
                       sema: sema,
                       interner: interner
                   ), specializedLink != declaredLink
                {
                    instructions.append(.call(
                        callee: specializedLink,
                        arguments: [containerID, elementID],
                        result: resultID,
                        canThrow: false
                    ))
                    return
                }
                calleeName = declaredLink
            } else if let receiverType = sema.bindings.exprTypes[containerExpr],
                      let rangeLink = driver.callLowerer.closedRangeInterfaceRuntimeName(
                          memberName: "contains",
                          receiverExpr: containerExpr,
                          receiverType: receiverType,
                          chosenCallee: callBinding.chosenCallee,
                          sema: sema,
                          interner: interner
                      )
            {
                calleeName = rangeLink
                remappedToRangeBridge = true
            } else if let sym = sema.symbols.symbol(callBinding.chosenCallee) {
                calleeName = sym.name
            } else {
                calleeName = interner.intern("contains")
            }
            // An open member `contains` must dispatch on the container's
            // runtime type, exactly like `container.contains(element)`.
            // A virtual call supplies the receiver through its own field, so
            // a nominal member (receiverType == nil) only passes the value
            // argument; an extension callee still carries its receiver as
            // argument 0, which tryEmitVirtualDispatch drops.
            let virtualArguments: [KIRExprID] = signature.receiverType == nil
                ? [elementID]
                : [containerID, elementID]
            if !remappedToRangeBridge,
               let virtualInstruction = driver.callLowerer.tryEmitVirtualDispatch(
                   chosenCallee: callBinding.chosenCallee,
                   calleeName: calleeName,
                   receiverExpr: containerExpr,
                   loweredReceiverID: containerID,
                   isSuperCall: false,
                   finalArguments: virtualArguments,
                   result: resultID,
                   sema: sema,
                   arena: arena,
                   interner: interner
               )
            {
                // KUU-763: an interface-typed `ClosedRange`/`ClosedFloatingPointRange`
                // receiver holding a floating-point range box has no itable —
                // probe the runtime representation before dispatching.
                let probeEndLabel = driver.callLowerer.emitFloatingPointRangeMemberProbe(
                    chosenCallee: callBinding.chosenCallee,
                    receiverID: containerID,
                    arguments: [containerID, elementID],
                    result: resultID,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                instructions.append(virtualInstruction)
                if let probeEndLabel { instructions.append(.label(probeEndLabel)) }
                return
            }
            instructions.append(.call(
                symbol: callBinding.chosenCallee,
                callee: calleeName,
                arguments: [containerID, elementID],
                result: resultID,
                canThrow: false
            ))
        } else {
            instructions.append(.call(
                callee: interner.intern("kk_op_contains"),
                arguments: [containerID, elementID],
                result: resultID,
                canThrow: false
            ))
        }
    }

    /// `kk_op_contains` only recognizes runtime range boxes, collections and
    /// arrays — a heap object such as a `ComparableRange` or a user-defined
    /// `ClosedRange` implementation falls through and silently yields false.
    /// When the container's static type conforms to `ClosedRange` or
    /// `OpenEndRange`, a member `contains` callee (signature.receiverType ==
    /// nil) must dispatch through the resolved callee: the runtime-range
    /// bridge remap still covers tracked boxes, while source objects go
    /// through interface dispatch (KUU-2941).
    private func isRangeObjectReceiver(
        _ containerExpr: ExprID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let containerType = sema.bindings.exprTypes[containerExpr],
              let (containerClass, _) = resolveClassTypeSymbol(
                  sema.types.makeNonNullable(containerType), sema: sema
              )
        else {
            return false
        }
        for name in ["ClosedRange", "OpenEndRange"] {
            if let rangeSymbol = sema.symbols.lookup(
                fqName: ["kotlin", "ranges", name].map(interner.intern)
            ), sema.types.isNominalSubtypeSymbol(containerClass.classSymbol, of: rangeSymbol) {
                return true
            }
        }
        return false
    }

    private func floatingPointRangeContainsPlan(
        for rangeExpr: ExprID,
        value valueExpr: ExprID,
        sema: SemaModule,
        ast: ASTModule) -> LeanFloatingPointRangeContainsPlanner.Plan? {
        let elementType = sema.bindings.floatingPointRangeElementType(forExpr: rangeExpr)
            ?? sema.bindings.identifierSymbol(for: rangeExpr).flatMap {
                sema.bindings.floatingPointRangeElementType(forSymbol: $0)
        }
        let valueType = sema.types.makeNonNullable(
            sema.bindings.exprTypes[valueExpr] ?? sema.types.anyType
        )
        let rangeOperator: BinaryOp?
        if case let .binary(op, _, _, _) = ast.arena.expr(rangeExpr) {
            rangeOperator = op
        } else {
            rangeOperator = nil
        }
        return LeanFloatingPointRangeContainsPlanner.authoritativePlan(
            .init(
                elementType: elementType,
                valueType: valueType,
                floatType: sema.types.floatType,
                doubleType: sema.types.doubleType,
                rangeOperator: rangeOperator
            )
        )
    }

    private func emitFloatingPointRangeContains(
        _ plan: LeanFloatingPointRangeContainsPlanner.Plan,
        rangeID: KIRExprID,
        valueID: KIRExprID,
        valueExpr: ExprID,
        resultID: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        func call(_ callee: String, _ arguments: [KIRExprID], _ result: KIRExprID) {
            instructions.append(.call(callee: interner.intern(callee), arguments: arguments, result: result, canThrow: false))
        }
        func convert(_ callee: String, _ operand: KIRExprID, _ type: TypeID) -> KIRExprID {
            let converted = arena.appendTemporary(type: type)
            call(callee, [operand], converted)
            return converted
        }
        switch plan {
        case .floatDirect:
            call("__kk_float_range_contains", [rangeID, valueID], resultID)
        case .truncateValueToFloat:
            let floatValue = convert("kk_double_to_float", valueID, sema.types.floatType)
            call("__kk_float_range_contains", [rangeID, floatValue], resultID)
        case .doubleDirect:
            let valueType = sema.types.makeNonNullable(
                sema.bindings.exprTypes[valueExpr] ?? sema.types.anyType
            )
            let doubleValue: KIRExprID = if valueType == sema.types.floatType {
                convert("__kk_float_to_double_bits", valueID, sema.types.doubleType)
            } else {
                valueID
            }
            call("__kk_double_range_contains", [rangeID, doubleValue], resultID)
        case let .promoteFloatBounds(endExclusive):
            let boolType = sema.types.make(.primitive(.boolean, .nonNull))
            let floatType = sema.types.floatType
            let doubleType = sema.types.doubleType
            let startFloat = arena.appendTemporary(type: floatType)
            call("__kk_float_range_start", [rangeID], startFloat)
            let endFloat = arena.appendTemporary(type: floatType)
            call("__kk_float_range_endInclusive", [rangeID], endFloat)
            let start = convert("__kk_float_to_double_bits", startFloat, doubleType)
            let end = convert("__kk_float_to_double_bits", endFloat, doubleType)
            let aboveStart = arena.appendTemporary(type: boolType)
            instructions.append(.binary(op: .lessOrEqual, lhs: start, rhs: valueID, result: aboveStart))
            let belowEnd = arena.appendTemporary(type: boolType)
            instructions.append(.binary(
                op: endExclusive ? .lessThan : .lessOrEqual,
                lhs: valueID,
                rhs: end,
                result: belowEnd
            ))
            let falseValue = arena.appendExpr(.boolLiteral(false), type: boolType)
            instructions.append(.constValue(result: falseValue, value: .boolLiteral(false)))
            instructions.append(.copy(from: falseValue, to: resultID))
            let endLabel = driver.ctx.makeLoopLabel()
            instructions.append(.jumpIfEqual(lhs: aboveStart, rhs: falseValue, target: endLabel))
            instructions.append(.copy(from: belowEnd, to: resultID))
            instructions.append(.label(endLabel))
        }
    }

}
