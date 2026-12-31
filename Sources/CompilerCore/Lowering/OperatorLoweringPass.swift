
final class OperatorLoweringPass: LoweringPass {
    static let name = "OperatorLowering"
    static let requiredStage: KIRStage = .desugared
    static let producedStage: KIRStage = .desugared

    func shouldRun(module: KIRModule, ctx: KIRContext) -> Bool {
        _ = ctx
        module.ensureFeaturesScanned()
        return !module.features.isDisjoint(with: [.hasBinaryOp, .hasUnaryOp, .hasNullAssert])
    }

    func run(module: KIRModule, ctx: KIRContext) throws {
        let listEqualitySymbol = ctx.sema?.symbols.lookupNominal(
            fqName: Self.listEqualityFQName(interner: ctx.interner)
        )
        module.arena.transformFunctions { function in
            if function.instructionLocations.count == function.body.count,
               !function.body.contains(where: { instruction in
                   switch instruction {
                   case .binary, .unary, .nullAssert: return true
                   default: return false
                   }
               }) {
                return function
            }
            var updated = function
            var newBody = KIRLoweringEmitContext()
            newBody.instructions.reserveCapacity(function.body.count)
            for (index, instruction) in function.body.enumerated() {
                newBody.currentSourceRange = index < function.instructionLocations.count
                    ? function.instructionLocations[index]
                    : nil
                switch instruction {
                case let .binary(op, lhs, rhs, result):
                    lowerBinaryInstruction(
                        op: op, lhs: lhs, rhs: rhs, result: result,
                        arena: module.arena, interner: ctx.interner,
                        types: ctx.sema?.types, symbols: ctx.sema?.symbols,
                        listEqualitySymbol: listEqualitySymbol, newBody: &newBody
                    )
                case let .unary(op, operand, result):
                    let callee: InternedString = switch op {
                    case .not: ctx.interner.intern("kk_op_not")
                    case .unaryPlus: ctx.interner.intern("kk_op_uplus")
                    case .unaryMinus: ctx.interner.intern("kk_op_uminus")
                    }
                    newBody.append(.call(callee: callee, arguments: [operand], result: result, canThrow: false))
                case let .nullAssert(operand, result):
                    lowerNullAssertInstruction(
                        operand: operand,
                        result: result,
                        arena: module.arena,
                        interner: ctx.interner,
                        types: ctx.sema?.types,
                        symbols: ctx.sema?.symbols,
                        newBody: &newBody
                    )
                default:
                    newBody.append(instruction)
                }
            }
            updated.replaceBody(newBody)
            return updated
        }
        module.recordLowering(Self.name)
    }

