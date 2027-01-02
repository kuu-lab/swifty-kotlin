import RuntimeABI

extension DataFlowSemaPhase {
    func registerMissingCInteropPointerConversionFallbacks(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner, sourceManager: SourceManager
    ) {
        let pkg = ["kotlinx", "cinterop"].map(interner.intern)
        for (name, link) in [("toCPointer", "kk_long_to_cpointer"), ("reinterpret", "kk_cpointer_reinterpret")] {
            registerMissingCInteropPointerConversion(
                name: name, link: link, pkg: pkg, symbols: symbols, types: types,
                interner: interner, sourceManager: sourceManager
            )
        }
    }

    private func registerMissingCInteropPointerConversion(
        name: String, link: String, pkg: [InternedString], symbols: SymbolTable, types: TypeSystem,
        interner: StringInterner, sourceManager: SourceManager
    ) {
        guard let pointer = symbols.lookupNominal(fqName: pkg + [interner.intern("CPointer")]),
              let pointed = symbols.lookupNominal(fqName: pkg + [interner.intern("CPointed")]),
              let descriptor = RuntimeABISpec.byName[link]?.functionResultTypeToken
        else { return }
        let bound = types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        let fqName = pkg + [interner.intern(name)]
        if descriptor.operand == .handle, let owner = symbols.symbol(pointer),
           let element = types.nominalTypeParameterSymbols(for: pointer).first {
            let elementType = types.make(.typeParam(TypeParamType(symbol: element, nullability: .nonNull)))
            let receiver = types.make(.classType(ClassType(classSymbol: pointer, args: [.invariant(elementType)])))
            for member in symbols.lookupAll(fqName: owner.fqName + [interner.intern(name)]) {
                guard symbols.isImportedStdlibSymbol(member), symbols.parentSymbol(for: member) == pointer,
                      symbols.symbol(member)?.visibility == .public,
                      symbols.externalLinkName(for: member) == link,
                      let sig = symbols.functionSignature(for: member),
                      sig.receiverType == receiver, sig.parameterTypes.isEmpty,
                      sig.classTypeParameterCount == 1, sig.typeParameterSymbols.count == 2,
                      sig.typeParameterSymbols[0] == element, sig.reifiedTypeParameterIndices == [1],
                      sig.typeParameterUpperBoundsList == [[bound], [bound]],
                      sig.contextReceiverTypes.isEmpty, sig.contextParameterTypes.isEmpty,
                      !sig.isSuspend, !sig.canThrow,
                      sig.returnType == descriptor.resultType(pointer: pointer, binder: sig.typeParameterSymbols[1], types: types)
                else { continue }
                symbols.insertFlags(.requiresLexicalExtensionScope, for: member)
            }
        }
        if let existing = symbols.lookupAll(fqName: fqName).first(where: { id in
            guard let declaration = symbols.symbol(id), declaration.kind == .function,
                  declaration.visibility == .public,
                  (symbols.isImportedStdlibSymbol(id) ||
                      (!declaration.flags.contains(.importedLibrary) && declaration.declSite.map {
                          sourceManager.hasBundledDeclarationAuthority(for: $0.start.file)
                      } == true)),
                  symbols.externalLinkName(for: id) == link,
                  let sig = symbols.functionSignature(for: id),
                  sig.typeParameterUpperBoundsList == [[bound]]
            else { return false }
            return descriptor.matches(sig, pointer: pointer, types: types)
        }) {
            if descriptor.operand == .handle, symbols.isImportedStdlibSymbol(existing),
               let package = symbols.lookup(fqName: pkg) {
                symbols.setParentSymbol(package, for: existing)
            }
            return
        }

        // Only reuse a complete, locally owned fallback. Imported shells
        // must settle before allocating its binder, so a deferred recheck
        // cannot reserve a second binder for the same conversion.
        if symbols.deferWorkUntilImportedMemberMaterializes(at: fqName, work: { [self] in
            registerMissingCInteropPointerConversion(
                name: name, link: link, pkg: pkg, symbols: symbols, types: types,
                interner: interner, sourceManager: sourceManager
            )
        }) { return }

        let flags: SymbolFlags = descriptor.operand == .value
            ? [.synthetic, .inlineFunction] : [.synthetic, .requiresLexicalExtensionScope]
        guard !symbols.lookupAll(fqName: fqName).contains(where: { id in
            guard let declaration = symbols.symbol(id), declaration.kind == .function,
                  declaration.visibility == .public, declaration.declSite == nil,
                  declaration.flags.isSuperset(of: flags),
                  !declaration.flags.contains(.importedLibrary),
                  symbols.externalLinkName(for: id) == link,
                  let sig = symbols.functionSignature(for: id),
                  sig.typeParameterUpperBoundsList == [[bound]],
                  descriptor.matches(sig, pointer: pointer, types: types),
                  let binder = sig.typeParameterSymbols.first,
                  symbols.parentSymbol(for: binder) == id,
                  let parameter = symbols.symbol(binder), parameter.kind == .typeParameter,
                  parameter.declSite == nil, parameter.flags.contains(.synthetic),
                  !parameter.flags.contains(.importedLibrary),
                  symbols.typeParameterUpperBounds(for: binder) == [bound]
            else { return false }
            return true
        }) else { return }

        let tName = interner.intern("T")
        let originalBinder = fqName + [tName]
        // Do not adopt any occupied binder, including an earlier compatibility
        // spelling. Preserve the historical spellings when they are free.
        var binderFQName = originalBinder
        if !symbols.lookupAll(fqName: binderFQName).isEmpty {
            binderFQName = fqName + [interner.intern("$compat"), tName]
            var discriminator = 0
            while !symbols.lookupAll(fqName: binderFQName).isEmpty {
                binderFQName = fqName + [interner.intern("$compat\(discriminator)"), tName]
                discriminator += 1
            }
        }
        let binder = symbols.define(kind: .typeParameter, name: tName, fqName: binderFQName,
            declSite: nil, visibility: .private, flags: [.synthetic])
        symbols.setTypeParameterUpperBounds([bound], for: binder)
        registerSyntheticNativeTopLevelFunction(
            named: name, packageFQName: pkg,
            receiverType: descriptor.receiverType(pointer: pointer, types: types),
            parameters: [], returnType: descriptor.resultType(pointer: pointer, binder: binder, types: types),
            typeParameterSymbols: [binder], typeParameterUpperBoundsList: [[bound]],
            externalLinkName: link,
            flags: flags,
            reuseOnlyMatchingSyntheticFallback: true, symbols: symbols, interner: interner
        )
    }
}
