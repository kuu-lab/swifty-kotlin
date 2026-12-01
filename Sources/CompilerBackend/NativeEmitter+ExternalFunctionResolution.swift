import RuntimeABI
import CompilerCore

extension NativeEmitter.FunctionEmissionContext {

    func declareExternalFunction(
        named calleeName: String,
        argumentCount: Int,
        appendThrownChannel: Bool
    ) -> NativeEmitter.LLVMFunction? {
        let effectiveName: String = if NativeEmitter.isStringLengthAggregateAccessorName(calleeName),
                                       argumentCount == 1,
                                       !appendThrownChannel
        {
            "__kk_string_struct_get_length"
        } else {
            calleeName
        }
        if let existing = externalFunctions[effectiveName] {
            return existing
        }
        if let spec = NativeEmitter.runtimeABIFunctionByName[effectiveName] {
            let parameterTypes: [LLVMCAPIBindings.LLVMTypeRef?] = spec.parameters.map { parameter in
                switch parameter.type {
                case .nullableIntptrPointer:
                    return outThrownPointerType
                case .constUInt8Pointer, .nullableConstUInt8Pointer:
                    return NativeEmitter.flatScalarReturnCallSpecs[effectiveName] != nil
                        || NativeEmitter.flatStringReturnCallSpecs[effectiveName] != nil
                        ? typeLowering?.dataPointerType : int64Type
                default:
                    return int64Type
                }
            }
            return declareExternalFunction(
                named: effectiveName,
                parameterTypes: parameterTypes,
                returnType: NativeEmitter.flatStringReturnCallSpecs[effectiveName] != nil
                    ? typeLowering?.dataPointerType : int64Type
            )
        }
        let maxArgsSeenInBody = maxKIRArgumentCountByExternalCallee[effectiveName] ?? 0
        let effectiveArgumentCount = max(argumentCount, maxArgsSeenInBody)
        var callParameterTypes = Array(repeating: int64Type, count: effectiveArgumentCount)
        if appendThrownChannel {
            callParameterTypes.append(outThrownPointerType)
        }
        guard let externalType = bindings.functionType(
            returnType: int64Type,
            parameters: callParameterTypes,
            isVarArg: false
        ) else {
            return nil
        }
        let externalValue = bindings.getNamedFunction(module: llvmModule, name: effectiveName)
            ?? bindings.addFunction(module: llvmModule, name: effectiveName, functionType: externalType)
        guard let externalValue else {
            return nil
        }
        let declared = NativeEmitter.LLVMFunction(value: externalValue, type: externalType)
        externalFunctions[effectiveName] = declared
        return declared
    }

    func declareExternalFunction(
        named calleeName: String,
        parameterTypes: [LLVMCAPIBindings.LLVMTypeRef?],
        returnType: LLVMCAPIBindings.LLVMTypeRef?
    ) -> NativeEmitter.LLVMFunction? {
        let key = "\(calleeName)#typed#\(parameterTypes.count)"
        if let existing = externalFunctions[key] {
            return existing
        }
        guard let externalType = bindings.functionType(
            returnType: returnType,
            parameters: parameterTypes,
            isVarArg: false
        ) else {
            return nil
        }
        let externalValue = bindings.getNamedFunction(module: llvmModule, name: calleeName)
            ?? bindings.addFunction(module: llvmModule, name: calleeName, functionType: externalType)
        guard let externalValue else {
            return nil
        }
        let declared = NativeEmitter.LLVMFunction(value: externalValue, type: externalType)
        externalFunctions[key] = declared
        return declared
    }

    func flattenedRuntimeParameterTypes(
        argumentCount: Int,
        stringArgumentPositions: [Int]
    ) -> [LLVMCAPIBindings.LLVMTypeRef?]? {
        guard let typeLowering else {
            return nil
        }
        let stringPositions = Set(stringArgumentPositions)
        var parameterTypes: [LLVMCAPIBindings.LLVMTypeRef?] = []
        for index in 0..<argumentCount {
            if stringPositions.contains(index) {
                parameterTypes.append(contentsOf: [
                    typeLowering.dataPointerType,
                    int64Type,
                    int64Type,
                    int64Type,
                ])
            } else {
                parameterTypes.append(int64Type)
            }
        }
        return parameterTypes
    }