    private func lowerNullAssertInstruction(
        operand: KIRExprID,
        result: KIRExprID,
        arena: KIRArena,
        interner: StringInterner,
        types: TypeSystem?,
        symbols: SymbolTable?,
        newBody: inout KIRLoweringEmitContext
    ) {
        let resultTypeForPlanning = types.flatMap { _ in arena.exprType(result) }
        let primitiveUnboxCallee: InternedString? = {
            guard let types, let resultType = resultTypeForPlanning else { return nil }
            return unboxCallee(for: types.kind(of: resultType), interner: interner)
        }()
        let valueClassUnboxTarget: SymbolID? = {
            guard let types, let symbols, let resultType = resultTypeForPlanning else { return nil }
            let resultKind = types.kind(of: resultType)
            guard let valueClass = nullableUnderlyingValueClassSymbol(of: resultKind, types: types, symbols: symbols)
                ?? referenceBackedValueClassSymbol(of: resultKind, types: types, symbols: symbols),
                let operandType = arena.exprType(operand),
                valueClassUnboxSourceIsBoxed(types.kind(of: operandType), targetClassSymbol: valueClass)
            else { return nil }
            return valueClass
        }()
        let nullAssertDecision = LeanNullAssertPlanner.authoritativeDecision(
            LeanNullAssertPlanner.Input(
                probeCannotBeNull: operandNullAssertProbeCannotBeNull(operand, arena: arena, types: types, symbols: symbols),
                hasMessage: arena.platformNullAssertMessages[result] != nil,
                hasPrimitiveUnbox: primitiveUnboxCallee != nil,
                hasValueClassUnbox: valueClassUnboxTarget != nil
            )
        )
        let notNullResult = arena.appendTemporary(type: arena.exprType(result))
        let checkedOperand: KIRExprID
        switch nullAssertDecision.probeRoute {
        case .skipProbe:
            // The operand's non-null unboxed representation cannot encode a
            // null value: the sentinel bit pattern is a legitimate payload
            // there (`Long.MIN_VALUE`/`-0.0` for raw primitives, `V(null)` or
            // a colliding payload for an unboxed value class), never a null
            // reference — the probe can only fire spuriously (KUU-3899).
            checkedOperand = operand
        case .notnullMsg:
            checkedOperand = notNullResult
            if let message = arena.platformNullAssertMessages[result] {
                let messageExpr = arena.appendExpr(.stringLiteral(message), type: types?.intType)
                newBody.append(.constValue(result: messageExpr, value: .stringLiteral(message)))
                newBody.append(
                    .call(callee: interner.intern("kk_op_notnull_msg"), arguments: [operand, messageExpr], result: notNullResult, canThrow: true)
                )
            }
        case .notnull:
            checkedOperand = notNullResult
            newBody.append(
                .call(callee: interner.intern("kk_op_notnull"), arguments: [operand], result: notNullResult, canThrow: true)
            )
        }

        if case .primitiveUnbox = nullAssertDecision.resultRoute, let primitiveUnboxCallee {
            newBody.append(
                .call(callee: primitiveUnboxCallee, arguments: [checkedOperand], result: result, canThrow: false)
            )
            return
        }

        // `v!!` where `v: V?` narrows a nullable-underlying or reference-backed
        // value class from its nominal-box slot to the raw `V` payload the
        // non-null type carries — emit the same `kk_value_class_unbox` other
        // `V?` -> `V` boundaries use (KUU-3115/KUU-4086). A redundant `x!!`
        // on a declared `V` keeps its payload verbatim instead: that payload
        // may itself legitimately be a nominal box of the same class
        // (`VC(VC(5))`), which an unconditional unbox would strip.
        if case .valueClassUnbox = nullAssertDecision.resultRoute,
           let types, let symbols,
           let valueClass = valueClassUnboxTarget
        {
            emitValueClassUnboxCall(
                value: checkedOperand, classSymbol: valueClass, result: result,
                types: types, symbols: symbols, interner: interner, arena: arena,
                into: &newBody
            )
        } else {
            newBody.append(.copy(from: checkedOperand, to: result))
        }
    }

    private func operandNullAssertProbeCannotBeNull(
        _ exprID: KIRExprID,
        arena: KIRArena,
        types: TypeSystem?,
        symbols: SymbolTable?
    ) -> Bool {
        guard let types, let typeID = arena.exprType(exprID) else { return false }
        return nullAssertProbeCannotBeNull(types.kind(of: typeID), types: types, symbols: symbols)
    }

    private func unboxCallee(for typeKind: TypeKind, interner: StringInterner) -> InternedString? {
        guard case let .primitive(primitiveType, .nonNull) = typeKind else {
            return nil
        }
        return BoxingCalleeTable.unboxCalleeName(for: primitiveType).map { interner.intern($0) }
    }

    static func listEqualityFQName(interner: StringInterner) -> [InternedString] {
        ["kotlin", "collections", "List"].map(interner.intern)
    }

    static func isListEqualityReceiver(
        _ type: TypeID, types: TypeSystem, listEqualitySymbol: SymbolID?
    ) -> Bool {
        guard case let .classType(receiver) = types.kind(of: types.makeNonNullable(type)),
              let listEqualitySymbol else { return false }
        return types.isNominalSubtypeSymbol(receiver.classSymbol, of: listEqualitySymbol)
    }

