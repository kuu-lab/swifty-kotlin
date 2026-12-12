func makeReflectionArgumentList(
    _ elements: [KIRExprID], sema: SemaModule, arena: KIRArena, interner: StringInterner,
    instructions: inout [KIRInstruction]
) -> KIRExprID {
    let count = arena.appendExpr(.intLiteral(Int64(elements.count)), type: sema.types.intType)
    instructions.append(.constValue(result: count, value: .intLiteral(Int64(elements.count))))
    let array = arena.appendTemporary(type: sema.types.anyType)
    instructions.append(.call(callee: interner.intern("kk_array_new"), arguments: [count],
                              result: array, canThrow: false))
    for (index, element) in elements.enumerated() {
        let offset = arena.appendExpr(.intLiteral(Int64(index)), type: sema.types.intType)
        instructions.append(.constValue(result: offset, value: .intLiteral(Int64(index))))
        instructions.append(.call(callee: interner.intern("kk_array_set"), arguments: [array, offset, element],
                                  result: nil, canThrow: false))
    }
    let result = arena.appendTemporary(type: sema.types.anyType)
    instructions.append(.call(callee: interner.intern("__kk_list_of"), arguments: [array, count],
                              result: result, canThrow: false))
    return result
}

extension LambdaLowerer {
    func lowerLambdaLiteralExpr(
        _ exprID: ExprID,
        params: [InternedString],
        bodyExpr: ExprID,
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        lowerLambdaLiteralExpr(
            exprID,
            params: params,
            bodyExpr: bodyExpr,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &instructions.instructions
        )
    }

    func lowerCallableRefExpr(
        _ exprID: ExprID,
        receiverExpr: ExprID?,
        memberName: InternedString,
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        lowerCallableRefExpr(
            exprID,
            receiverExpr: receiverExpr,
            memberName: memberName,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &instructions.instructions
        )
    }
}

