extension CallLowerer {

    func retainedFloatingModTypes(
        receiverExpr: ExprID,
        argumentExpr: ExprID,
        sema: SemaModule
    ) -> (receiver: TypeID, argument: TypeID, result: TypeID)? {
        let floatType = sema.types.make(.primitive(.float, .nonNull))
        let doubleType = sema.types.make(.primitive(.double, .nonNull))
        let receiver = sema.types.makeNonNullable(sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType)
        let argument = sema.types.makeNonNullable(sema.bindings.exprTypes[argumentExpr] ?? sema.types.anyType)
        guard receiver == floatType || receiver == doubleType,
              argument == floatType || argument == doubleType else { return nil }
        let result = receiver == doubleType || argument == doubleType ? doubleType : floatType
        return (receiver, argument, result)
    }

    func emitRetainedFloatingMod(
        receiver: KIRExprID,
        argument: KIRExprID,
        result: KIRExprID,
        types: (receiver: TypeID, argument: TypeID, result: TypeID),
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        let floatType = sema.types.floatType
        let doubleType = sema.types.doubleType
        func widened(_ value: KIRExprID, from type: TypeID, emit: inout [KIRInstruction]) -> KIRExprID {
            guard types.result == doubleType, type == floatType else { return value }
            let converted = arena.appendTemporary(type: doubleType)
            emitNonThrowingCall(
                callee: interner.intern("__kk_float_to_double_bits"),
                arg: value,
                result: converted,
                into: &emit
            )
            return converted
        }
        let lhs = widened(receiver, from: types.receiver, emit: &instructions)
        let rhs = widened(argument, from: types.argument, emit: &instructions)
        instructions.append(.call(
            callee: interner.intern(types.result == doubleType ? "__kk_op_dfloor_mod" : "__kk_op_ffloor_mod"),
            arguments: [lhs, rhs],
            result: result,
            canThrow: false
        ))
    }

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
           calleeNameStr == "mod",
           let types = retainedFloatingModTypes(receiverExpr: receiverExpr, argumentExpr: args[0].expr, sema: sema)
        {
            emitRetainedFloatingMod(
                receiver: loweredReceiverID, argument: loweredArgIDs[0], result: result,
                types: types, sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
            return result
        }

        let isSourceArithmeticExtension = isLegacyArithmeticMemberName(calleeNameStr)
            && chosenCalleeForArgumentAdaptation.map {
                sema.symbols.isSourceBackedSymbol($0)
                    && sema.symbols.functionSignature(for: $0)?.receiverType != nil
            } == true
        if !isSourceArithmeticExtension,
           isLegacyCharStringPlusCall(calleeNameStr, receiverExpr: receiverExpr, args: args, sema: sema)
        {
            emitLegacyCharStringPlus(
                receiver: loweredReceiverID, argument: loweredArgIDs[0], result: result,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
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
            let primitiveCallee = retainedIntegralFlooringCallee(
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

    func isLegacyCharStringPlusCall(
        _ calleeName: String,
        receiverExpr: ExprID,
        args: [CallArgument],
        sema: SemaModule
    ) -> Bool {
        calleeName == "plus" && args.count == 1
            && sema.types.makeNonNullable(sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType) == sema.types.charType
            && sema.bindings.exprTypes[args[0].expr] == sema.types.stringType
    }

    func emitLegacyCharStringPlus(
        receiver: KIRExprID,
        argument: KIRExprID,
        result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        let receiverString = emitAnyToStringWithNullGuard(
            valueID: receiver, valueType: sema.types.charType,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
        instructions.append(.call(
            callee: interner.intern("__kk_string_concat_flat"),
            arguments: [receiverString, argument], result: result,
            canThrow: false
        ))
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