    private static func isCheckedEqualityReceiver(
        _ lhs: KIRExprID, arena: KIRArena, types: TypeSystem?, listEqualitySymbol: SymbolID?
    ) -> Bool {
        guard let types, let lhsType = arena.exprType(lhs) else { return false }
        switch types.kind(of: types.makeNonNullable(lhsType)) {
        case .any, .typeParam: return true
        case .classType: return isListEqualityReceiver(lhsType, types: types, listEqualitySymbol: listEqualitySymbol)
        default: return false
        }
    }

    /// Try/catch routing runs before this lowering pass and only sees explicit
    /// calls. Materialize callback-bearing equality there using the same operand
    /// representation rules, rather than deferring a potentially throwing
    /// binary instruction until its local exception handler is gone.
    static func emitCheckedEqualityBeforeExceptionRouting(
        op: KIRBinaryOp, lhs: KIRExprID, rhs: KIRExprID, result: KIRExprID,
        arena: KIRArena, interner: StringInterner, types: TypeSystem, symbols: SymbolTable,
        listEqualitySymbol: @autoclosure () -> SymbolID?,
        instructions: inout [KIRInstruction]
    ) -> Bool {
        guard op == .equal || op == .notEqual else { return false }
        let listEqualitySymbol = listEqualitySymbol()
        guard isCheckedEqualityReceiver(lhs, arena: arena, types: types, listEqualitySymbol: listEqualitySymbol)
        else { return false }
        var emitted = KIRLoweringEmitContext()
        OperatorLoweringPass().lowerBinaryInstruction(
            op: op, lhs: lhs, rhs: rhs, result: result,
            arena: arena, interner: interner, types: types, symbols: symbols,
            listEqualitySymbol: listEqualitySymbol, newBody: &emitted
        )
        instructions.append(contentsOf: emitted.instructions)
        return true
    }

