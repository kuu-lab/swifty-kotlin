import RuntimeABI

extension CallLowerer {

    func unboundBootstrapListWindowChunkPlan(
        exprID: ExprID, receiverExpr: ExprID, calleeName: InternedString,
        chosenCallee: SymbolID?, args: [CallArgument], ast: ASTModule,
        sema: SemaModule, interner: StringInterner
    ) -> BootstrapListWindowChunkArguments? {
        guard chosenCallee == nil,
              let shape = BootstrapListWindowChunkArguments.Shape(rawValue: interner.resolve(calleeName)),
              let receiverType = sema.bindings.exprType(for: receiverExpr),
              isConcreteListLikeType(sema.types.makeNonNullable(receiverType), sema: sema, interner: interner),
              let range = ast.arena.exprRange(exprID)
        else { return nil }
        return BootstrapListWindowChunkArguments.resolve(
            shape: shape, args: args, callRange: range, ast: ast, sema: sema, interner: interner
        )
    }

    func unboundBootstrapRangeWindowedPlan(
        exprID: ExprID, receiverExpr: ExprID, calleeName: InternedString,
        chosenCallee: SymbolID?, args: [CallArgument], ast: ASTModule,
        sema: SemaModule, interner: StringInterner
    ) -> BootstrapListWindowChunkArguments? {
        let name = interner.resolve(calleeName)
        guard name == "windowed", chosenCallee == nil,
              let receiverType = sema.bindings.exprType(for: receiverExpr),
              let kind = MemberRuntimeDispatch.rangeReceiverKind(
                  receiverExpr: receiverExpr, receiverType: receiverType, sema: sema, interner: interner
              ),
              requireLeanResult(LeanParser.rangeMemberEligibility(
                  receiver: kind, member: name, arity: args.count
              )).resultFallback,
              let range = ast.arena.exprRange(exprID)
        else { return nil }
        return BootstrapListWindowChunkArguments.resolveScalar(
            args: args, callRange: range, ast: ast, sema: sema, interner: interner
        )
    }

