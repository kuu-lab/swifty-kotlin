
final class JvmStaticLoweringPass: LoweringPass {
    static let name = "JvmStaticLowering"
    static let requiredStage: KIRStage = .propertyLowered
    static let producedStage: KIRStage = .propertyLowered

    private struct WrapperInfo {
        let symbol: SymbolID
        let name: InternedString
        let dropsReceiverArgumentAtCallSite: Bool
    }

    func shouldRun(module: KIRModule, ctx: KIRContext) -> Bool {
        guard let sema = ctx.sema else {
            return false
        }
        for decl in module.arena.declarations {
            guard case let .function(function) = decl else {
                continue
            }
            if companionSymbolForJvmStaticMember(functionSymbol: function.symbol, symbols: sema.symbols) != nil {
                return true
            }
        }
        return false
    }

    func run(module: KIRModule, ctx: KIRContext) throws {
        guard let sema = ctx.sema else {
            module.recordLowering(Self.name)
            return
        }

        let symbols = sema.symbols
        let arena = module.arena
        let unitType = sema.types.unitType

        var wrappersByOriginal: [SymbolID: WrapperInfo] = [:]
        var newDecls: [KIRDecl] = []

        let originalDecls = arena.declarations
        for decl in originalDecls {
            guard case let .function(function) = decl else {
                continue
            }
            guard let companionSymbol = companionSymbolForJvmStaticMember(
                functionSymbol: function.symbol,
                symbols: symbols
            ),
                let ownerSymbol = symbols.parentSymbol(for: companionSymbol),
                let ownerInfo = symbols.symbol(ownerSymbol),
                let functionInfo = symbols.symbol(function.symbol),
                let signature = symbols.functionSignature(for: function.symbol),
                let receiverType = signature.receiverType
            else {
                continue
            }

            let wrapperName = function.name
            let wrapperFQName = ownerInfo.fqName + [wrapperName]
            var wrapperFlags = functionInfo.flags
            wrapperFlags.insert(.synthetic)
            wrapperFlags.insert(.static)

            let layout = LeanParser.jvmStaticWrapperLayout(
                parameterCount: function.params.count,
                valueParameterCount: signature.parameterTypes.count,
                returnsUnit: function.returnType == unitType
            )

            let wrapperSymbol = symbols.define(
                kind: .function,
                name: wrapperName,
                fqName: wrapperFQName,
                declSite: functionInfo.declSite,
                visibility: functionInfo.visibility,
                flags: wrapperFlags
            )
            guard wrapperSymbol != function.symbol else {
                continue
            }
            symbols.setParentSymbol(ownerSymbol, for: wrapperSymbol)
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: nil,
                    parameterTypes: signature.parameterTypes,
                    returnType: signature.returnType,
                    isSuspend: signature.isSuspend,
                    valueParameterSymbols: signature.valueParameterSymbols,
                    valueParameterHasDefaultValues: signature.valueParameterHasDefaultValues,
                    valueParameterIsVararg: signature.valueParameterIsVararg,
                    valueParameterAllowsNonLocalReturn: signature.valueParameterAllowsNonLocalReturn,
                    hasStableParameterNames: signature.hasStableParameterNames,
                    typeParameterSymbols: signature.typeParameterSymbols,
                    reifiedTypeParameterIndices: signature.reifiedTypeParameterIndices,
                    typeParameterUpperBounds: signature.typeParameterUpperBounds,
                    classTypeParameterCount: signature.classTypeParameterCount
                ),
                for: wrapperSymbol
            )
            let annotations = symbols.annotations(for: function.symbol)
            if !annotations.isEmpty {
                symbols.setAnnotations(annotations, for: wrapperSymbol)
            }