    private func lowerBinaryInstruction(
        op: KIRBinaryOp,
        lhs: KIRExprID,
        rhs: KIRExprID,
        result: KIRExprID,
        arena: KIRArena,
        interner: StringInterner,
        types: TypeSystem?,
        symbols: SymbolTable?,
        listEqualitySymbol: SymbolID?,
        newBody: inout KIRLoweringEmitContext
    ) {
        if op == .add, isCoroutineContextType(lhs, arena: arena, types: types, interner: interner)
            || isCoroutineContextType(rhs, arena: arena, types: types, interner: interner)
        {
            let callee = interner.intern("__kk_context_plus_dispatch")
            newBody.append(.call(callee: callee, arguments: [lhs, rhs], result: result, canThrow: true))
            return
        }

        // A non-null Long/ULong/Double/Float compared with null can have the
        // same raw bits as the null sentinel. Keep folding those cases because
        // this unboxed representation cannot distinguish a cast null from a
        // valid value with the sentinel bits. Other non-null values can safely
        // use the runtime comparison, which preserves unchecked-cast nulls.
        if op == .equal || op == .notEqual {
            func isNullLiteral(_ exprID: KIRExprID) -> Bool {
                arena.expr(exprID) == .null
            }
            func isNonNullPrimitiveLike(_ exprID: KIRExprID) -> Bool {
                guard let types, let typeID = arena.exprType(exprID) else { return false }
                let kind = resolveValueClassKind(types.kind(of: typeID), types: types, symbols: symbols)
                if case let .primitive(primitive, .nonNull) = kind {
                    return primitive.rawValueCollidesWithNullSentinel
                }
                return false
            }
            let lhsIsNull = isNullLiteral(lhs)
            let rhsIsNull = isNullLiteral(rhs)
            if lhsIsNull != rhsIsNull,
               isNonNullPrimitiveLike(lhsIsNull ? rhs : lhs)
            {
                newBody.append(.constValue(result: result, value: .boolLiteral(op == .notEqual)))
                return
            }
            // `x == null` / `x != null` is `x === null` / `x !== null` on the
            // JVM — a raw slot-vs-sentinel check that never calls
            // `Any.equals`. Routing a reference operand through
            // kk_structural_eq asks the registered equals override about the
            // null sentinel instead, flipping the result for overrides that
            // answer true for null (KUU-3865).
            if lhsIsNull != rhsIsNull,
               isRawNullCheckableOperand(lhsIsNull ? rhs : lhs, arena: arena, types: types, symbols: symbols)
            {
                let callee = interner.intern(op == .equal ? "kk_op_eq" : "kk_op_ne")
                newBody.append(.call(callee: callee, arguments: [lhs, rhs], result: result, canThrow: false))
                return
            }
        }

        // A nullable `Long?`/`ULong?`/`Double?`/`Float?` operand in `==`/`!=`
        // needs a null check that does not guess from the raw bits: those are
        // the only primitives whose full raw (unboxed, never-boxed) value
        // range coincides with the runtime null sentinel (`Long.MIN_VALUE`,
        // `ULong` `2^63`, `-0.0`'s bit pattern), so kk_structural_eq/ne's
        // "raw value equals the sentinel implies null" heuristic cannot tell
        // a genuine null apart from a genuine value that happens to share
        // that bit pattern. kk_nullable_primitive_eq/ne instead determines
        // nullness from each statically-nullable operand's own boxing state
        // (a nullable primitive is null iff it is not a registered boxed
        // handle — see needsBoxingForCopy), which this pass can resolve now
        // from static types but a pure runtime function operating on raw
        // Ints alone cannot recover later. Int?/Boolean?/Char?/UInt?/UByte?/
        // UShort? don't have this ambiguity (their raw range never reaches
        // the sentinel), so they keep using the cheaper kk_structural_eq/ne
        // below via needsStructuralEquality.
        if op == .equal || op == .notEqual {
            let lhsNullableKind = nullablePrimitiveKind(lhs, arena: arena, types: types, symbols: symbols)
            let rhsNullableKind = nullablePrimitiveKind(rhs, arena: arena, types: types, symbols: symbols)
            let lhsNeedsSentinelSafeCompare = (lhsNullableKind.map(\.rawValueCollidesWithNullSentinel) ?? false)
                || isNullableSentinelCollidingValueClass(lhs, arena: arena, types: types, symbols: symbols)
            let rhsNeedsSentinelSafeCompare = (rhsNullableKind.map(\.rawValueCollidesWithNullSentinel) ?? false)
                || isNullableSentinelCollidingValueClass(rhs, arena: arena, types: types, symbols: symbols)
            if lhsNeedsSentinelSafeCompare || rhsNeedsSentinelSafeCompare {
                let (nullableSide, peerSide) = lhsNeedsSentinelSafeCompare ? (lhs, rhs) : (rhs, lhs)
                // peerIsNullable must mean "the peer's static type admits null
                // at runtime" — not "the peer is a nullable primitive". A
                // `null` literal is `Nothing?`, and the peer can also be
                // `Any?`/a nullable reference/`T?`; all of those hold either
                // the null sentinel or a registered heap handle, so the
                // runtime may check their nullness through the object-pointer
                // registry just like the nullable side. Restricting the flag
                // to nullable primitives would mark a `null` literal
                // "provably non-null" and turn `null == null` into false.
                let peerIsNullable = isNullableOrPlatform(peerSide, arena: arena, types: types, symbols: symbols)
                let intType = types?.make(.primitive(.int, .nonNull))
                // The flag encodes the peer's nature, not just nullability:
                //   0 — provably non-null, non-floating peer: structural/value
                //       compare (runtimeNonNullValuesEqual).
                //   1 — peer may hold null and is not a floating-point
                //       primitive: sentinel-check then structural compare.
                //   2/3 — provably non-null raw Double/Float word.
                //   4/5 — a Double?/Float? slot (sentinel still means null).
                // For 2-5 Kotlin `==`/`!=` is IEEE-754 once nullness is ruled
                // out (`-0.0 == 0.0`, `NaN != NaN`) — not the boxed `equals`
                // bit-pattern compare runtimeNonNullValuesEqual applies.
                let flagValue: Int64 = {
                    if peerIsNullable {
                        switch nullablePrimitiveKind(peerSide, arena: arena, types: types, symbols: symbols) {
                        case .double: return 4
                        case .float: return 5
                        default: return 1
                        }
                    }
                    switch nonNullPrimitiveKind(peerSide, arena: arena, types: types, symbols: symbols) {
                    case .double: return 2
                    case .float: return 3
                    default: return 0
                    }
                }()
                let flagExpr = arena.appendExpr(.intLiteral(flagValue), type: intType)
                newBody.append(.constValue(result: flagExpr, value: .intLiteral(flagValue)))
                let callee = interner.intern(op == .equal ? "kk_nullable_primitive_eq" : "kk_nullable_primitive_ne")
                newBody.append(.call(callee: callee, arguments: [nullableSide, peerSide, flagExpr], result: result, canThrow: false))
                return
            }
        }

        // For == / != where either operand is a reference type (Any, class
        // type, type param, String) or a remaining nullable primitive
        // (`Boolean?`/`Int?`/`Char?`/...), equality must go through
        // Any.equals / structural comparison, never the numeric fast path
        // below -- even when the *other* operand is statically Double/Float
        // (e.g. `anyValue == 3.0`). Computing this before the rank-based
        // widening, and forcing rank to 0 when it applies, keeps the
        // reference-typed operand's raw representation (a boxed pointer, or
        // the null sentinel) from being reinterpreted as numeric bits.
        // Nullable primitives also cannot use kk_op_eq/ne: ABI unbox of a
        // null sentinel maps to 0 and would collapse `null == false`.
        let needsStructuralEquality = (op == .equal || op == .notEqual)
            && (isReferenceType(lhs, arena: arena, types: types, symbols: symbols)
                || isReferenceType(rhs, arena: arena, types: types, symbols: symbols)
                || isNullablePrimitive(lhs, arena: arena, types: types) || isNullablePrimitive(rhs, arena: arena, types: types))

        var effectiveLhs = lhs
        var effectiveRhs = rhs
        if needsStructuralEquality {
            effectiveLhs = boxSentinelProneOperandForReferenceEquality(
                lhs, peer: rhs, arena: arena, interner: interner,
                types: types, symbols: symbols, newBody: &newBody
            )
            effectiveRhs = boxSentinelProneOperandForReferenceEquality(
                rhs, peer: lhs, arena: arena, interner: interner,
                types: types, symbols: symbols, newBody: &newBody
            )
        }

        let usePrimitiveUpperBounds = [.add, .subtract, .multiply, .divide, .modulo,
                                       .equal, .notEqual,
                                       .lessThan, .lessOrEqual, .greaterThan, .greaterOrEqual].contains(op)
        let lhsRank = needsStructuralEquality ? 0 : primitiveRank(
            for: lhs, arena: arena, types: types, symbols: symbols,
            resolveTypeParameterUpperBound: usePrimitiveUpperBounds
        )
        let rhsRank = needsStructuralEquality ? 0 : primitiveRank(
            for: rhs, arena: arena, types: types, symbols: symbols,
            resolveTypeParameterUpperBound: usePrimitiveUpperBounds
        )
        let rank = max(lhsRank, rhsRank)
        let isUnsigned = isUnsignedOperand(lhs, arena: arena, types: types)
            || isUnsignedOperand(rhs, arena: arena, types: types)
        let prefix = switch rank {
        case 2: "d"
        case 1: "f"
        default: ""
        }
        if rank > 0 {
            let convertedType = widenedPrimitiveType(rank: rank, types: types)
            if lhsRank < rank {
                let convCallee = conversionCallee(fromRank: lhsRank, toRank: rank, interner: interner)
                let converted = arena.appendTemporary(type: convertedType)
                emitNonThrowingCall(callee: convCallee, arg: lhs, result: converted, into: &newBody)
                effectiveLhs = converted
            }
            if rhsRank < rank {
                let convCallee = conversionCallee(fromRank: rhsRank, toRank: rank, interner: interner)
                let converted = arena.appendTemporary(type: convertedType)
                emitNonThrowingCall(callee: convCallee, arg: rhs, result: converted, into: &newBody)
                effectiveRhs = converted
            }
        }
        let useUnsignedRank0 = isUnsigned && rank == 0
        let divModCmpPrefix = useUnsignedRank0 ? "u" : prefix
        let divModOp = useUnsignedRank0 ? "rem" : "mod"
        // Erased and List receivers can dispatch to arbitrary Kotlin equals bodies.
        // Leave primitive/reference representation and null-literal guards
        // above intact, but give this dynamic comparison a real error channel.
        let receiverCanThrow = needsStructuralEquality
            && Self.isCheckedEqualityReceiver(lhs, arena: arena, types: types, listEqualitySymbol: listEqualitySymbol)
        if receiverCanThrow {
            let equality = op == .equal ? result : arena.appendTemporary(type: types?.booleanType)
            newBody.append(.call(
                callee: interner.intern("__kk_structural_eq_throwing"),
                arguments: [effectiveLhs, effectiveRhs], result: equality, canThrow: true
            ))
            if op == .notEqual {
                newBody.append(.call(
                    callee: interner.intern("kk_op_not"),
                    arguments: [equality], result: result, canThrow: false
                ))
            }
            return
        }
        let callee: InternedString = switch op {
        case .add: interner.intern("kk_op_\(prefix)add")
        case .subtract: interner.intern("kk_op_\(prefix)sub")
        case .multiply: interner.intern("kk_op_\(prefix)mul")
        case .divide: interner.intern("kk_op_\(divModCmpPrefix)div")
        case .modulo: interner.intern("kk_op_\(divModCmpPrefix)\(divModOp)")
        case .equal: interner.intern(needsStructuralEquality ? "kk_structural_eq" : "kk_op_\(prefix)eq")
        case .notEqual: interner.intern(needsStructuralEquality ? "kk_structural_ne" : "kk_op_\(prefix)ne")
        case .lessThan: interner.intern("kk_op_\(divModCmpPrefix)lt")
        case .lessOrEqual: interner.intern("kk_op_\(divModCmpPrefix)le")
        case .greaterThan: interner.intern("kk_op_\(divModCmpPrefix)gt")
        case .greaterOrEqual: interner.intern("kk_op_\(divModCmpPrefix)ge")
        case .logicalAnd: interner.intern("kk_op_and")
        case .logicalOr: interner.intern("kk_op_or")
        }
        newBody.append(.call(callee: callee, arguments: [effectiveLhs, effectiveRhs], result: result, canThrow: false))
    }