    func lowerLegacyListWindowChunkCall(
        receiverExpr: ExprID,
        calleeNameStr: String,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        chosenCallee: SymbolID?,
        loweredReceiverID: KIRExprID,
        normalizedArgIDs: [KIRExprID],
        parameterMapping: [Int: Int],
        bootstrapWindowChunkPlan: BootstrapListWindowChunkArguments? = nil,
        result: KIRExprID,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        let hasHOFLambdaArg = args.last.map { ast.arena.expr($0.expr)?.isLambdaOrCallableRef ?? false } ?? false
        let knownNames = KnownCompilerNames(interner: interner)

        do {
            let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
            let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
            let isListWindowChunkReceiver = isConcreteListLikeType(nonNullReceiverType, sema: sema, interner: interner)
                || isSetLikeType(nonNullReceiverType, sema: sema, interner: interner)
                || isIterableOrCollectionInterfaceType(nonNullReceiverType, sema: sema, interner: interner)
                || isConcreteArrayLikeType(nonNullReceiverType, sema: sema, interner: interner)

            if isListWindowChunkReceiver {
                // KUU-4108: a same-named user extension selected by overload
                // resolution is not a bundled ListWindowChunk declaration;
                // the runtime bridges below only implement the stdlib
                // signatures.
                if let chosenCallee,
                   let chosenSymbol = sema.symbols.symbol(chosenCallee),
                   !chosenSymbol.flags.contains(.synthetic),
                   chosenSymbol.fqName != knownNames.kotlinCollectionsPackage
                       + [interner.intern(calleeNameStr)]
                {
                    return nil
                }
                // The Kotlin windowed declaration owns validation and callback invocation.
                // Both Kotlin chunked overloads own their validation; the transform
                // wrapper then calls the same runtime bridge.
                if calleeNameStr == "windowed" || calleeNameStr == "chunked",
                   let chosenCallee, sema.symbols.isSourceBackedSymbol(chosenCallee),
                   !sema.symbols.isSyntheticStubSymbol(chosenCallee)
                {
                    return nil
                }

                func appendBridgeCall(
                    _ name: String,
                    _ runtimeArguments: [KIRExprID]
                ) -> KIRExprID {
                    let spec = RuntimeABISpec.byName[name]
                    let canThrow = spec?.isThrowing == true
                        && spec?.parameters.last?.isThrownResult == true
                    let thrownResult = canThrow ? arena.appendTemporary(type: sema.types.nullableAnyType) : nil
                    instructions.append(.call(
                        callee: interner.intern(name),
                        arguments: runtimeArguments,
                        result: result,
                        canThrow: canThrow,
                        thrownResult: thrownResult
                    ))
                    // See the bridge-call rethrow note in
                    // CallLowerer+MemberCallEmission: without this, a thrown
                    // value only escapes when the call sits inside a try.
                    if let thrownResult {
                        driver.ctx.emitRethrowIfThrown(thrownResult, into: &instructions)
                    }
                    return result
                }

                func intLiteral(_ value: Int64) -> KIRExprID {
                    let expr = arena.appendExpr(.intLiteral(value), type: sema.types.intType)
                    instructions.append(.constValue(result: expr, value: .intLiteral(value)))
                    return expr
                }

                func argumentID(forParameter parameterIndex: Int, valueArgumentCount: Int) -> KIRExprID? {
                    let sourceArgumentIndex: Int?
                    if parameterMapping.isEmpty {
                        sourceArgumentIndex = parameterIndex < valueArgumentCount ? parameterIndex : nil
                    } else {
                        sourceArgumentIndex = parameterMapping.first { $0.value == parameterIndex }?.key
                    }
                    guard let sourceArgumentIndex,
                          normalizedArgIDs.indices.contains(sourceArgumentIndex)
                    else {
                        return nil
                    }
                    return normalizedArgIDs[sourceArgumentIndex]
                }

                func windowedRuntimeValueArguments(valueArgumentCount: Int) -> (size: KIRExprID, step: KIRExprID, partial: KIRExprID)? {
                    guard let size = argumentID(forParameter: 0, valueArgumentCount: valueArgumentCount) else {
                        return nil
                    }
                    let step = argumentID(forParameter: 1, valueArgumentCount: valueArgumentCount) ?? intLiteral(1)
                    let partial = argumentID(forParameter: 2, valueArgumentCount: valueArgumentCount) ?? intLiteral(0)
                    return (size, step, partial)
                }

                func windowedTransformRuntimeArguments() -> [KIRExprID]? {
                    guard hasHOFLambdaArg else {
                        return nil
                    }
                    let valueArgCount = args.count - 1
                    guard (1...3).contains(valueArgCount),
                          normalizedArgIDs.count > valueArgCount
                    else {
                        return nil
                    }
                    guard let windowedArguments = windowedRuntimeValueArguments(valueArgumentCount: valueArgCount) else {
                        return nil
                    }
                    let (fnPtrExpr, envPtrExpr) = splitErasedTransformBridgeArgument(
                        normalizedArgIDs[valueArgCount],
                        existingEnvPtrID: normalizedArgIDs.count > valueArgCount + 1
                            ? normalizedArgIDs[valueArgCount + 1]
                            : nil,
                        argExprID: args[valueArgCount].expr,
                        sema: sema,
                        arena: arena,
                        interner: interner,
                        instructions: &instructions
                    )
                    return [loweredReceiverID, windowedArguments.size, windowedArguments.step,
                            windowedArguments.partial, fnPtrExpr, envPtrExpr]
                }

                if let plan = bootstrapWindowChunkPlan, chosenCallee == nil {
                    func mappedValue(_ parameter: Int) -> KIRExprID? {
                        guard let index = plan.argumentByParameter[parameter], normalizedArgIDs.indices.contains(index)
                        else { return nil }
                        return normalizedArgIDs[index]
                    }
                    guard let size = mappedValue(0) else { return nil }
                    let values: [KIRExprID]
                    let scalarCallee: String
                    let transformCallee: String
                    switch plan.shape {
                    case .windowed:
                        values = [loweredReceiverID, size, mappedValue(1) ?? intLiteral(1), mappedValue(2) ?? intLiteral(0)]
                        scalarCallee = "__kk_list_windowed"
                        transformCallee = "__kk_list_windowed_transform"
                    case .chunked:
                        values = [loweredReceiverID, size]
                        scalarCallee = "__kk_list_chunked"
                        transformCallee = "__kk_list_chunked_transform"
                    }
                    guard let transformIndex = plan.transformArgument else {
                        return appendBridgeCall(scalarCallee, values)
                    }
                    guard let transform = mappedValue(plan.shape.transformParameter), args.indices.contains(transformIndex) else { return nil }
                    let expanded = addCollectionHOFClosureArguments(
                        loweredArgIDs: [transform], argExprIDs: [args[transformIndex].expr],
                        sema: sema, arena: arena, interner: interner, instructions: &instructions
                    )
                    let (function, environment) = splitErasedTransformBridgeArgument(
                        expanded[0], existingEnvPtrID: expanded.count == 2 ? expanded[1] : nil,
                        argExprID: args[transformIndex].expr, sema: sema, arena: arena,
                        interner: interner, instructions: &instructions
                    )
                    return appendBridgeCall(transformCallee, values + [function, environment])
                }

                switch calleeNameStr {
                case "chunked" where hasHOFLambdaArg && args.count == 2 && normalizedArgIDs.count == 2,
                     "zip" where hasHOFLambdaArg && args.count == 2 && normalizedArgIDs.count == 2:
                    let (fnPtrExpr, envPtrExpr) = splitErasedTransformBridgeArgument(
                        normalizedArgIDs[1],
                        argExprID: args[1].expr,
                        sema: sema,
                        arena: arena,
                        interner: interner,
                        instructions: &instructions
                    )
                    return appendBridgeCall(
                        calleeNameStr == "chunked" ? "__kk_list_chunked_transform" : "__kk_list_zip_transform",
                        [loweredReceiverID, normalizedArgIDs[0], fnPtrExpr, envPtrExpr]
                    )
                case "windowed" where !hasHOFLambdaArg && (1...3).contains(args.count):
                    guard let windowedArguments = windowedRuntimeValueArguments(valueArgumentCount: args.count) else {
                        break
                    }
                    return appendBridgeCall(
                        "__kk_list_windowed",
                        [loweredReceiverID, windowedArguments.size, windowedArguments.step,
                         windowedArguments.partial]
                    )
                case "windowed" where hasHOFLambdaArg:
                    guard let runtimeArguments = windowedTransformRuntimeArguments() else {
                        break
                    }
                    return appendBridgeCall(
                        "__kk_list_windowed_transform",
                        runtimeArguments
                    )
                case "zipWithNext" where hasHOFLambdaArg && normalizedArgIDs.count == 1:
                    let (fnPtrExpr, envPtrExpr) = splitErasedTransformBridgeArgument(
                        normalizedArgIDs[0],
                        argExprID: args[0].expr,
                        sema: sema,
                        arena: arena,
                        interner: interner,
                        instructions: &instructions
                    )
                    return appendBridgeCall(
                        "__kk_list_zipWithNextTransform",
                        [loweredReceiverID, fnPtrExpr, envPtrExpr]
                    )
                default:
                    break
                }
            }
        }
        return nil
    }

}
