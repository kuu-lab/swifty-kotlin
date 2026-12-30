import RuntimeABI

extension DataFlowSemaPhase {
    /// The ordinary non-reified conversion owns the existing result-token
    /// ABI. Preserve the legacy package extension only when its exact
    /// declaration is absent from bundled headers or stdlib metadata.
    func registerMissingCInteropLongToPointerFallback(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner, sourceManager: SourceManager
    ) {
        let pkg = ["kotlinx", "cinterop"].map(interner.intern)
        let link = "kk_long_to_cpointer"
        guard let pointer = symbols.lookupNominal(fqName: pkg + [interner.intern("CPointer")]),
              let pointed = symbols.lookupNominal(fqName: pkg + [interner.intern("CPointed")]),
              let descriptor = RuntimeABISpec.byName[link]?.functionResultTypeToken
        else { return }
        let bound = types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        let fqName = pkg + [interner.intern("toCPointer")]
        guard !symbols.lookupAll(fqName: fqName).contains(where: { id in
            guard let declaration = symbols.symbol(id), declaration.kind == .function,
                  declaration.visibility == .public,
                  (symbols.isImportedStdlibSymbol(id) ||
                      (!declaration.flags.contains(.importedLibrary) && declaration.declSite.map {
                          sourceManager.hasBundledDeclarationAuthority(for: $0.start.file)
                      } == true)),
                  symbols.externalLinkName(for: id) == link,
                  let sig = symbols.functionSignature(for: id),
                  sig.receiverType == types.longType, sig.parameterTypes.isEmpty,
                  sig.classTypeParameterCount == 0, sig.typeParameterSymbols.count == 1,
                  sig.typeParameterUpperBoundsList == [[bound]], sig.reifiedTypeParameterIndices.isEmpty,
                  sig.contextReceiverTypes.isEmpty, sig.contextParameterTypes.isEmpty,
                  !sig.isSuspend, !sig.canThrow,
                  types.nullability(of: sig.returnType) == .nullable,
                  let args = descriptor.nominalArguments(of: sig.returnType,
                      symbols: symbols, types: types, interner: interner),
                  case let .invariant(element) = args[descriptor.argumentIndex],
                  case let .typeParam(parameter) = types.kind(of: element),
                  parameter.symbol == sig.typeParameterSymbols[0],
                  parameter.nullability == .nonNull, parameter.capture == nil
            else { return false }
            return true
        }) else { return }

        let tName = interner.intern("T")
        let originalBinder = fqName + [tName]
        // Do not adopt a different ordinary overload's binder or change its
        // bounds/link/flags as a side effect of supplying bare compatibility.
        let binderFQName = symbols.lookupAll(fqName: originalBinder).isEmpty
            ? originalBinder : fqName + [interner.intern("$compat"), tName]
        let binder = symbols.define(kind: .typeParameter, name: tName, fqName: binderFQName,
            declSite: nil, visibility: .private, flags: [.synthetic])
        symbols.setTypeParameterUpperBounds([bound], for: binder)
        let element = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
        let result = types.make(.classType(ClassType(classSymbol: pointer,
            args: [.invariant(element)], nullability: .nullable)))
        registerSyntheticNativeTopLevelFunction(
            named: "toCPointer", packageFQName: pkg, receiverType: types.longType,
            parameters: [], returnType: result,
            typeParameterSymbols: [binder], typeParameterUpperBoundsList: [[bound]],
            externalLinkName: link, flags: [.synthetic, .inlineFunction],
            reuseOnlyMatchingSyntheticFallback: true, symbols: symbols, interner: interner
        )
    }
}
