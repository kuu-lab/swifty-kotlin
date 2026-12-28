/// KUU-1211: `v.compareTo(other)` on a `Comparable<Char>` local that the
/// escape analysis (`ComparableCharEscapeAnalyzer`) proved can stay unboxed
/// under kotlinc's boxing elimination. The generic `Comparable.compareTo`
/// dispatch goes through `__kk_comparable_compareTo`, which mirrors
/// `java.lang.Character.compareTo` and returns the raw code-unit difference
/// (e.g. 'z'-'a' = 25) — correct for a value that escaped into an object
/// position. For a non-escaping local JVM emits `Intrinsics.compare` on the
/// primitive instead, normalizing to -1/0/1; routing the call to
/// `kk_char_compareTo` reproduces that without changing how the local is
/// stored (the runtime helper unboxes either representation).
extension CallLowerer {
    private typealias CompareToPlanner = LeanComparableCharCompareToPlanner

    private func comparableCharReceiverFacts(
        _ exprID: ExprID,
        ast: ASTModule,
        sema: SemaModule
    ) -> (shape: CompareToPlanner.ReceiverShape, nonEscaping: Bool) {
        var current = exprID
        var shape: CompareToPlanner.ReceiverShape = .other
        if case let .nullAssert(inner, _) = ast.arena.expr(current) {
            current = inner
            if case .nameRef = ast.arena.expr(current) {
                shape = .nullAssertedName
            }
        } else if case .nameRef = ast.arena.expr(current) {
            shape = .directName
        }
        guard shape != .other,
              case .nameRef = ast.arena.expr(current),
              let symbol = sema.bindings.identifierSymbols[current]
        else {
            return (shape, false)
        }
        return (shape, sema.bindings.nonEscapingComparableCharLocals.contains(symbol))
    }

