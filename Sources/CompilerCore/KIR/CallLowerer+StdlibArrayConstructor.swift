
extension CallLowerer {
    func lowerEmptyArrayCallExpr(
        chosenCallee: SymbolID?,
        boundType: TypeID?,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        let emptyArrayFQName = [interner.intern("kotlin"), interner.intern("emptyArray")]
        guard let chosenCallee,
              let symbol = sema.symbols.symbol(chosenCallee),
              symbol.kind == .function,
              symbol.fqName == emptyArrayFQName,
              sema.symbols.externalLinkName(for: chosenCallee) == "kk_empty_array",
              let arrayType = boundType,
              referenceArrayElementType(arrayType, sema: sema, interner: interner) != nil
        else {
            return nil
        }

        // kk_empty_array returns a fresh box today, but it carries no element
        // descriptor. Allocate at the typed call site so erased and reified
        // Array components can be attached before reflective callBy checks it.
        let zero = arena.appendExpr(.intLiteral(0), type: sema.types.intType)
        instructions.append(.constValue(result: zero, value: .intLiteral(0)))
        let array = arena.appendTemporary(type: arrayType)
        instructions.append(.call(callee: interner.intern("kk_array_new"), arguments: [zero], result: array, canThrow: false))
        return appendRuntimeArrayComponentTag(
            array,
            arrayType: arrayType,
            context: driver.ctx,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }

    func lowerArrayConstructorCallExpr(
        _ exprID: ExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard let plan = arrayConstructorCallPlan(exprID, args: args, ast: ast, sema: sema, interner: interner) else {
            return nil
        }
        let sizeIndex = Int(plan.sizeIndex)
        let initializerIndex = plan.hasInitializer ? Int(plan.initializerIndex) : nil
        let deferredInitializerIndex = plan.deferInitializer ? initializerIndex : nil

        let intType = sema.types.intType
        let boolType = sema.types.booleanType
        let anyType = sema.types.anyType
        let arrayNewCallee = interner.intern("kk_array_new_checked")
        let arrayTypeID = [
            sema.bindings.exprTypes[exprID],
            sema.bindings.callBinding(for: exprID)
                .flatMap { $0.chosenCallee }
                .flatMap { sema.symbols.functionSignature(for: $0)?.returnType },
        ].compactMap { runtimeArrayNominalTypeID($0, sema: sema, interner: interner) }.first

        var evaluated: [Int: KIRExprID] = [:]
        for (index, argument) in args.enumerated() {
            if index == deferredInitializerIndex { continue }
            let raw = driver.lowerExpr(argument.expr, ast: ast, sema: sema, arena: arena, interner: interner, propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions)
            // The selected nondeferred initializer can reassign the local
            // size before allocation and subsequent loop-bound reads.
            if index == sizeIndex,
               !plan.deferInitializer,
               let initializerIndex,
               index < initializerIndex,
               args.indices.contains(initializerIndex),
               !sema.symbols.isRecordingOverloadReads,
               needsEvaluationOrderFreeze(argument.expr, ast: ast, sema: sema),
               expressionMayMutateState(args[initializerIndex].expr, ast: ast),
               sema.bindings.exprTypes[argument.expr] == intType,
               arena.exprType(raw) == intType,
               driver.ctx.callableValueInfo(for: raw) == nil,
               arena.callableValueInfo(for: raw) == nil,
               arena.platformNullAssertMessages[raw] == nil,
               !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(raw)
            {
                evaluated[index] = freezeEvaluationOrderOperand(raw, arena: arena, instructions: &instructions)
            } else {
                evaluated[index] = raw
            }
        }
        guard let sizeExpr = evaluated[sizeIndex] else { return nil }

        var arrayExpr = arena.appendTemporary(type: anyType)
        instructions.append(.call(callee: arrayNewCallee, arguments: [sizeExpr], result: arrayExpr, canThrow: true))
        if let arrayTypeID {
            let typeIDExpr = arena.appendExpr(.intLiteral(arrayTypeID), type: intType)
            instructions.append(.constValue(result: typeIDExpr, value: .intLiteral(arrayTypeID)))
            let taggedArrayExpr = arena.appendTemporary(type: anyType)
            instructions.append(.call(
                callee: interner.intern("kk_array_tag_type"),
                arguments: [arrayExpr, typeIDExpr],
                result: taggedArrayExpr,
                canThrow: false
            ))
            arrayExpr = taggedArrayExpr
        }
        arrayExpr = appendRuntimeArrayComponentTag(
            arrayExpr, arrayType: sema.bindings.exprTypes[exprID], context: driver.ctx, sema: sema,
            arena: arena, interner: interner, instructions: &instructions
        )

        guard let initializerIndex else {
            return arrayExpr
        }

        let arraySetCallee = interner.intern("kk_array_set")
        let lessThanCallee = interner.intern("kk_op_lt")
        let addCallee = interner.intern("kk_op_add")
        let unboxIntCallee = ABILoweringPass.primitiveUnboxingCallee(for: .int, interner: interner)

        let indexExpr = arena.appendTemporary(type: intType)
        let oneExpr = arena.appendExpr(.intLiteral(1), type: intType)
        let falseExpr = arena.appendExpr(.boolLiteral(false), type: boolType)
        instructions.append(.constValue(result: indexExpr, value: .intLiteral(0)))
        instructions.append(.constValue(result: oneExpr, value: .intLiteral(1)))
        instructions.append(.constValue(result: falseExpr, value: .boolLiteral(false)))

        let conditionLabel = driver.ctx.makeLoopLabel()
        let exitLabel = driver.ctx.makeLoopLabel()
        instructions.append(.label(conditionLabel))

        let conditionExpr = arena.appendTemporary(type: boolType)
        instructions.append(.call(callee: lessThanCallee, arguments: [indexExpr, sizeExpr], result: conditionExpr, canThrow: true))
        instructions.append(.jumpIfEqual(lhs: conditionExpr, rhs: falseExpr, target: exitLabel))

        var lambdaResultExpr: KIRExprID?
        var deferredResultHasDeclaredOrdinalABI = false
        if plan.deferInitializer {
            guard case let .lambdaLiteral(_, bodyExpr, _, _) = ast.arena.expr(args[initializerIndex].expr) else {
                preconditionFailure("Lean deferred an array initializer that is not a lambda literal")
            }
            let lambdaParamSymbol = driver.lambdaLowerer.syntheticLambdaParamSymbol(
                lambdaExprID: args[initializerIndex].expr,
                paramIndex: 0
            )
            let previousLocalValue = driver.ctx.localValue(for: lambdaParamSymbol)
            driver.ctx.setLocalValue(indexExpr, for: lambdaParamSymbol)
            let bodyStart = instructions.count
            let bodyResult = driver.lowerExpr(
                bodyExpr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            lambdaResultExpr = bodyResult
            // A nominal expression alone is not a raw ordinal: casts and
            // already-erased flows can preserve a boxed handle.
            if let resultType = arena.exprType(bodyResult),
               case let .classType(nominal) = sema.types.kind(of: resultType),
               nominal.nullability == .nonNull,
               sema.symbols.symbol(nominal.classSymbol)?.kind == .enumClass,
               let last = instructions[bodyStart...].last,
               case let .call(target?, _, _, result?, _, _, _, _) = last,
               result == bodyResult,
               sema.symbols.isSourceBackedSymbol(target),
               sema.symbols.externalLinkNameIfKnown(for: target) == nil,
               sema.symbols.functionSignature(for: target)?.returnType == resultType
            {
                deferredResultHasDeclaredOrdinalABI = true
            }
            if let previousLocalValue {
                driver.ctx.setLocalValue(previousLocalValue, for: lambdaParamSymbol)
            } else {
                driver.ctx.clearLocalValue(for: lambdaParamSymbol)
            }
        } else {
            guard let actionExpr = evaluated[initializerIndex] else { return nil }
            lambdaResultExpr = emitIndexedFunctionValueCall(
                actionExpr, index: indexExpr, indexType: intType, resultType: anyType,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
        }

        if let lambdaResult = lambdaResultExpr {
            let storedValue: KIRExprID
            if deferredResultHasDeclaredOrdinalABI,
               let component = referenceArrayElementType(
                   sema.bindings.exprTypes[exprID], sema: sema, interner: interner
               ),
               case .any = sema.types.kind(of: component),
               let resultType = arena.exprType(lambdaResult),
               case let .classType(enumType) = sema.types.kind(of: resultType),
               enumType.nullability == .nonNull,
               let enumSymbol = sema.symbols.symbol(enumType.classSymbol),
               enumSymbol.kind == .enumClass,
               enumBoxingHasOrdinalNameHelper(enumSymbol, symbols: sema.symbols, interner: interner)
            {
                // A deferred expression is lowered at its concrete type.
                // Array<Any?> stores an erased object, not that enum's
                // ordinal. Opaque callback results use their own invoke ABI.
                storedValue = boxValueForAnySlot(
                    lambdaResult, sourceType: resultType, types: sema.types,
                    symbols: sema.symbols, interner: interner, arena: arena,
                    sema: sema, into: &instructions
                )
            } else {
                storedValue = UnsignedElementStore.convert(
                    lambdaResult, arrayType: sema.bindings.exprTypes[exprID],
                    sema: sema, arena: arena, interner: interner, instructions: &instructions
                )
            }
            let setResult = arena.appendTemporary(type: anyType)
            instructions.append(.call(callee: arraySetCallee, arguments: [arrayExpr, indexExpr, storedValue], result: setResult, canThrow: false))
        }

        let nextIndexBoxedExpr = arena.appendTemporary(type: intType)
        instructions.append(.call(callee: addCallee, arguments: [indexExpr, oneExpr], result: nextIndexBoxedExpr, canThrow: true))
        let nextIndexExpr = emitNonThrowingCall(
            callee: unboxIntCallee,
            arg: nextIndexBoxedExpr,
            resultType: intType,
            arena: arena,
            into: &instructions
        )
        instructions.append(.copy(from: nextIndexExpr, to: indexExpr))
        instructions.append(.jump(conditionLabel))
        instructions.append(.label(exitLabel))

        return arrayExpr
    }

    private func arrayConstructorCallPlan(
        _ exprID: ExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> ArrayConstructorCallPlanResult? {
        let specialKind = sema.bindings.stdlibSpecialCallKind(for: exprID)
        let chosenCallee = args.count == 2 && specialKind == nil
            ? sema.bindings.callBinding(for: exprID)?.chosenCallee
            : nil
        guard specialKind == .arrayConstructor || chosenCallee != nil else { return nil }
        let symbol = chosenCallee.flatMap { sema.symbols.symbol($0) }
        let signature = chosenCallee.flatMap { sema.symbols.functionSignature(for: $0) }
        let isTopLevelKotlin = symbol.map {
            $0.fqName.count == 2 && $0.fqName.first == interner.intern("kotlin")
        } ?? false
        let hasArrayName = isTopLevelKotlin && (symbol.map {
            KnownCompilerNames(interner: interner).isArrayLikeName($0.name)
        } ?? false)
        let size = interner.intern("size")
        let initializer = interner.intern("init")

        func argumentFacts(at index: Int) -> (label: UInt8, isLambdaLiteral: Bool) {
            guard args.indices.contains(index) else { return (0, false) }
            let argument = args[index]
            let label: UInt8 = switch argument.label {
            case size: 1
            case initializer: 2
            default: 0
            }
            if case .lambdaLiteral = ast.arena.expr(argument.expr) {
                return (label, true)
            }
            return (label, false)
        }

        let first = argumentFacts(at: 0)
        let second = argumentFacts(at: 1)
        let input = ArrayConstructorCallPlanInput(
            arity: UInt64(args.count),
            isBuiltin: specialKind == .arrayConstructor,
            hasSpecialCallKind: specialKind != nil,
            isFunction: symbol?.kind == .function,
            isSourceBacked: chosenCallee.map { sema.symbols.isSourceBackedSymbol($0) } ?? false,
            isTopLevelKotlin: isTopLevelKotlin,
            hasReceiver: signature?.receiverType != nil,
            parameterCount: UInt64(signature?.parameterTypes.count ?? 0),
            hasArrayName: hasArrayName,
            returnsArray: hasArrayName && (signature.map {
                ReceiverClassifier(sema: sema, interner: interner).isArrayLikeType($0.returnType)
            } ?? false),
            firstLabel: first.label,
            firstIsLambdaLiteral: first.isLambdaLiteral,
            secondLabel: second.label,
            secondIsLambdaLiteral: second.isLambdaLiteral
        )
        guard let result = LeanParser.runWordBatch([input])?.first else {
            preconditionFailure("Lean array constructor call planning is unavailable")
        }
        return result.selected ? result : nil
    }

    func emitIndexedFunctionValueCall(
        _ actionExpr: KIRExprID,
        index indexExpr: KIRExprID,
        indexType: TypeID,
        resultType: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let actionResult = arena.appendTemporary(type: resultType)
        if let callableInfo = driver.ctx.callableValueInfo(for: actionExpr) {
            // The index lands in the callee's first declared parameter
            // (or receiver, for an extension-function reference): a raw
            // Int for `(Int) -> X` callees, but an erased `Any`-slot box
            // for contravariant ones such as `(Any) -> Int`.
            let needsBoxedIndex: Bool
            if let signature = sema.symbols.functionSignature(for: callableInfo.symbol),
               let firstParam = signature.receiverType ?? signature.parameterTypes.first {
                if case .primitive(.int, _) = sema.types.kind(of: sema.types.makeNonNullable(firstParam)) {
                    needsBoxedIndex = false
                } else {
                    needsBoxedIndex = true
                }
            } else {
                needsBoxedIndex = false
            }
            let indexArg: KIRExprID
            if needsBoxedIndex {
                indexArg = boxValueForAnySlot(
                    indexExpr,
                    sourceType: indexType,
                    types: sema.types,
                    symbols: sema.symbols,
                    interner: interner,
                    arena: arena,
                    requireNonNull: true,
                    sema: sema,
                    into: &instructions
                )
            } else {
                indexArg = indexExpr
            }
            instructions.append(.call(
                symbol: callableInfo.symbol,
                callee: callableInfo.callee,
                arguments: callableInfo.captureArguments + [indexArg],
                result: actionResult,
                canThrow: true
            ))
        } else {
            // A plain function-typed value (parameter, property, ...)
            // carries no KIRCallableValueInfo fast path; dispatch it
            // through the generic runtime invoke so the callback
            // actually runs.
            // kk_function_invoke's argument slot is an erased `Any`
            // value, so the raw Int index must be boxed first — an init
            // whose declared parameter is broader than Int (e.g.
            // `(Any) -> Int`, accepted via parameter contravariance)
            // would otherwise see a bare integer and `is`/member checks
            // on it would misbehave. Mirrors the invoke-operator path.
            let boxedIndex = boxValueForAnySlot(
                indexExpr,
                sourceType: indexType,
                types: sema.types,
                symbols: sema.symbols,
                interner: interner,
                arena: arena,
                requireNonNull: true,
                sema: sema,
                into: &instructions
            )
            instructions.append(.call(
                callee: interner.intern("kk_function_invoke"),
                arguments: [actionExpr, boxedIndex],
                result: actionResult,
                canThrow: true
            ))
        }
        return actionResult
    }
}