    /// A raw Double/Float/Long/ULong word has no runtime type tag, and its
    /// full value range overlaps the null sentinel's bit pattern (`-0.0`,
    /// `Long.MIN_VALUE`, `ULong` 2^63 are all bit-identical to it). Box it
    /// before comparing against a reference value so structural equality
    /// cannot mistake the raw bits for null (KUU-3784: `(x: Any) == -0.0`
    /// where `x` holds a boxed -0.0) or for an equal boxed value of another
    /// type (nominal `equals` keeps `Int`/`Long`/`Double` distinct).
    private func boxSentinelProneOperandForReferenceEquality(
        _ operand: KIRExprID,
        peer: KIRExprID,
        arena: KIRArena,
        interner: StringInterner,
        types: TypeSystem?,
        symbols: SymbolTable?,
        newBody: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        guard let types,
              isReferenceType(peer, arena: arena, types: types, symbols: symbols),
              let typeID = arena.exprType(operand),
              case let .primitive(primitive, .nonNull) = types.kind(of: typeID),
              primitive.rawValueCollidesWithNullSentinel,
              let boxCallee = BoxingCalleeTable(interner: interner).boxCallee(
                  for: types.kind(of: typeID), requireNonNull: true, preferStaticPrimitive: true
              )
        else {
            return operand
        }

        let boxed = arena.appendTemporary(type: types.nullableAnyType)
        newBody.append(.call(callee: boxCallee, arguments: [operand], result: boxed, canThrow: false))
        return boxed
    }