    private func comparableCharCompareToDecision(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        safeCall: Bool,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> CompareToPlanner.Decision {
        let receiverFacts = comparableCharReceiverFacts(receiverExpr, ast: ast, sema: sema)
        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        let chosenCallee = sema.bindings.callBindings[exprID]?.chosenCallee
        let isKnownComparableCallee = chosenCallee.flatMap {
            sema.symbols.externalLinkName(for: $0)
        } == "__kk_comparable_compareTo"
        return CompareToPlanner.authoritativeDecision(
            CompareToPlanner.Input(
                singleArgument: args.count == 1,
                compareToName: calleeName == KnownCompilerNames(interner: interner).compareTo,
                knownComparableCallee: isKnownComparableCallee,
                receiverShape: receiverFacts.shape,
                receiverNonEscaping: receiverFacts.nonEscaping,
                safeCall: safeCall,
                receiverNullable: receiverType != nonNullReceiverType
            )
        )
    }

    func tryLowerComparableCharCompareTo(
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
        let decision = comparableCharCompareToDecision(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            safeCall: false,
            ast: ast,
            sema: sema,
            interner: interner
        )
        guard decision.route == .directPrimitiveCompare else {
            return nil
        }
        let rawReceiverID = precomputedReceiver ?? driver.lowerExpr(
            receiverExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        let lhsID: KIRExprID
        // The direct compare consumes the receiver after evaluating the
        // argument; preserve its old handle if the argument reassigns it.
        if precomputedReceiver == nil,
           !sema.symbols.isRecordingOverloadReads,
           needsEvaluationOrderFreeze(receiverExpr, ast: ast, sema: sema),
           expressionMayMutateState(args[0].expr, ast: ast),
           let symbol = sema.bindings.identifierSymbol(for: receiverExpr),
           driver.ctx.localValue(for: symbol) == rawReceiverID,
           let receiverType = sema.bindings.exprTypes[receiverExpr],
           driver.ctx.localDeclaredType(for: symbol) == receiverType,
           arena.exprType(rawReceiverID) == receiverType,
           case let .classType(nominal) = sema.types.kind(of: receiverType),
           nominal.classSymbol == sema.types.comparableInterfaceSymbol,
           nominal.nullability == .nonNull,
           driver.ctx.callableValueInfo(for: rawReceiverID) == nil,
           arena.callableValueInfo(for: rawReceiverID) == nil,
           arena.platformNullAssertMessages[rawReceiverID] == nil,
           !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(rawReceiverID)
        {
            lhsID = freezeEvaluationOrderOperand(rawReceiverID, arena: arena, instructions: &instructions)
        } else {
            lhsID = rawReceiverID
        }
        let rhsID = driver.lowerExpr(
            args[0].expr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        let resultType = sema.types.makeNonNullable(sema.bindings.exprTypes[exprID] ?? sema.types.intType)
        let result = arena.appendTemporary(type: resultType)
        instructions.append(.call(callee: interner.intern("kk_char_compareTo"), arguments: [lhsID, rhsID], result: result, canThrow: false))
        return result
    }

    func tryLowerComparableCharCompareToSafeCall(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        loweredReceiverID: KIRExprID,
        allowReceiverSnapshot: Bool,
        boundType: TypeID?,
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID? {
        let ast = shared.ast
        let sema = shared.sema
        let arena = shared.arena
        let interner = shared.interner
        let decision = comparableCharCompareToDecision(
            exprID,
            receiverExpr: receiverExpr,
            calleeName: calleeName,
            args: args,
            safeCall: true,
            ast: ast,
            sema: sema,
            interner: interner
        )
        guard decision.route == .nullMergedPrimitiveCompare,
              decision.usesNullableResult,
              decision.defersArgumentEvaluation
        else {
            return nil
        }
        let nonNullLabel = driver.ctx.makeLoopLabel()
        let endLabel = driver.ctx.makeLoopLabel()
        let callResultType = sema.types.makeNonNullable(boundType ?? sema.types.intType)
        let nullableResultType = decision.usesNullableResult
            ? sema.types.makeNullable(callResultType)
            : callResultType
        let nullableResult = arena.appendTemporary(type: nullableResultType)
        instructions.append(.jumpIfNotNull(value: loweredReceiverID, target: nonNullLabel))
        let nullValue = arena.appendExpr(.unit, type: nullableResultType)
        instructions.append(.constValue(result: nullValue, value: .null))
        instructions.append(.copy(from: nullValue, to: nullableResult))
        instructions.append(.jump(endLabel))
        instructions.append(.label(nonNullLabel))
        var receiverArgument = loweredReceiverID
        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        if decision.unwrapsReceiver {
            receiverArgument = arena.appendTemporary(type: nonNullReceiverType)
            instructions.append(.copy(from: loweredReceiverID, to: receiverArgument))
        } else if allowReceiverSnapshot,
                  args[0].label == nil, !args[0].isSpread,
                  !sema.symbols.isRecordingOverloadReads,
                  needsEvaluationOrderFreeze(receiverExpr, ast: ast, sema: sema),
                  expressionMayMutateState(args[0].expr, ast: ast),
                  let symbol = sema.bindings.identifierSymbol(for: receiverExpr),
                  driver.ctx.localValue(for: symbol) == loweredReceiverID,
                  driver.ctx.localDeclaredType(for: symbol) == receiverType,
                  arena.exprType(loweredReceiverID) == receiverType,
                  case let .classType(nominal) = sema.types.kind(of: receiverType),
                  nominal.classSymbol == sema.types.comparableInterfaceSymbol,
                  nominal.nullability == .nonNull,
                  driver.ctx.callableValueInfo(for: loweredReceiverID) == nil,
                  arena.callableValueInfo(for: loweredReceiverID) == nil,
                  arena.platformNullAssertMessages[loweredReceiverID] == nil,
                  !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(loweredReceiverID)
        {
            // A redundant safe call on a nonnull receiver does not unwrap
            // it, but an argument can still overwrite its local storage.
            receiverArgument = arena.appendTemporary(type: receiverType)
            instructions.append(.copy(from: loweredReceiverID, to: receiverArgument))
        }
        let argumentID = driver.lowerExpr(args[0].expr, shared: shared, emit: &instructions)
        let nonNullResult = arena.appendTemporary(type: callResultType)
        instructions.append(.call(
            callee: interner.intern("kk_char_compareTo"),
            arguments: [receiverArgument, argumentID],
            result: nonNullResult,
            canThrow: false
        ))
        instructions.append(.copy(from: nonNullResult, to: nullableResult))
        instructions.append(.label(endLabel))
        return nullableResult
    }
}
