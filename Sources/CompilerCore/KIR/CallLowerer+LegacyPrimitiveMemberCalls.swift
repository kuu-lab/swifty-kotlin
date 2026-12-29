extension CallLowerer {

    func lowerLegacyPrimitiveMemberOperatorCall(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        calleeNameStr: String,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        chosenCalleeForArgumentAdaptation: SymbolID?,
        requireNonNullableReceiverForConstFold: Bool,
        loweredReceiverID: KIRExprID,
        loweredArgIDs: [KIRExprID],
        result: KIRExprID,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        // Integer inv calls use their selected primitive member or extension.

        let selectsUserNumericExtension = selectsUserNumericExtension(
            calleeNameStr, chosenCallee: chosenCalleeForArgumentAdaptation, sema: sema, interner: interner
        )

        if !selectsUserNumericExtension, args.count == 1,
           calleeNameStr == "mod"
        {
            let floatType = sema.types.make(.primitive(.float, .nonNull))
            let doubleType = sema.types.make(.primitive(.double, .nonNull))
            let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
            let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
            let rhsType = sema.bindings.exprTypes[args[0].expr] ?? sema.types.anyType
            let nonNullRhsType = sema.types.makeNonNullable(rhsType)
            let isFloatingReceiver = nonNullReceiverType == floatType || nonNullReceiverType == doubleType
            let isFloatingRhs = nonNullRhsType == floatType || nonNullRhsType == doubleType
            if isFloatingReceiver, isFloatingRhs {
                let resultType = nonNullReceiverType == doubleType || nonNullRhsType == doubleType ? doubleType : floatType
                var lhs = loweredReceiverID
                var rhs = loweredArgIDs[0]
                if resultType == doubleType {
                    func widened(_ value: KIRExprID, from type: TypeID, emit: inout [KIRInstruction]) -> KIRExprID {
                        guard type == floatType else { return value }
                        let converted = arena.appendExpr(.temporary(Int32(arena.expressions.count)), type: doubleType)
                        emitNonThrowingCall(
                            callee: interner.intern("__kk_float_to_double_bits"),
                            arg: value,
                            result: converted,
                            into: &emit
                        )
                        return converted
                    }
                    lhs = widened(lhs, from: nonNullReceiverType, emit: &instructions)
                    rhs = widened(rhs, from: nonNullRhsType, emit: &instructions)
                }
                instructions.append(.call(
                    callee: interner.intern(resultType == doubleType ? "kk_op_dfloor_mod" : "kk_op_ffloor_mod"),
                    arguments: [lhs, rhs],
                    result: result,
                    canThrow: false
                ))
                return result
            }
        }

        let isSourceArithmeticExtension = isLegacyArithmeticMemberName(calleeNameStr)
            && chosenCalleeForArgumentAdaptation.map {
                sema.symbols.isSourceBackedSymbol($0)
                    && sema.symbols.functionSignature(for: $0)?.receiverType != nil
            } == true
        if !isSourceArithmeticExtension,
           calleeNameStr == "plus", args.count == 1,
           sema.types.makeNonNullable(sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType) == sema.types.charType,
           sema.bindings.exprTypes[args[0].expr] == sema.types.stringType
        {
            let receiverString = emitAnyToStringWithNullGuard(
                valueID: loweredReceiverID, valueType: sema.types.charType,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
            instructions.append(.call(
                callee: interner.intern("__kk_string_concat_flat"),
                arguments: [receiverString, loweredArgIDs[0]], result: result,
                canThrow: false
            ))
            return result
        }

        if args.count == 1,
           let binaryOp = selectedPrimitiveBinaryOperation(chosenCalleeForArgumentAdaptation, sema: sema)
        {
            instructions.append(.binary(op: binaryOp, lhs: loweredReceiverID, rhs: loweredArgIDs[0], result: result))
            return result
        }

        if !isSourceArithmeticExtension, !selectsUserNumericExtension, args.count == 1,
           !isLegacyArithmeticMemberName(calleeNameStr),
           shouldLowerPrimitiveInv(receiverExpr: receiverExpr, sema: sema, nullableReceiverAllowed: requireNonNullableReceiverForConstFold),
           isNumericPrimitiveOperand(args[0].expr, sema: sema)
        {
            let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
            let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
            let rawRhsType = sema.bindings.exprTypes[args[0].expr] ?? sema.types.anyType
            let primitiveCallee = integralMemberOperatorCallee(
                calleeNameStr, receiverType: nonNullReceiverType, rawRhsType: rawRhsType,
                types: sema.types, interner: interner
            )
            if let primitiveCallee {
                instructions.append(.call(callee: primitiveCallee, arguments: [loweredReceiverID, loweredArgIDs[0]], result: result, canThrow: false))
                return result
            }
        }
        return nil
    }

    // A selected ordinary user extension owns its body even when its
    // receiver/name/result happen to match a legacy intrinsic conversion.
    // Linked stdlib declarations and genuine compiler-defined members retain
    // their existing numeric bridge; imported user bodies have mangled links.
    func selectedOrdinaryConversionRequiresInvocation(_ selected: SymbolID?, sema: SemaModule) -> Bool {
        guard let (candidate, symbol) = sourceBackedMemberFunctionSelection(selected, sema: sema),
              !symbol.flags.contains(.compilerDefinedMember),
              !sema.symbols.isSyntheticStubSymbol(candidate),
              sema.symbols.functionSignature(for: candidate)?.receiverType != nil
        else { return false }
        if symbol.flags.contains(.importedLibrary) {
            return !sema.symbols.isImportedStdlibSymbol(candidate)
        }
        return sema.symbols.externalLinkName(for: candidate) == nil
    }

    func lowerPrimitiveMemberConversionCall(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeNameStr: String,
        args: [CallArgument],
        sema: SemaModule,
        interner: StringInterner,
        arena: KIRArena,
        selectedCallee: SymbolID?,
        loweredReceiverID: KIRExprID,
        result: KIRExprID,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard args.isEmpty else { return nil }
        if let type = selectedSameTypePrimitiveIdentity(selectedCallee, sema: sema) {
            let receiver = materializePrimitiveValue(
                loweredReceiverID, toType: type, sema: sema,
                arena: arena, instructions: &instructions
            ) ?? loweredReceiverID
            instructions.append(.copy(from: receiver, to: result))
            return result
        }
        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        let rawNonNullReceiverType = sema.types.makeNonNullable(receiverType)
        let nonNullReceiverType = smartcastNarrowedPrimitiveType(of: rawNonNullReceiverType, sema: sema)
            ?? rawNonNullReceiverType
        let resultType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
        let nonNullResultType = sema.types.makeNonNullable(resultType)
        guard let plan = primitiveMemberConversionPlan(
            calleeNameStr, receiverType: nonNullReceiverType, resultType: nonNullResultType,
            types: sema.types, interner: interner
        ), !selectedOrdinaryConversionRequiresInvocation(selectedCallee, sema: sema)
        else { return nil }

        // Materialize the receiver's primitive payload rather than unboxing
        // its erased box using the conversion's result type.
        let conversionReceiverID = materializePrimitiveValue(
            loweredReceiverID, toType: nonNullReceiverType, sema: sema,
            arena: arena, instructions: &instructions
        ) ?? loweredReceiverID
        switch plan {
        case let .runtime(callee):
            instructions.append(.call(callee: callee, arguments: [conversionReceiverID], result: result, canThrow: false))
        case .representationPreserving:
            instructions.append(.copy(from: conversionReceiverID, to: result))
        }
        return result
    }

    func selectsUserNumericExtension(
        _ name: String,
        chosenCallee: SymbolID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let chosenCallee, let symbol = sema.symbols.symbol(chosenCallee) else { return false }
        if isLegacyArithmeticMemberName(name),
           let receiver = sema.symbols.functionSignature(for: chosenCallee)?.receiverType
        {
            let nonNullReceiver = sema.types.makeNonNullable(receiver)
            if sema.types.isSigned(nonNullReceiver)
                || nonNullReceiver == sema.types.floatType || nonNullReceiver == sema.types.doubleType
                || sema.types.isUnsigned(nonNullReceiver)
            {
                // Declared arithmetic operators own their ABI; keep the raw route
                // only for numeric operators that still need the fallback.
                return symbol.flags.contains(.compilerDefinedMember) || sema.symbols.isSourceBackedSymbol(chosenCallee)
            }
        }
        if name == "floorDiv" || name == "mod" {
            return (sema.symbols.isSourceBackedSymbol(chosenCallee) && !sema.symbols.isSyntheticStubSymbol(chosenCallee))
                || symbol.fqName.first != interner.intern("kotlin")
        }
        return false
    }

    func isLegacyArithmeticMemberName(_ name: String) -> Bool {
        switch name {
        case "plus", "minus", "times", "div", "rem": true
        default: false
        }
    }

}