    private func isNullablePrimitive(_ exprID: KIRExprID, arena: KIRArena, types: TypeSystem?) -> Bool {
        nullablePrimitiveKind(exprID, arena: arena, types: types) != nil
    }

    private func resolvedOperandType(
        _ exprID: KIRExprID,
        arena: KIRArena,
        types: TypeSystem,
        symbols: SymbolTable?
    ) -> TypeID? {
        guard let typeID = arena.exprType(exprID) else { return nil }
        return symbols.flatMap {
            resolvePrimitiveValueUpperBound(of: typeID, types: types, symbols: $0)
        } ?? typeID
    }

    private func nullablePrimitiveKind(
        _ exprID: KIRExprID,
        arena: KIRArena,
        types: TypeSystem?,
        symbols: SymbolTable? = nil
    ) -> PrimitiveType? {
        guard let types,
              let resolvedType = resolvedOperandType(exprID, arena: arena, types: types, symbols: symbols)
        else { return nil }
        if case let .primitive(primitiveType, .nullable) = types.kind(of: resolvedType) {
            return primitiveType
        }
        return nil
    }

    private func isNullableSentinelCollidingValueClass(
        _ exprID: KIRExprID, arena: KIRArena, types: TypeSystem?, symbols: SymbolTable?
    ) -> Bool {
        guard let types, let typeID = arena.exprType(exprID),
              case let .classType(classType) = types.kind(of: typeID),
              classType.nullability != .nonNull,
              symbols?.symbol(classType.classSymbol)?.flags.contains(.valueType) == true,
              case let .primitive(primitive, .nonNull) = resolveValueClassKind(
                  types.kind(of: types.makeNonNullable(typeID)), types: types, symbols: symbols
              )
        else { return false }
        return primitive.rawValueCollidesWithNullSentinel
    }