    func flattenedRuntimeArguments(
        values argumentValues: [LLVMCAPIBindings.LLVMValueRef],
        types argumentTypes: [TypeID?],
        ids argumentIDs: [KIRExprID?],
        argumentCount: Int,
        stringArgumentPositions: [Int],
        suffix: String
    ) -> [LLVMCAPIBindings.LLVMValueRef]? {
        guard argumentValues.count >= argumentCount,
              argumentTypes.count >= argumentCount,
              argumentIDs.count >= argumentCount
        else {
            return nil
        }
        let stringPositions = Set(stringArgumentPositions)
        var flattened: [LLVMCAPIBindings.LLVMValueRef] = []
        for index in 0..<argumentCount {
            if stringPositions.contains(index) {
                let stringValue: LLVMCAPIBindings.LLVMValueRef
                if let argumentID = argumentIDs[index],
                   isZeroConstant(argumentID),
                   let typeLowering,
                   let nullString = buildNullStringAggregate(
                       builder: builder,
                       lowering: typeLowering,
                       name: "string_null_flat_arg\(suffix)_\(index)"
                   )
                {
                    stringValue = nullString
                } else if stringAggregateBridge.isStringAggregateType(argumentTypes[index]) {
                    stringValue = argumentValues[index]
                } else if isCharSequenceRuntimeStringType(argumentTypes[index]),
                          let bridged = stringAggregateBridge.bridgeRuntimeRawToStringAggregate(
                              argumentValues[index],
                              suffix: "\(suffix)_arg\(index)_charseq"
                          ) {
                    stringValue = bridged
                } else if !isPrimitiveType(argumentTypes[index]),
                          let bridged = stringAggregateBridge.bridgeRuntimeRawToStringAggregate(
                              argumentValues[index],
                              suffix: "\(suffix)_arg\(index)_raw"
                          ) {
                    stringValue = bridged
                } else {
                    return nil
                }
                guard let fields = stringAggregateBridge.stringAggregateFields(stringValue, suffix: "\(suffix)_arg\(index)") else { return nil }
                flattened.append(contentsOf: fields)
            } else {
                flattened.append(argumentValues[index])
            }
        }
        return flattened
    }

    func resolveUnnamedInternalFunction(
        named calleeName: String,
        argumentCount: Int,
        argumentTypes: [TypeID?],
        appendThrownChannel _: Bool
    ) -> (symbol: SymbolID, function: NativeEmitter.LLVMFunction)? {
        let lookupKey = NativeEmitter.FunctionLookupKey(name: calleeName, parameterCount: argumentCount)
        let candidates = internalFunctionsByLookupKey[lookupKey, default: []].compactMap { candidate -> (symbol: SymbolID, function: NativeEmitter.LLVMFunction, parameters: [TypeID])? in
            guard let llvmFunction = internalFunctions[candidate.symbol] else {
                return nil
            }
            return (candidate.symbol, llvmFunction, candidate.params.map(\.type))
        }
        let exactMatches = candidates.filter { candidate in
            guard argumentTypes.count == candidate.parameters.count else {
                return false
            }
            return zip(argumentTypes, candidate.parameters).allSatisfy { argumentType, parameterType in
                guard let argumentType else {
                    return false
                }
                return argumentType == parameterType
            }
        }
        if exactMatches.count == 1, let match = exactMatches.first {
            return (match.symbol, match.function)
        }
        if candidates.count == 1, let match = candidates.first {
            return (match.symbol, match.function)
        }
        return nil
    }

    func internalSignature(for symbol: SymbolID?) -> (parameters: [TypeID], returnType: TypeID)? {
        guard let symbol else {
            return nil
        }
        return internalSignatures[symbol]
    }

