
extension CallLowerer {
    func tryLowerPrimitiveCompareTo(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        precomputedReceiver: KIRExprID? = nil,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        let knownNames = KnownCompilerNames(interner: interner)
        guard args.count == 1,
              calleeName == knownNames.compareTo,
              let chosen = sema.bindings.callBindings[exprID]?.chosenCallee,
              let comparable = sema.types.comparableInterfaceSymbol,
              sema.symbols.parentSymbol(for: chosen) == comparable,
              sema.symbols.externalLinkName(for: chosen) == "__kk_comparable_compareTo",
              let signature = sema.symbols.functionSignature(for: chosen),
              signature.parameterTypes.count == 1, signature.returnType == sema.types.intType,
              let receiverType = sema.bindings.exprTypes[receiverExpr],
              let receiverKind = primitiveCompareABIKind(for: receiverType, sema: sema),
              let argType = sema.bindings.exprTypes[args[0].expr]
        else {
            return nil
        }
        guard let argumentKind = primitiveCompareABIKind(for: argType, sema: sema) else { return nil }
        func isSignedNumeric(_ type: TypeID) -> Bool {
            switch sema.types.kind(of: sema.types.makeNonNullable(type)) {
            case .primitive(.byte, _), .primitive(.short, _), .primitive(.int, _),
                 .primitive(.long, _), .primitive(.float, _), .primitive(.double, _):
                true
            default:
                false
            }
        }
        let isNumericComparison = isSignedNumeric(receiverType) && isSignedNumeric(argType)
        let unsignedReceiver = sema.types.isUnsigned(receiverType)
        let unsignedArgument = sema.types.isUnsigned(argType)
        let isUnsignedComparison = unsignedReceiver && unsignedArgument
        guard isNumericComparison || isUnsignedComparison
            || (!unsignedReceiver && !unsignedArgument && argumentKind == receiverKind)
        else { return nil }

        let kind: PrimitiveCompareABIKind
        if isUnsignedComparison {
            if receiverKind == .ulong || argumentKind == .ulong {
                kind = .ulong
            } else if receiverKind == .uint || argumentKind == .uint {
                kind = .uint
            } else {
                // UByte/UShort fit into a non-negative signed word.
                kind = .int
            }
        } else if isNumericComparison {
            if receiverKind == .double || argumentKind == .double {
                kind = .double
            } else if receiverKind == .float || argumentKind == .float {
                kind = .float
            } else if receiverKind == .long || argumentKind == .long {
                kind = .long
            } else {
                kind = .int
            }
        } else {
            kind = receiverKind
        }
        var lhsID = precomputedReceiver ?? driver.lowerExpr(
            receiverExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        if precomputedReceiver != nil, nonNullReceiverType != receiverType {
            let unboxedReceiver = arena.appendTemporary(type: nonNullReceiverType)
            instructions.append(.copy(from: lhsID, to: unboxedReceiver))
            lhsID = unboxedReceiver
        }
        // Direct primitive member calls must retain the evaluated receiver,
        // even when the RHS writes its local slot before numeric widening.
        if precomputedReceiver == nil,
           !sema.symbols.isRecordingOverloadReads,
           arena.exprType(lhsID) == receiverType,
           case .primitive(_, .nonNull) = sema.types.kind(of: receiverType),
           needsEvaluationOrderFreeze(receiverExpr, ast: ast, sema: sema),
           expressionMayMutateState(args[0].expr, ast: ast),
           driver.ctx.callableValueInfo(for: lhsID) == nil,
           arena.callableValueInfo(for: lhsID) == nil,
           arena.platformNullAssertMessages[lhsID] == nil,
           !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(lhsID)
        {
            lhsID = freezeEvaluationOrderOperand(lhsID, arena: arena, instructions: &instructions)
        }
        var rhsID = driver.lowerExpr(
            args[0].expr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        if kind == .float || kind == .double {
            lhsID = widenIntegerOperandToFloatingPoint(
                lhsID, operandTypeID: nonNullReceiverType,
                isFloatingPoint: receiverKind == .float || receiverKind == .double, toDouble: kind == .double,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
            rhsID = widenIntegerOperandToFloatingPoint(
                rhsID, operandTypeID: argType,
                isFloatingPoint: argumentKind == .float || argumentKind == .double, toDouble: kind == .double,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
        }
        if isUnsignedComparison {
            // Narrow unsigned storage, including signed-array reinterpretation
            // views, may carry sign-extended bits. Normalize to its declared
            // width before the existing unsigned word comparator; ULong
            // already occupies the full word. This is a representation
            // conversion, not another member-resolution decision.
            func unsignedWord(_ value: KIRExprID, type: TypeID) -> KIRExprID {
                let primitive = sema.types.makeNonNullable(type)
                let raw = materializePrimitiveValue(
                    value, toType: primitive, sema: sema, arena: arena, instructions: &instructions
                ) ?? value
                let mask: Int64
                switch sema.types.kind(of: primitive) {
                case .primitive(.ubyte, .nonNull): mask = 0xFF
                case .primitive(.ushort, .nonNull): mask = 0xFFFF
                case .primitive(.uint, .nonNull): mask = 0xFFFF_FFFF
                default: return raw
                }
                let maskID = emitConstant(.intLiteral(mask), type: primitive, arena: arena, into: &instructions)
                let normalized = arena.appendTemporary(type: primitive)
                instructions.append(.call(
                    callee: interner.intern("kk_bitwise_and"),
                    arguments: [raw, maskID], result: normalized, canThrow: false
                ))
                return normalized
            }
            lhsID = unsignedWord(lhsID, type: nonNullReceiverType)
            rhsID = unsignedWord(rhsID, type: argType)
        }
        let callee: String
        var arguments = [lhsID, rhsID]
        if kind == .char {
            callee = "kk_char_compareTo"
        } else {
            callee = "kk_primitive_compareTo"
            arguments.append(emitConstant(
                .intLiteral(Int64(kind.rawValue)), type: sema.types.intType, arena: arena, into: &instructions
            ))
        }

        let resultType = sema.types.makeNonNullable(sema.bindings.exprTypes[exprID] ?? sema.types.intType)
        let result = arena.appendTemporary(type: resultType)
        instructions.append(.call(
            callee: interner.intern(callee),
            arguments: arguments,
            result: result,
            canThrow: false
        ))
        return result
    }
}