    private func nonNullPrimitiveKind(
        _ exprID: KIRExprID,
        arena: KIRArena,
        types: TypeSystem?,
        symbols: SymbolTable?
    ) -> PrimitiveType? {
        guard let types,
              let resolvedType = resolvedOperandType(exprID, arena: arena, types: types, symbols: symbols)
        else { return nil }
        if case let .primitive(primitiveType, .nonNull) = types.kind(of: resolvedType) {
            return primitiveType
        }
        return nil
    }

    private func isNullableOrPlatform(
        _ exprID: KIRExprID,
        arena: KIRArena,
        types: TypeSystem?,
        symbols: SymbolTable?
    ) -> Bool {
        guard let types,
              let resolvedType = resolvedOperandType(exprID, arena: arena, types: types, symbols: symbols)
        else { return false }
        return types.nullability(of: resolvedType) != .nonNull
    }

    /// Operand types whose runtime slot is a single word equal to the null
    /// sentinel exactly when the value is null (object/class handles, `Any`,
    /// function references, `T?` boxes). For those, `x == null` reduces to a
    /// raw `kk_op_eq`/`kk_op_ne` compare — Kotlin lowers `== null` to `===`,
    /// which must not invoke a registered `Any.equals` override. String's
    /// flat aggregate, sentinel-colliding unboxed primitives, and value types
    /// resolving to them are excluded and keep the structural path.
    private func isRawNullCheckableOperand(
        _ exprID: KIRExprID,
        arena: KIRArena,
        types: TypeSystem?,
        symbols: SymbolTable?
    ) -> Bool {
        guard let types, let typeID = arena.exprType(exprID) else { return false }
        switch types.kind(of: typeID) {
        case .classType, .any, .functionType:
            if case .stringStruct = resolveValueClassKind(
                types.kind(of: typeID), types: types, symbols: symbols
            ) {
                return false
            }
            return true
        case .typeParam:
            // A `T` bound to a non-null sentinel-colliding primitive carries
            // raw bits (e.g. `T : Long` holding `Long.MIN_VALUE`), which a
            // raw compare would misreport as null.
            if let symbols,
               let upperBound = resolvePrimitiveArithmeticUpperBound(
                   of: typeID, types: types, symbols: symbols
               ),
               case let .primitive(primitive, .nonNull) = types.kind(of: upperBound),
               primitive.rawValueCollidesWithNullSentinel
            {
                return false
            }
            return true
        default:
            return false
        }
    }

