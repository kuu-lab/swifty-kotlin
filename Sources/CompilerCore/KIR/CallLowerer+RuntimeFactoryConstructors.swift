import RuntimeABI

extension CallLowerer {
    func isRuntimeFactoryConstructor(
        _ symbolID: SymbolID,
        sema: SemaModule
    ) -> Bool {
        Self.runtimeFactoryConstructorMatchesABI(symbolID, sema: sema)
    }

    private static func runtimeFactoryConstructorMatchesABI(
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

    /// A final nominal explicitly marked as an opaque runtime handle must
    /// also have exclusively validated RuntimeABI factory constructors.
    /// Runtime factory linkage alone is not proof of absent vtables:
    /// ArrayDeque, for example, registers nominal dispatch for its factory
    /// results. Do not infer opaque representation for other factory classes.
    static func isFinalRuntimeFactoryHandleNominal(
        _ classSymbol: SymbolID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let owner = sema.symbols.symbol(classSymbol),
              owner.kind == .class,
              owner.flags.contains(.opaqueRuntimeHandle),
              owner.flags.intersection([.openType, .abstractType, .sealedType, .valueType]).isEmpty
        else { return false }
        let constructors = sema.symbols.lookupAll(fqName: owner.fqName + [interner.intern("<init>")]).filter { id in
            sema.symbols.symbol(id)?.kind == .constructor
                && sema.symbols.parentSymbol(for: id) == classSymbol
        }
        return !constructors.isEmpty && constructors.allSatisfy {
            runtimeFactoryConstructorMatchesABI($0, sema: sema)
        }
    }

    private static func abiParametersMatchFactorySignature(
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
        return Self.abiParametersMatchFactorySignature(valueParameters, signature, sema: sema)
    }
}