    func sourceReceiverTypes(for symbol: SymbolID, signature: FunctionSignature) -> [TypeID] {
        var receivers = [signature.receiverType].compactMap { $0 }
        if let symbols, let typeSystem,
           let owner = symbols.memberExtensionOwnerSymbol(for: symbol)
        {
            let ownerArgs: [TypeArg] = signature.typeParameterSymbols
                .prefix(signature.classTypeParameterCount)
                .map { .invariant(typeSystem.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull)))) }
            let ownerType = typeSystem.make(.classType(ClassType(
                classSymbol: owner, args: ownerArgs, nullability: .nonNull
            )))
            receivers.insert(ownerType, at: 0)
        }
        return receivers
    }

    func sourceExternalSignature(
        for symbol: SymbolID?,
        argumentCount: Int,
        appendThrownChannel: Bool
    ) -> SourceExternalSignature? {
        guard let symbol,
              let symbols,
              let typeSystem,
              let signature = symbols.functionSignature(for: symbol),
              let externalLinkName = symbols.externalLinkName(for: symbol),
              !externalLinkName.isEmpty
        else {
            return nil
        }
        let omitsRuntimeReceiver = NativeEmitter.runtimeABIFunctionByName[externalLinkName] != nil
            && argumentCount == signature.contextParameterTypes.count + signature.parameterTypes.count
        let receivers = omitsRuntimeReceiver ? [] : sourceReceiverTypes(for: symbol, signature: signature)
        let parameters = receivers + signature.contextParameterTypes + signature.parameterTypes
        guard parameters.count == argumentCount else {
            return nil
        }

        func isHandleLike(_ type: RuntimeABICType) -> Bool {
            switch type {
            case .intptr, .opaquePointer, .nullableOpaquePointer:
                return true
            default:
                return false
            }
        }

        func abiKind(_ type: RuntimeABICType?) -> LeanExternalPhysicalSignaturePlanner.ABIKind {
            guard let type else { return .other }
            switch type {
            case .intptr:
                return .intptr
            case .opaquePointer, .nullableOpaquePointer:
                return .handle
            default:
                return .other
            }
        }

        let resolvedParameters: [TypeID]
        let resolvedReturnType: TypeID
        let physicalParameterKinds: [LeanExternalPhysicalSignaturePlanner.PhysicalKind]?
        let physicalReturnKind: LeanExternalPhysicalSignaturePlanner.PhysicalKind?
        func isVarargParameter(_ parameterIndex: Int) -> Bool {
            let valueParameterIndex = parameterIndex - receivers.count - signature.contextParameterTypes.count
            return signature.valueParameterIsVararg.indices.contains(valueParameterIndex)
                && signature.valueParameterIsVararg[valueParameterIndex]
        }
        let isRawNumericComparisonHelper = [
            "kk_min_float", "kk_max_float", "kk_min_double", "kk_max_double",
        ].contains(externalLinkName)
        let spec = NativeEmitter.runtimeABIFunctionByName[externalLinkName]
        let abiValueParameters = spec?.parameters.filter { parameter in
            !(parameter.name == "outThrown" && parameter.type == .nullableIntptrPointer)
        } ?? []
        let abiParameterCountMatches = spec != nil && abiValueParameters.count == parameters.count
        let fallbackReturnType = symbols.functionABIReturnType(for: symbol) ?? signature.returnType
        let leanInput = LeanExternalPhysicalSignaturePlanner.Input(
            parameters: parameters.enumerated().map { index, parameter in
                LeanExternalPhysicalSignaturePlanner.ParameterInput(
                    logicalStringAggregate: stringAggregateBridge.isStringAggregateType(parameter),
                    isVararg: isVarargParameter(index),
                    abiKind: abiParameterCountMatches ? abiKind(abiValueParameters[index].type) : .other
                )
            },
            hasRuntimeSpec: spec != nil,
            abiParameterCountMatches: abiParameterCountMatches,
            isRawNumericComparisonHelper: isRawNumericComparisonHelper,
            appendThrownChannel: appendThrownChannel,
            returnConversionLogicalStringAggregate: stringAggregateBridge.isStringAggregateType(signature.returnType),
            returnFallbackLogicalStringAggregate: stringAggregateBridge.isStringAggregateType(fallbackReturnType),
            returnABIKind: abiKind(spec?.returnType)
        )
        if let plan = LeanExternalPhysicalSignaturePlanner.plan(leanInput),
           plan.parameterResolutions.count == parameters.count,
           plan.physicalParameterKinds.count == parameters.count + (appendThrownChannel ? 1 : 0)
        {
            resolvedParameters = zip(parameters, plan.parameterResolutions).map { parameter, resolution in
                switch resolution {
                case .original:
                    return parameter
                case .any:
                    return typeSystem.anyType
                case .int:
                    return typeSystem.intType
                }
            }
            switch plan.returnResolution {
            case .original:
                resolvedReturnType = fallbackReturnType
            case .any:
                resolvedReturnType = typeSystem.anyType
            case .int:
                resolvedReturnType = typeSystem.intType
            }
            physicalParameterKinds = plan.physicalParameterKinds
            physicalReturnKind = plan.physicalReturnKind
        } else if let spec {
            if abiParameterCountMatches {
                resolvedParameters = zip(parameters, abiValueParameters).enumerated().map { index, pair in
                    let (kotlinType, abiParam) = pair
                    if isVarargParameter(index) {
                        return typeSystem.anyType
                    }
                    if isRawNumericComparisonHelper, abiParam.type == .intptr {
                        return typeSystem.intType
                    }
                    if stringAggregateBridge.isStringAggregateType(kotlinType), isHandleLike(abiParam.type) {
                        return typeSystem.intType
                    }
                    return kotlinType
                }
            } else {
                resolvedParameters = parameters.enumerated().map { index, parameter in
                    isVarargParameter(index) ? typeSystem.anyType : parameter
                }
            }
            if isRawNumericComparisonHelper, spec.returnType == .intptr {
                resolvedReturnType = typeSystem.intType
            } else if stringAggregateBridge.isStringAggregateType(signature.returnType), isHandleLike(spec.returnType) {
                resolvedReturnType = typeSystem.intType
            } else {
                resolvedReturnType = fallbackReturnType
            }
            physicalParameterKinds = nil
            physicalReturnKind = nil
        } else {
            resolvedParameters = parameters.enumerated().map { index, parameter in
                isVarargParameter(index) ? typeSystem.anyType : parameter
            }
            resolvedReturnType = fallbackReturnType
            physicalParameterKinds = nil
            physicalReturnKind = nil
        }
        return SourceExternalSignature(
            parameters: resolvedParameters,
            returnType: resolvedReturnType,
            physicalParameterKinds: physicalParameterKinds,
            physicalReturnKind: physicalReturnKind
        )
    }

    func physicalLLVMType(
        for kind: LeanExternalPhysicalSignaturePlanner.PhysicalKind
    ) -> LLVMCAPIBindings.LLVMTypeRef? {
        switch kind {
        case .word:
            return int64Type
        case .stringAggregate:
            return typeLowering?.stringStructType ?? int64Type
        case .outPointer:
            return outThrownPointerType
        }
    }

    func externalParameterTypes(
        for signature: SourceExternalSignature,
        appendThrownChannel: Bool
    ) -> [LLVMCAPIBindings.LLVMTypeRef?] {
        let expectedCount = signature.parameters.count + (appendThrownChannel ? 1 : 0)
        if let physicalKinds = signature.physicalParameterKinds,
           physicalKinds.count == expectedCount
        {
            return physicalKinds.map { physicalLLVMType(for: $0) }
        }
        var parameterTypes = loweredLLVMTypes(for: signature.parameters)
        if appendThrownChannel {
            parameterTypes.append(outThrownPointerType)
        }
        return parameterTypes
    }

    func externalReturnType(
        for signature: SourceExternalSignature
    ) -> LLVMCAPIBindings.LLVMTypeRef {
        if let physicalKind = signature.physicalReturnKind,
           let type = physicalLLVMType(for: physicalKind)
        {
            return type
        }
        return loweredLLVMType(
            for: signature.returnType,
            lowering: typeLowering,
            defaultType: int64Type
        )
    }

}
