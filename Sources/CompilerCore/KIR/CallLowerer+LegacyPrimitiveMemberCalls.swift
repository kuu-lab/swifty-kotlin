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
                    if nonNullReceiverType == floatType {
                        let converted = arena.appendExpr(.temporary(Int32(arena.expressions.count)), type: doubleType)
                        emitNonThrowingCall(
                            callee: interner.intern("__kk_float_to_double_bits"),
                            arg: lhs,
                            result: converted,
                            into: &instructions
                        )
                        lhs = converted
                    }
                    if nonNullRhsType == floatType {
                        let converted = arena.appendExpr(.temporary(Int32(arena.expressions.count)), type: doubleType)
                        emitNonThrowingCall(
                            callee: interner.intern("__kk_float_to_double_bits"),
                            arg: rhs,
                            result: converted,
                            into: &instructions
                        )
                        rhs = converted
                    }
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

        let isSourceArithmeticExtension = explicitFloatingOrCharArithmeticOp(calleeNameStr) != nil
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

        // operator/narrowing passes type it. The integer-receiver fast path
        // below only knows `kk_op_*` on integral slots, so any floating-point
        // operand must take the operator path to get its widening conversions.
        if !isSourceArithmeticExtension, args.count == 1,
           let binaryOp = explicitFloatingOrCharArithmeticOp(calleeNameStr),
           isNumericPrimitiveOperand(args[0].expr, sema: sema),
           !(sema.bindings.isRangeExpr(receiverExpr) || ControlFlowTypeChecker.isRangeExpression(receiverExpr, ast: ast))
        {
            let receiverType = sema.types.makeNonNullable(sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType)
            let argumentType = sema.types.makeNonNullable(
                sema.bindings.exprTypes[args[0].expr] ?? sema.types.anyType
            )
            let receiverIsFloatingOrChar = receiverType == sema.types.charType
                || receiverType == sema.types.floatType
                || receiverType == sema.types.doubleType
            let usesFloatingPointOperands = receiverIsFloatingOrChar
                || argumentType == sema.types.floatType
                || argumentType == sema.types.doubleType
            if usesFloatingPointOperands, sema.types.isBuiltinArithmeticOperand(receiverType) {
                instructions.append(.binary(op: binaryOp, lhs: loweredReceiverID, rhs: loweredArgIDs[0], result: result))
                return result
            }
        }

        let isRangePlusMinusReceiver = ["plus", "minus"].contains(calleeNameStr)
            && (sema.bindings.isRangeExpr(receiverExpr)
                || ControlFlowTypeChecker.isRangeExpression(receiverExpr, ast: ast))
        if !isSourceArithmeticExtension, !selectsUserNumericExtension, args.count == 1,
           !hasOrdinaryPrimitiveMemberSelection(chosenCalleeForArgumentAdaptation, sema: sema, interner: interner),
           !isRangePlusMinusReceiver,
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

    func lowerLegacyIntLongToStringCall(
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        loweredReceiverID: KIRExprID,
        result: KIRExprID,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        if calleeName == interner.intern("toString"),
           args.isEmpty
        {
            let intType = sema.types.make(.primitive(.int, .nonNull))
            let longType = sema.types.make(.primitive(.long, .nonNull))
            let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
            let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
            if nonNullReceiverType == intType || nonNullReceiverType == longType {
                let stringReceiverID: KIRExprID
                if nonNullReceiverType == longType {
                    // kk_any_to_string treats the raw null sentinel as null.
                    // Long.MIN_VALUE has the same representation, so box a
                    // Long receiver before generic stringification; the
                    // non-null variant preserves the value at that boundary.
                    stringReceiverID = boxValueForAnySlot(
                        loweredReceiverID,
                        sourceType: receiverType,
                        types: sema.types,
                        symbols: sema.symbols,
                        interner: interner,
                        arena: arena,
                        resultType: sema.types.anyType,
                        requireNonNull: sema.types.nullability(of: receiverType) == .nonNull,
                        sema: sema,
                        into: &instructions
                    )
                } else {
                    stringReceiverID = loweredReceiverID
                }
                let tagID = arena.appendExpr(.intLiteral(1), type: intType)
                instructions.append(.constValue(result: tagID, value: .intLiteral(1)))
                instructions.append(.call(
                    callee: interner.intern("kk_any_to_string"),
                    arguments: [stringReceiverID, tagID],
                    result: result,
                    canThrow: false
                ))
                return result
            }
        }
        return nil
    }

    func lowerLegacyPrimitiveConversionCall(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeNameStr: String,
        args: [CallArgument],
        sema: SemaModule,
        interner: StringInterner,
        arena: KIRArena,
        loweredReceiverID: KIRExprID,
        result: KIRExprID,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        if args.isEmpty {
            let intType = sema.types.make(.primitive(.int, .nonNull))
            let longType = sema.types.make(.primitive(.long, .nonNull))
            let uintType = sema.types.make(.primitive(.uint, .nonNull))
            let ulongType = sema.types.make(.primitive(.ulong, .nonNull))
            let ubyteType = sema.types.make(.primitive(.ubyte, .nonNull))
            let ushortType = sema.types.make(.primitive(.ushort, .nonNull))
            let byteType = sema.types.byteType
            let shortType = sema.types.shortType
            let charType = sema.types.charType
            let floatType = sema.types.make(.primitive(.float, .nonNull))
            let doubleType = sema.types.make(.primitive(.double, .nonNull))
            let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
            let rawNonNullReceiverType = sema.types.makeNonNullable(receiverType)
            let nonNullReceiverType = smartcastNarrowedPrimitiveType(of: rawNonNullReceiverType, sema: sema)
                ?? rawNonNullReceiverType
            let resultType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
            let nonNullResultType = sema.types.makeNonNullable(resultType)
            // The lowered receiver can still carry its erased/boxed
            // representation (an `Any` slot holds e.g. a RuntimeCharBox
            // after `x is Char`) while the bound type names a non-null
            // primitive. Materialize the raw value so conversion callees —
            // and the identity `.copy` below, which ABI lowering would
            // otherwise map to the *result* type's unboxer — consume the
            // primitive payload, not the box handle.
            let conversionReceiverID = materializePrimitiveValue(
                loweredReceiverID, toType: nonNullReceiverType, sema: sema,
                arena: arena, instructions: &instructions
            ) ?? loweredReceiverID
            let calleeStr = calleeNameStr
            let conversionCallee = primitiveMemberConversionCallee(
                calleeStr, receiverType: nonNullReceiverType, resultType: nonNullResultType,
                types: sema.types, interner: interner
            )
            if let callee = conversionCallee {
                instructions.append(.call(callee: callee, arguments: [conversionReceiverID], result: result, canThrow: false))
                return result
            }
            let isRepresentationPreservingConversion =
                (calleeStr == "toLong" && nonNullReceiverType == ulongType && nonNullResultType == longType)
                    || (calleeStr == "toULong" && nonNullReceiverType == longType && nonNullResultType == ulongType)
                    || (calleeStr == "toInt" && nonNullReceiverType == charType && nonNullResultType == intType)
                    || (calleeStr == "toInt" && (nonNullReceiverType == byteType || nonNullReceiverType == shortType) && nonNullResultType == intType)
                    || (calleeStr == "toLong" && (nonNullReceiverType == byteType || nonNullReceiverType == shortType) && nonNullResultType == longType)
                    || (calleeStr == "toShort" && nonNullReceiverType == byteType && nonNullResultType == shortType)
            if ["toInt", "toUInt", "toLong", "toULong", "toFloat", "toDouble", "toByte", "toShort", "toUByte", "toUShort", "toChar"].contains(calleeStr),
               nonNullReceiverType == nonNullResultType || isRepresentationPreservingConversion,
               nonNullReceiverType == intType || nonNullReceiverType == longType
               || nonNullReceiverType == uintType || nonNullReceiverType == ulongType
               || nonNullReceiverType == ubyteType || nonNullReceiverType == ushortType
               || nonNullReceiverType == byteType || nonNullReceiverType == shortType
               || nonNullReceiverType == floatType || nonNullReceiverType == doubleType
               || nonNullReceiverType == charType
            {
                instructions.append(.copy(from: conversionReceiverID, to: result))
                return result
            }
        }
        return nil
    }

    // A declared primitive member and an applicable source overload both
    // own their selected ABI; the legacy operator table is not an overload resolver.
    func hasOrdinaryPrimitiveMemberSelection(
        _ selected: SymbolID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let selected, let symbol = sema.symbols.symbol(selected) else { return false }
        if symbol.flags.contains(.compilerDefinedMember) { return true }
        guard sema.symbols.isSourceBackedSymbol(selected), !sema.symbols.isSyntheticStubSymbol(selected),
              let receiver = sema.symbols.functionSignature(for: selected)?.receiverType,
              case let .primitive(primitive, _) = sema.types.kind(of: receiver)
        else { return false }
        let memberFQName = [interner.intern("kotlin"), interner.intern(primitive.kotlinName), symbol.name]
        return sema.symbols.lookupAll(fqName: memberFQName).contains {
            sema.symbols.symbol($0)?.flags.contains(.compilerDefinedMember) == true
        }
    }

    func selectsUserNumericExtension(
        _ name: String,
        chosenCallee: SymbolID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let chosenCallee, let symbol = sema.symbols.symbol(chosenCallee) else { return false }
        if let op = explicitFloatingOrCharArithmeticOp(name),
           op == .add || op == .subtract,
           let receiver = sema.symbols.functionSignature(for: chosenCallee)?.receiverType
        {
            let nonNullReceiver = sema.types.makeNonNullable(receiver)
            if sema.types.isSigned(nonNullReceiver)
                || nonNullReceiver == sema.types.floatType || nonNullReceiver == sema.types.doubleType
            {
                // Declared signed additive operators own their ABI; keep the raw route
                // only for numeric operators that still need the fallback.
                return symbol.flags.contains(.compilerDefinedMember) || sema.symbols.isSourceBackedSymbol(chosenCallee)
            }
        }
        if name == "floorDiv" || name == "mod" {
            return symbol.fqName.first != interner.intern("kotlin")
        }
        return false
    }

    func explicitFloatingOrCharArithmeticOp(_ name: String) -> KIRBinaryOp? {
        switch name {
        case "plus": .add
        case "minus": .subtract
        case "times": .multiply
        case "div": .divide
        case "rem": .modulo
        default: nil
        }
    }

}
