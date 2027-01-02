extension DataFlowSemaPhase {
    /// Recognize the actual ordinary generic pointer property after headers
    /// and imports. The nominal compatibility rows remain for legacy callers
    /// and their physical layouts; record only the exact replacement identity.
    func registerCInteropPtrCompatibilityReplacements(
        sema: SemaModule, sourceManager: SourceManager, interner: StringInterner
    ) {
        let symbols = sema.symbols
        let types = sema.types
        let pkg = ["kotlinx", "cinterop"].map(interner.intern)
        let name = interner.intern("ptr")
        let link = "kk_cvar_ptr"
        guard let variable = symbols.lookupNominal(fqName: pkg + [interner.intern("CVariable")]),
              let pointer = symbols.lookupNominal(fqName: pkg + [interner.intern("CPointer")])
        else { return }
        let variableType = types.make(.classType(ClassType(classSymbol: variable, args: [], nullability: .nonNull)))
        let annotationName = KnownCompilerAnnotation.ksSymbolName.qualifiedName
        let replacements = symbols.lookupAll(fqName: pkg + [name]).filter { property in
            guard let declaration = symbols.symbol(property), declaration.kind == .property,
                  declaration.visibility == .public, !declaration.flags.contains(.mutable),
                  symbols.isImportedStdlibSymbol(property) || (
                      !declaration.flags.contains(.importedLibrary)
                          && declaration.declSite.map { sourceManager.hasBundledDeclarationAuthority(for: $0.start.file) } == true
                  ),
                  symbols.externalLinkName(for: property) == link,
                  symbols.annotations(for: property).contains(where: { $0.annotationFQName == annotationName }),
                  let receiver = symbols.extensionPropertyReceiverType(for: property),
                  case let .typeParam(parameter) = types.kind(of: receiver),
                  parameter.nullability == .nonNull, parameter.capture == nil,
                  let getter = symbols.extensionPropertyGetterAccessor(for: property),
                  let signature = symbols.functionSignature(for: getter),
                  // A source external property can carry only its property
                  // link. An explicit accessor link, however, is independent
                  // metadata and must identify the same physical getter.
                  symbols.externalLinkName(for: getter).map({ $0.isEmpty || $0 == link }) ?? true,
                  signature.receiverType == receiver, signature.typeParameterSymbols == [parameter.symbol],
                  signature.typeParameterUpperBoundsList == [[variableType]], signature.parameterTypes.isEmpty,
                  signature.contextReceiverTypes.isEmpty, signature.contextParameterTypes.isEmpty,
                  !signature.isSuspend,
                  case let .classType(result) = types.kind(of: signature.returnType),
                  result.classSymbol == pointer, result.nullability == .nonNull,
                  result.args == [.invariant(receiver)]
            else { return false }
            return true
        }
        guard replacements.count == 1, let replacement = replacements.first else { return }
        for property in symbols.lookupByShortName(name) {
            guard let declaration = symbols.symbol(property), declaration.kind == .property,
                  declaration.flags.contains(.synthetic), declaration.visibility == .public,
                  !declaration.flags.contains(.mutable),
                  symbols.isImportedStdlibSymbol(property) || (
                      declaration.declSite == nil && !declaration.flags.contains(.importedLibrary)
                  ),
                  symbols.externalLinkName(for: property) == link,
                  !symbols.annotations(for: property).contains(where: {
                      $0.annotationFQName == annotationName || $0.annotationFQName == "KsSymbolName"
                  }),
                  !symbols.hasExtensionPropertyReceiver(property),
                  let owner = symbols.parentSymbol(for: property),
                  let ownerInfo = symbols.symbol(owner), ownerInfo.kind == .class,
                  Array(ownerInfo.fqName.dropLast()) == pkg,
                  owner == variable || types.isNominalSubtypeSymbol(owner, of: variable),
                  let type = symbols.propertyType(for: property),
                  case let .classType(result) = types.kind(of: type),
                  result.classSymbol == pointer, result.nullability == .nonNull,
                  result.args.count == 1, case let .invariant(pointee) = result.args[0],
                  case let .classType(element) = types.kind(of: pointee),
                  element.classSymbol == owner, element.nullability == .nonNull
            else { continue }
            let ownerArguments = types.nominalTypeParameterSymbols(for: owner).map { binder in
                TypeArg.invariant(types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull))))
            }
            guard element.args == ownerArguments else { continue }
            sema.linkedPropertyCompatibilityReplacements[property] = replacement
        }
    }
}