            let wrapperParams = Array(function.params.dropFirst(Int(layout.parameterOffset)))
            let wrapperBody = buildWrapperBody(
                wrapperParams: wrapperParams,
                originalFunction: function,
                companionSymbol: companionSymbol,
                companionReceiverType: receiverType,
                returnsValue: layout.returnsValue,
                arena: arena
            )
            let wrapperFunction = KIRFunction(
                symbol: wrapperSymbol,
                name: wrapperName,
                params: wrapperParams,
                returnType: function.returnType,
                body: wrapperBody,
                isSuspend: function.isSuspend,
                isInline: function.isInline,
                sourceRange: function.sourceRange
            )
            newDecls.append(.function(wrapperFunction))
            wrappersByOriginal[function.symbol] = WrapperInfo(
                symbol: wrapperSymbol,
                name: wrapperName,
                dropsReceiverArgumentAtCallSite: layout.parameterOffset != 0
            )
        }

        if !wrappersByOriginal.isEmpty {
            arena.transformFunctions { function in
                var updated = function
                updated.replaceBody(
                    rewriteCalls(
                        in: function.body,
                        wrappersByOriginal: wrappersByOriginal
                    ),
                    locations: function.instructionLocations
                )
                return updated
            }
            for decl in newDecls {
                _ = arena.appendDecl(decl)
            }
        }

        module.recordLowering(Self.name)
    }

    private func companionSymbolForJvmStaticMember(
        functionSymbol: SymbolID,
        symbols: SymbolTable
    ) -> SymbolID? {
        guard let parentSymbol = symbols.parentSymbol(for: functionSymbol),
              let parentInfo = symbols.symbol(parentSymbol),
              parentInfo.kind == .object,
              let ownerSymbol = symbols.parentSymbol(for: parentSymbol),
              let ownerInfo = symbols.symbol(ownerSymbol)
        else {
            return nil
        }
        guard ownerInfo.kind == .class || ownerInfo.kind == .interface else {
            return nil
        }
        guard symbols.companionObjectSymbol(for: ownerSymbol) == parentSymbol,
              symbols.annotations(for: functionSymbol).contains(where: {
                  KnownCompilerAnnotation.jvmStatic.matches($0.annotationFQName)
              })
        else {
            return nil
        }
        return parentSymbol
    }

    private func buildWrapperBody(
        wrapperParams: [KIRParameter],
        originalFunction: KIRFunction,
        companionSymbol: SymbolID,
        companionReceiverType: TypeID,
        returnsValue: Bool,
        arena: KIRArena
    ) -> [KIRInstruction] {
        var body: [KIRInstruction] = [.beginBlock]
        let receiverExpr = arena.appendExpr(.symbolRef(companionSymbol), type: companionReceiverType)
        body.append(.constValue(result: receiverExpr, value: .symbolRef(companionSymbol)))
        var forwardedArgs = [receiverExpr]

        for param in wrapperParams {
            let expr = arena.appendExpr(.symbolRef(param.symbol), type: param.type)
            body.append(.constValue(result: expr, value: .symbolRef(param.symbol)))
            forwardedArgs.append(expr)
        }

        let callResult = returnsValue ? arena.appendTemporary(type: originalFunction.returnType) : nil
        body.append(.call(
            symbol: originalFunction.symbol,
            callee: originalFunction.name,
            arguments: forwardedArgs,
            result: callResult,
            canThrow: false
        ))
        body.append(callResult.map(KIRInstruction.returnValue) ?? .returnUnit)

        body.append(.endBlock)
        return body
    }

    private func rewriteCalls(
        in body: [KIRInstruction],
        wrappersByOriginal: [SymbolID: WrapperInfo]
    ) -> [KIRInstruction] {
        // Rewriting a selected wrapper call is a one-for-one replacement.
        // Leave the original buffer shared for functions without one.
        var rewritten = body
        for (index, instruction) in body.enumerated() {
            let call: (
                symbol: SymbolID?, arguments: [KIRExprID], result: KIRExprID?, canThrow: Bool,
                thrownResult: KIRExprID?, isSuperCall: Bool, qualifiedSuperType: SymbolID?, isVirtual: Bool
            )
            switch instruction {
            case let .call(symbol, _, arguments, result, canThrow, thrownResult, isSuperCall, qualifiedSuperType):
                call = (symbol, arguments, result, canThrow, thrownResult, isSuperCall, qualifiedSuperType, false)
            case let .virtualCall(symbol, _, _, arguments, result, canThrow, thrownResult, _):
                call = (symbol, arguments, result, canThrow, thrownResult, false, nil, true)
            default:
                continue
            }
            guard let symbol = call.symbol, let wrapper = wrappersByOriginal[symbol] else {
                continue
            }
            let plan = LeanParser.jvmStaticCallPlan(
                isVirtual: call.isVirtual,
                dropsReceiver: wrapper.dropsReceiverArgumentAtCallSite,
                hasArguments: !call.arguments.isEmpty,
                canThrow: call.canThrow,
                hasThrownResult: call.thrownResult != nil,
                isSuperCall: call.isSuperCall,
                hasQualifiedSuperType: call.qualifiedSuperType != nil
            )
            rewritten[index] = .call(
                symbol: wrapper.symbol,
                callee: wrapper.name,
                arguments: Array(call.arguments.dropFirst(Int(plan.argumentOffset))),
                result: call.result,
                canThrow: plan.canThrow,
                thrownResult: plan.hasThrownResult ? call.thrownResult : nil,
                isSuperCall: plan.isSuperCall,
                qualifiedSuperType: plan.hasQualifiedSuperType ? call.qualifiedSuperType : nil
            )
        }
        return rewritten
    }
}