extension LambdaLowerer {
    func reifiedCallableReferenceThunk(
        _ exprID: ExprID,
        targetSymbol: SymbolID,
        functionType: FunctionType,
        captures: inout [KIRExprID],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> (symbol: SymbolID, name: InternedString)? {
        guard let signature = sema.symbols.functionSignature(for: targetSymbol),
              !signature.reifiedTypeParameterIndices.isEmpty,
              let binding = sema.bindings.callableReferenceBinding(for: exprID),
              binding.chosenCallee == targetSymbol,
              signature.reifiedTypeParameterIndices.allSatisfy({ $0 < binding.substitutedTypeArguments.count })
        else { return nil }

        let ordinaryCaptureCount = captures.count
        var tokens: [KIRExprID] = []
        driver.callLowerer.appendReifiedTypeTokens(
            chosenCallee: targetSymbol, callBinding: binding, sema: sema,
            interner: interner, arena: arena, instructions: &instructions,
            arguments: &tokens
        )
        captures += tokens
        let symbol = driver.ctx.allocateSyntheticGeneratedSymbol()
        let name = interner.intern("kk_reified_ref_thunk_\(exprID.rawValue)_\(symbol.rawValue)")
        let captureParams = captures.map {
            KIRParameter(symbol: driver.ctx.allocateSyntheticGeneratedSymbol(), type: arena.exprType($0) ?? sema.types.anyType)
        }
        let valueTypes = (functionType.receiver.map { [$0] } ?? []) + functionType.params
        let valueParams = valueTypes.map {
            KIRParameter(symbol: driver.ctx.allocateSyntheticGeneratedSymbol(), type: $0)
        }
        var body: [KIRInstruction] = [.beginBlock]
        func reference(_ parameter: KIRParameter) -> KIRExprID {
            let value = arena.appendExpr(.symbolRef(parameter.symbol), type: parameter.type)
            body.append(.constValue(result: value, value: .symbolRef(parameter.symbol)))
            return value
        }
        let captureRefs = captureParams.map(reference)
        let arguments = Array(captureRefs.prefix(ordinaryCaptureCount))
            + valueParams.map(reference) + Array(captureRefs.dropFirst(ordinaryCaptureCount))
        let result = arena.appendTemporary(type: functionType.returnType)
        body.append(.call(
            symbol: targetSymbol,
            callee: callableTargetName(for: targetSymbol, sema: sema, interner: interner),
            arguments: arguments, result: result, canThrow: true
        ))
        switch sema.types.kind(of: functionType.returnType) {
        case .unit, .nothing(.nonNull): body.append(.returnUnit)
        default: body.append(.returnValue(result))
        }
        body.append(.endBlock)
        driver.ctx.appendGeneratedCallableDecl(arena.appendDecl(.function(KIRFunction(
            symbol: symbol, name: name, params: captureParams + valueParams,
            returnType: functionType.returnType, body: body,
            isSuspend: functionType.isSuspend, isInline: false
        ))))
        return (symbol, name)
    }
}

func wrapLateinitReadIfNeeded(
    _ valueExpr: KIRExprID,
    symbol: SymbolID,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) -> KIRExprID {
    guard let symbolInfo = sema.symbols.symbol(symbol),
          symbolInfo.flags.contains(.lateinitProperty)
    else {
        return valueExpr
    }
    let propertyNameExpr = arena.appendExpr(
        .stringLiteral(symbolInfo.name),
        type: sema.types.stringType
    )
    instructions.append(.constValue(result: propertyNameExpr, value: .stringLiteral(symbolInfo.name)))
    let result = arena.appendTemporary(type: arena.exprType(valueExpr) ?? sema.types.anyType
    )
    // `thrownResult: nil` routes the exception through the ordinary
    // propagation path (enclosing `try` or the caller). A dedicated thrown
    // temporary would store the exception into a slot nothing inspects, so
    // reads outside a `try` silently yielded the sentinel as `null`.
    instructions.append(.call(
        callee: interner.intern("kk_lateinit_get_or_throw"),
        arguments: [valueExpr, propertyNameExpr],
        result: result,
        canThrow: true
    ))
    return result
}

func deferredLocalCaptureCellSeedValue(
    for type: TypeID,
    sema: SemaModule,
    arena: KIRArena,
    instructions: inout [KIRInstruction]
) -> KIRExprID {
    let kind: KIRExprKind = switch sema.types.kind(of: type) {
    case .unit:
        .unit
    case .primitive(.boolean, _):
        .boolLiteral(false)
    case .primitive(.float, _):
        .floatLiteral(0)
    case .primitive(.double, _):
        .doubleLiteral(0)
    case .primitive, .nothing(.nonNull):
        .intLiteral(0)
    case .nullableUnit, .platformUnit, .nothing(.nullable), .nothing(.platformType), .stringStruct, .classType, .functionType, .typeParam, .any, .intersection, .kClassType:
        .null
    case .error:
        .intLiteral(0)
    }
    let exprID = arena.appendExpr(kind, type: type)
    instructions.append(.constValue(result: exprID, value: kind))
    return exprID
}

@discardableResult
func emitMutableCaptureCellInitialization(
    driver: KIRLoweringDriver,
    symbol: SymbolID,
    currentValue: KIRExprID,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) -> KIRExprID {
    let countExpr = arena.appendExpr(.intLiteral(1), type: sema.types.intType)
    instructions.append(.constValue(result: countExpr, value: .intLiteral(1)))

    let cellExpr = arena.appendTemporary(type: sema.types.anyType)
    emitNonThrowingCall(
        callee: interner.intern("kk_array_new"),
        arg: countExpr,
        result: cellExpr,
        into: &instructions
    )

    let zeroExpr = arena.appendExpr(.intLiteral(0), type: sema.types.intType)
    instructions.append(.constValue(result: zeroExpr, value: .intLiteral(0)))

    let setResult = arena.appendTemporary(type: sema.types.anyType)
    instructions.append(.call(
        callee: interner.intern("kk_array_set"),
        arguments: [cellExpr, zeroExpr, currentValue],
        result: setResult,
        canThrow: false
    ))

    driver.ctx.setMutableCaptureCell(cellExpr, for: symbol)
    return cellExpr
}

extension ObjectLiteralLowerer {
    func lowerObjectLiteralExpr(
        _ exprID: ExprID,
        superTypes: [TypeRefID],
        declID: DeclID?,
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        lowerObjectLiteralExpr(
            exprID,
            superTypes: superTypes,
            declID: declID,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &instructions.instructions
        )
    }
}
