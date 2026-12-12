import RuntimeABI

extension CallLowerer {
    func isRuntimeFactoryConstructor(
        _ symbolID: SymbolID,
        sema: SemaModule
    ) -> Bool {
        guard let externalLinkName = sema.symbols.externalLinkName(for: symbolID),
              !externalLinkName.isEmpty,
              let signature = sema.symbols.functionSignature(for: symbolID),
              let spec = RuntimeABISpec.byName[externalLinkName]
        else {
            return false
        }
        let abiValueParameters = spec.parameters.filter { parameter in
            !(spec.isThrowing && parameter.isThrownResult)
        }
        // Coroutine rewrite adds functionID / launcherArgCount after CallLowerer
        // expands the suspend block to (fnPtr, closureRaw), so the Kotlin
        // constructor signature no longer matches the ABI parameter list.
        if !abiParametersMatchFactorySignature(abiValueParameters, signature, sema: sema),
           externalLinkName != "__kk_deep_recursive_function_new"
        {
            return false
        }
        switch spec.returnType {
        case .intptr, .opaquePointer, .nullableOpaquePointer:
            return true
        default:
            return false
        }
    }

    private func abiParametersMatchFactorySignature(
        _ abiParameters: [RuntimeABIParameter],
        _ signature: FunctionSignature,
        sema: SemaModule
    ) -> Bool {
        let functionParameters = signature.parameterTypes.map { parameterType in
            if case .functionType = sema.types.kind(of: sema.types.makeNonNullable(parameterType)) {
                return true
            }
            return false
        }
        return LeanParser.runtimeFactorySignatureMatches(
            functionParameters: functionParameters,
            abiParameters: abiParameters
        )
    }

    func runtimeExternalOmitsObjectReceiver(_ symbolID: SymbolID, sema: SemaModule) -> Bool {
        guard let owner = sema.symbols.parentSymbol(for: symbolID),
              sema.symbols.symbol(owner)?.kind == .object,
              let signature = sema.symbols.functionSignature(for: symbolID),
              let linkName = sema.symbols.externalLinkName(for: symbolID),
              let spec = RuntimeABISpec.byName[linkName]
        else {
            return false
        }
        let valueParameters = spec.parameters.filter { !$0.isThrownResult }
        return abiParametersMatchFactorySignature(valueParameters, signature, sema: sema)
    }
}