    private func isReferenceType(
        _ exprID: KIRExprID,
        arena: KIRArena,
        types: TypeSystem?,
        symbols: SymbolTable?
    ) -> Bool {
        guard let types, let typeID = arena.exprType(exprID) else { return false }
        switch types.kind(of: typeID) {
        case .stringStruct:
            return true
        case .primitive:
            return false
        case .classType, .any, .functionType:
            return true
        case .typeParam:
            if let symbols,
               let upperBound = resolvePrimitiveArithmeticUpperBound(
                   of: typeID, types: types, symbols: symbols
               ),
               case let .primitive(primitive, .nonNull) = types.kind(of: upperBound),
               primitive == .float || primitive == .double
            {
                return false
            }
            // Type parameters have an Any? upper bound by default, so equality on them
            // must use structural equality (e.g. String values in a generic Map function).
            // A non-null floating-point upper bound is an exception: it uses scalar
            // IEEE equality rather than boxed `Double.equals`/`Float.equals`.
            return true
        default:
            return false
        }
    }

    private func isCoroutineContextType(_ exprID: KIRExprID, arena: KIRArena, types: TypeSystem?, interner: StringInterner) -> Bool {
        guard let types, let typeID = arena.exprType(exprID) else { return false }
        switch types.kind(of: typeID) {
        case let .classType(ct):
            guard let sym = types.symbolTable?.symbol(ct.classSymbol) else { return false }
            let coroutinePackages = [
                [interner.intern("kotlin"), interner.intern("coroutines")],
                [interner.intern("kotlinx"), interner.intern("coroutines")],
            ]
            guard coroutinePackages.contains(where: { sym.fqName.starts(with: $0) }) else {
                return false
            }
            let name = interner.resolve(sym.name)
            return name == "CoroutineContext" || name == "CoroutineDispatcher"
                || name == "CoroutineName" || name == "CoroutineExceptionHandler"
        default:
            return false
        }
    }

    private func primitiveRank(
        for exprID: KIRExprID,
        arena: KIRArena,
        types: TypeSystem?,
        symbols: SymbolTable?,
        resolveTypeParameterUpperBound: Bool
    ) -> Int {
        guard let types, let typeID = arena.exprType(exprID) else { return 0 }
        let resolvedTypeID: TypeID
        if resolveTypeParameterUpperBound,
           let symbols,
           let upperBound = resolvePrimitiveArithmeticUpperBound(
               of: typeID, types: types, symbols: symbols
           )
        {
            resolvedTypeID = upperBound
        } else {
            resolvedTypeID = typeID
        }
        switch types.kind(of: resolvedTypeID) {
        case .primitive(.double, _): return 2
        case .primitive(.float, _): return 1
        default: return 0
        }
    }

    private func isUnsignedOperand(_ exprID: KIRExprID, arena: KIRArena, types: TypeSystem?) -> Bool {
        guard let types, let typeID = arena.exprType(exprID) else { return false }
        switch types.kind(of: typeID) {
        case .primitive(.uint, _), .primitive(.ulong, _), .primitive(.ubyte, _), .primitive(.ushort, _):
            return true
        default:
            return false
        }
    }

    /// Used as the KIR type of the conversion call's result -- must not be the
    /// comparison's own Boolean result type, or later ABI lowering misreads the
    /// widened numeric value as a boxed Boolean needing its own unboxing.
    private func widenedPrimitiveType(rank: Int, types: TypeSystem?) -> TypeID? {
        guard let types, rank == 1 || rank == 2 else { return nil }
        return types.make(.primitive(rank == 2 ? .double : .float, .nonNull))
    }

    private func conversionCallee(fromRank: Int, toRank: Int, interner: StringInterner) -> InternedString {
        if toRank == 1 {
            return interner.intern("kk_int_to_float_bits")
        }
        if fromRank == 1 {
            return interner.intern("__kk_float_to_double_bits")
        }
        return interner.intern("kk_int_to_double_bits")
    }

}
