
extension CallLowerer {
    func lowerComparisonSpecialCallExpr(
        _ exprID: ExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        let callBinding = sema.bindings.callBindings[exprID]
        guard let callBinding,
              callBinding.chosenCallee != .invalid,
              let chosenSymbol = sema.symbols.symbol(callBinding.chosenCallee)
        else {
            return nil
        }
        let chosenCallee = callBinding.chosenCallee

        let knownNames = KnownCompilerNames(interner: interner)
        let isStdlibComparisonsFn = chosenSymbol.fqName.count >= 3
            && chosenSymbol.fqName[0] == knownNames.kotlin
            && chosenSymbol.fqName[1] == knownNames.comparisons
        let chosenCalleeName = interner.resolve(chosenSymbol.name)
        let isStdlibMaxOfCall = isStdlibComparisonsFn && chosenCalleeName == "maxOf"
        let isStdlibMinOfCall = isStdlibComparisonsFn && chosenCalleeName == "minOf"

        guard let specialKind = sema.bindings.stdlibSpecialCallKind(for: exprID) else {
            if isStdlibMaxOfCall || isStdlibMinOfCall {
                return lowerRemainingComparisonCallExpr(
                    exprID,
                    args: args,
                    callBinding: callBinding,
                    chosenCallee: chosenCallee,
                    isMin: isStdlibMinOfCall,
                    ast: ast,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers,
                    instructions: &instructions
                )
            }
            return nil
        }

        guard let plan = LeanStdlibComparisonPlanner.fixed(specialKind, arity: args.count) else {
            return nil
        }

        let boolType = sema.types.booleanType
        let resultType = sema.bindings.exprType(for: exprID)
            ?? sema.bindings.exprType(for: args[0].expr)
            ?? sema.types.intType

        return lowerFixedComparison(
            args: args,
            comparisonOp: plan.predicate,
            floatingPointRuntimeCallee: plan.floatingPointCallee,
            boolType: boolType,
            resultType: resultType,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }

    private func lowerRemainingComparisonCallExpr(
        _ exprID: ExprID,
        args: [CallArgument],
        callBinding: CallBinding,
        chosenCallee: SymbolID,
        isMin: Bool,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard let signature = sema.symbols.functionSignature(for: chosenCallee),
              let plan = LeanStdlibComparisonPlanner.signature(
                  isMin: isMin,
                  arity: args.count,
                  firstParameter: signature.parameterTypes.first.map { sema.types.kind(of: $0) },
                  allNumeric: signature.parameterTypes.allSatisfy { isPrimitiveComparisonType($0, sema: sema) },
                  hasComparator: signature.parameterTypes.contains { isComparatorType($0, sema: sema, interner: interner) },
                  hasComparableBound: signature.typeParameterUpperBoundsList.contains { upperBounds in
                      upperBounds.contains { isComparableUpperBound($0, sema: sema) }
                  },
                  hasTypeParameters: !signature.typeParameterSymbols.isEmpty,
                  isVararg: signature.valueParameterIsVararg.contains(true)
              )
        else {
            return nil
        }

        let resultType = sema.bindings.exprType(for: exprID)
            ?? sema.bindings.exprType(for: args[0].expr)
            ?? sema.types.anyType
        let boolType = sema.types.booleanType
        let intType = sema.types.intType

        let freezesVarargOperands: Bool = switch plan.strategy {
        case .primitive, .floatingPoint:
            args.count > 3
                && signature.valueParameterIsVararg == [false, true]
                && args.allSatisfy { !$0.isSpread && $0.label == nil }
        default:
            false
        }
        let loweredArgIDs = args.enumerated().map { argumentIndex, argument in
            let raw = driver.lowerExpr(
                argument.expr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            // The primitive vararg plan consumes operands after evaluating
            // every argument, so a later mutation must not alter an earlier value.
            guard freezesVarargOperands,
                  argumentIndex + 1 < args.count,
                  !sema.symbols.isRecordingOverloadReads,
                  needsEvaluationOrderFreeze(argument.expr, ast: ast, sema: sema),
                  anyExpressionMayMutateState(args.dropFirst(argumentIndex + 1).lazy.map(\.expr), ast: ast),
                  let parameterIndex = callBinding.parameterMapping[argumentIndex],
                  signature.parameterTypes.indices.contains(parameterIndex),
                  let argumentType = sema.bindings.exprTypes[argument.expr],
                  signature.parameterTypes[parameterIndex] == argumentType,
                  arena.exprType(raw) == argumentType,
                  case .primitive(_, .nonNull) = sema.types.kind(of: argumentType),
                  driver.ctx.callableValueInfo(for: raw) == nil,
                  arena.callableValueInfo(for: raw) == nil,
                  arena.platformNullAssertMessages[raw] == nil,
                  !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(raw)
            else { return raw }
            return freezeEvaluationOrderOperand(raw, arena: arena, instructions: &instructions)
        }

        var comparisonArgIndices = Array(args.indices)
        let zeroExpr = arena.appendExpr(.intLiteral(0), type: intType)
        instructions.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
        let falseExpr = arena.appendExpr(.boolLiteral(false), type: boolType)
        instructions.append(.constValue(result: falseExpr, value: .boolLiteral(false)))

        enum ComparisonStrategy {
            case primitive
            case floatingPoint(runtimeCallee: InternedString)
            case genericComparable
            case comparator(comparatorArgIndex: Int)
        }

        let comparisonStrategy: ComparisonStrategy
        switch plan.strategy {
        case .primitive:
            comparisonStrategy = .primitive
        case let .floatingPoint(runtimeCallee):
            comparisonStrategy = .floatingPoint(runtimeCallee: interner.intern(runtimeCallee))
        case .comparable:
            comparisonStrategy = .genericComparable
        case .comparator:
            guard let comparatorParamIndex = signature.parameterTypes.indices.last else {
                return nil
            }
            let comparatorArgIndex = callBinding.parameterMapping.first(where: { $0.value == comparatorParamIndex })?.key
                ?? (args.count - 1)
            guard comparatorArgIndex >= 0, comparatorArgIndex < loweredArgIDs.count else {
                return nil
            }
            comparisonArgIndices = args.indices.filter { $0 != comparatorArgIndex }
            comparisonStrategy = .comparator(comparatorArgIndex: comparatorArgIndex)
        }

        guard !comparisonArgIndices.isEmpty else {
            return nil
        }

        if plan.foldFromRight {
            // The three-value maxOf overload compares the second and third values first.
            let parameterMapping = callBinding.parameterMapping
            comparisonArgIndices.sort { (parameterMapping[$0] ?? $0) > (parameterMapping[$1] ?? $1) }
        }

        var currentExpr = loweredArgIDs[comparisonArgIndices[0]]
        guard comparisonArgIndices.count > 1 else {
            return currentExpr
        }

        for argIndex in comparisonArgIndices.dropFirst() {
            let candidateExpr = loweredArgIDs[argIndex]
            let comparisonOperands: (lhs: KIRExprID, rhs: KIRExprID)
            switch comparisonStrategy {
            case let .floatingPoint(runtimeCallee):
                let newCurrent = arena.appendTemporary(type: resultType)
                instructions.append(.call(callee: runtimeCallee, arguments: [candidateExpr, currentExpr], result: newCurrent, canThrow: false))
                currentExpr = newCurrent
                continue
            case .primitive:
                comparisonOperands = (candidateExpr, currentExpr)
            case .genericComparable:
                let compareResultExpr = arena.appendTemporary(type: intType
                )
                instructions.append(.call(
                    callee: interner.intern("kk_compare_any"),
                    arguments: plan.foldFromRight ? [candidateExpr, currentExpr] : [currentExpr, candidateExpr],
                    result: compareResultExpr,
                    canThrow: false
                ))
                comparisonOperands = (compareResultExpr, zeroExpr)
            case let .comparator(comparatorArgIndex):
                let candidateType = sema.bindings.exprType(for: args[argIndex].expr) ?? resultType
                let currentType = arena.exprType(currentExpr) ?? resultType
                let boxedCandidate = boxValueForAnySlot(
                    candidateExpr,
                    sourceType: candidateType,
                    types: sema.types,
                    symbols: sema.symbols,
                    interner: interner,
                    arena: arena,
                    resultType: sema.types.anyType,
                    sema: sema,
                    cache: driver.ctx.nominalDispatchCache,
                    into: &instructions
                )
                let boxedCurrent = boxValueForAnySlot(
                    currentExpr,
                    sourceType: currentType,
                    types: sema.types,
                    symbols: sema.symbols,
                    interner: interner,
                    arena: arena,
                    resultType: sema.types.anyType,
                    sema: sema,
                    cache: driver.ctx.nominalDispatchCache,
                    into: &instructions
                )
                let compareResultExpr = arena.appendTemporary(type: intType
                )
                instructions.append(.call(
                    callee: interner.intern("__kk_compare_with_comparator"),
                    arguments: plan.foldFromRight
                        ? [loweredArgIDs[comparatorArgIndex], boxedCandidate, boxedCurrent]
                        : [loweredArgIDs[comparatorArgIndex], boxedCurrent, boxedCandidate],
                    result: compareResultExpr,
                    canThrow: true
                ))
                comparisonOperands = (compareResultExpr, zeroExpr)
            }
            let conditionExpr = arena.appendTemporary(type: boolType)
            instructions.append(.binary(
                op: plan.predicate,
                lhs: comparisonOperands.lhs,
                rhs: comparisonOperands.rhs,
                result: conditionExpr
            ))
            currentExpr = selectComparisonCandidate(
                lhs: plan.foldFromRight ? currentExpr : candidateExpr,
                rhs: plan.foldFromRight ? candidateExpr : currentExpr,
                conditionExpr: conditionExpr, falseExpr: falseExpr,
                resultType: resultType, arena: arena, instructions: &instructions
            )
        }
        return currentExpr
    }

    private func isComparableUpperBound(
        _ type: TypeID,
        sema: SemaModule
    ) -> Bool {
        guard let comparableSymbol = sema.types.comparableInterfaceSymbol else {
            return false
        }
        switch sema.types.kind(of: type) {
        case let .classType(classType):
            return classType.classSymbol == comparableSymbol
        default:
            return false
        }
    }

    private func isComparatorType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let (_, symbol) = resolveClassTypeSymbol(type, sema: sema) else {
            return false
        }
        return symbol.name == KnownCompilerNames(interner: interner).comparator
    }

    private func isPrimitiveComparisonType(
        _ type: TypeID,
        sema: SemaModule
    ) -> Bool {
        switch sema.types.kind(of: type) {
        case .primitive(.byte, .nonNull),
             .primitive(.short, .nonNull),
             .primitive(.int, .nonNull),
             .primitive(.long, .nonNull),
             .primitive(.float, .nonNull),
             .primitive(.double, .nonNull),
             .primitive(.ubyte, .nonNull),
             .primitive(.ushort, .nonNull),
             .primitive(.uint, .nonNull),
             .primitive(.ulong, .nonNull):
            return true
        default:
            return false
        }
    }

    private func selectComparisonCandidate(
        lhs: KIRExprID,
        rhs: KIRExprID,
        conditionExpr: KIRExprID,
        falseExpr: KIRExprID,
        resultType: TypeID,
        arena: KIRArena,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let useRightLabel = driver.ctx.makeLoopLabel()
        let endLabel = driver.ctx.makeLoopLabel()
        let resultExpr = arena.appendTemporary(type: resultType)

        instructions.append(.jumpIfEqual(lhs: conditionExpr, rhs: falseExpr, target: useRightLabel))
        instructions.append(.copy(from: lhs, to: resultExpr))
        instructions.append(.jump(endLabel))
        instructions.append(.label(useRightLabel))
        instructions.append(.copy(from: rhs, to: resultExpr))
        instructions.append(.label(endLabel))
        return resultExpr
    }

    private func lowerFixedComparison(
        args: [CallArgument],
        comparisonOp: KIRBinaryOp,
        floatingPointRuntimeCallee: String?,
        boolType: TypeID,
        resultType: TypeID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        func lowerOperand(_ index: Int, into instructions: inout [KIRInstruction]) -> KIRExprID {
            let operand = args[index].expr
            let raw = driver.lowerExpr(
                operand,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            // The fixed comparison evaluates all operands before selecting a
            // value. Preserve an earlier mutable primitive local across later
            // argument effects, just as ordinary call argument lowering does.
            guard index + 1 < args.count,
                  !sema.symbols.isRecordingOverloadReads,
                  needsEvaluationOrderFreeze(operand, ast: ast, sema: sema),
                  anyExpressionMayMutateState(args.dropFirst(index + 1).lazy.map(\.expr), ast: ast),
                  let argumentType = sema.bindings.exprTypes[operand],
                  arena.exprType(raw) == argumentType,
                  case .primitive(_, .nonNull) = sema.types.kind(of: argumentType),
                  driver.ctx.callableValueInfo(for: raw) == nil,
                  arena.callableValueInfo(for: raw) == nil,
                  arena.platformNullAssertMessages[raw] == nil,
                  !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(raw)
            else { return raw }
            return freezeEvaluationOrderOperand(raw, arena: arena, instructions: &instructions)
        }

        let lhsExpr = lowerOperand(0, into: &instructions)
        let rhsExpr = lowerOperand(1, into: &instructions)

        let thirdExpr: KIRExprID?
        if args.count == 2 {
            thirdExpr = nil
        } else {
            thirdExpr = lowerOperand(2, into: &instructions)
        }

        if let floatingPointRuntimeCallee {
            if let thirdExpr {
                let calleeID = interner.intern(floatingPointRuntimeCallee)
                let tmp = arena.appendTemporary(type: resultType)
                instructions.append(.call(callee: calleeID, arguments: [lhsExpr, rhsExpr], result: tmp, canThrow: false))
                let result = arena.appendTemporary(type: resultType)
                instructions.append(.call(callee: calleeID, arguments: [tmp, thirdExpr], result: result, canThrow: false))
                return result
            }

            let result = arena.appendTemporary(type: resultType)
            instructions.append(.call(
                callee: interner.intern(floatingPointRuntimeCallee),
                arguments: [lhsExpr, rhsExpr],
                result: result,
                canThrow: false
            ))
            return result
        }

        let falseExpr = arena.appendExpr(.boolLiteral(false), type: boolType)
        instructions.append(.constValue(result: falseExpr, value: .boolLiteral(false)))

        let conditionExpr = arena.appendTemporary(type: boolType)
        instructions.append(.binary(
            op: comparisonOp,
            lhs: lhsExpr,
            rhs: rhsExpr,
            result: conditionExpr
        ))

        let selected = selectComparisonCandidate(
            lhs: lhsExpr, rhs: rhsExpr, conditionExpr: conditionExpr, falseExpr: falseExpr,
            resultType: resultType, arena: arena, instructions: &instructions
        )
        guard let thirdExpr else { return selected }

        let secondCondition = arena.appendTemporary(type: boolType)
        instructions.append(.binary(op: comparisonOp, lhs: selected, rhs: thirdExpr, result: secondCondition))
        return selectComparisonCandidate(
            lhs: selected, rhs: thirdExpr, conditionExpr: secondCondition, falseExpr: falseExpr,
            resultType: resultType, arena: arena, instructions: &instructions
        )
    }
}
