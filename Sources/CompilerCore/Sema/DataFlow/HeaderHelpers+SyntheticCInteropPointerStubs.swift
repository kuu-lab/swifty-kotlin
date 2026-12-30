extension DataFlowSemaPhase {
    /// Preserve pointer indexing and conversion without bundled sources or
    /// with old native libraries. Run after headers/imports so a source
    /// declaration suppresses only its matching fallback.
    func registerMissingCInteropPointerFallbacks(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner, sourceManager: SourceManager
    ) {
        let cinteropPkg = ["kotlinx", "cinterop"].map(interner.intern)
        registerMissingCInteropSizeOfFallback(
            cinteropPkg: cinteropPkg, symbols: symbols, types: types, interner: interner
        )
        registerMissingCInteropNativePtrToLongFallback(
            cinteropPkg: cinteropPkg, symbols: symbols, types: types, interner: interner
        )
        guard let pointer = symbols.lookup(fqName: cinteropPkg + [interner.intern("CPointer")]),
              let pointed = symbols.lookup(fqName: cinteropPkg + [interner.intern("CPointed")])
        else { return }
        let pointedType = types.make(.classType(ClassType(classSymbol: pointed, args: [], nullability: .nonNull)))
        registerMissingCInteropReinterpretFallback(
            owner: pointer, pointedType: pointedType, symbols: symbols, types: types,
            interner: interner, sourceManager: sourceManager
        )
        registerMissingCInteropInterpretPointerFallback(
            cinteropPkg: cinteropPkg, pointer: pointer, pointedType: pointedType,
            symbols: symbols, types: types, interner: interner, sourceManager: sourceManager
        )
        let getFQName = cinteropPkg + [interner.intern("get")]
        let existing = symbols.lookupAll(fqName: getFQName)
        for (indexType, suffix) in [(types.intType, []), (types.longType, [interner.intern("$longIndex")])] {
            if existing.contains(where: { symbol in
                // Matching the erased receiver/result shape is insufficient:
                // a narrower CVariable overload cannot supply the general
                // CPointed contract. Retain it as its own ordinary candidate.
                guard symbols.externalLinkName(for: symbol) == "kk_cpointer_get",
                      let declaration = symbols.symbol(symbol),
                      declaration.flags.contains(.operatorFunction),
                      let signature = symbols.functionSignature(for: symbol),
                      signature.parameterTypes == [indexType],
                      signature.typeParameterSymbols.count == 1,
                      signature.typeParameterUpperBoundsList == [[pointedType]],
                      signature.contextReceiverTypes.isEmpty,
                      signature.contextParameterTypes.isEmpty,
                      !signature.isSuspend, !signature.canThrow,
                      let receiver = signature.receiverType,
                      case let .classType(receiverClass) = types.kind(of: receiver),
                      receiverClass.classSymbol == pointer,
                      receiverClass.nullability == .nonNull,
                      receiverClass.args == [.invariant(signature.returnType)],
                      case let .typeParam(result) = types.kind(of: signature.returnType),
                      result.nullability == .nonNull,
                      result.capture == nil
                else { return false }
                return result.symbol == signature.typeParameterSymbols[0]
            }) {
                continue
            }
            let name = interner.intern("T")
            let typeParameterFQName = getFQName + [name] + suffix
            let typeParameter = symbols.lookup(fqName: typeParameterFQName) ?? symbols.define(
                kind: .typeParameter,
                name: name,
                fqName: typeParameterFQName,
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
            symbols.setTypeParameterUpperBounds([pointedType], for: typeParameter)
            let elementType = types.make(.typeParam(TypeParamType(symbol: typeParameter, nullability: .nonNull)))
            let receiver = types.make(.classType(ClassType(
                classSymbol: pointer, args: [.invariant(elementType)], nullability: .nonNull
            )))
            registerSyntheticNativeTopLevelFunction(
                named: "get",
                packageFQName: cinteropPkg,
                receiverType: receiver,
                parameters: [(name: "index", type: indexType)],
                returnType: elementType,
                typeParameterSymbols: [typeParameter],
                typeParameterUpperBoundsList: [[pointedType]],
                externalLinkName: "kk_cpointer_get",
                flags: [.synthetic, .operatorFunction],
                symbols: symbols,
                interner: interner
            )
        }
        registerMissingCInteropPointerToLongFallback(
            cinteropPkg: cinteropPkg, cPointerSymbol: pointer, cPointedType: pointedType,
            symbols: symbols, types: types, interner: interner
        )
    }

    /// The bundled ordinary declaration supplies the reified argument. Only
    /// preserve the synthetic entry point when that exact declaration is
    /// missing, including when lazy imported signatures are materialized.
    private func registerMissingCInteropSizeOfFallback(
        cinteropPkg: [InternedString], symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        guard let variable = symbols.lookupNominal(fqName: cinteropPkg + [interner.intern("CVariable")]) else {
            return
        }
        let cVariableType = types.make(.classType(ClassType(classSymbol: variable, args: [], nullability: .nonNull)))
        let sizeOfName = interner.intern("sizeOf")
        let sizeOfFQName = cinteropPkg + [sizeOfName]
        let link = "kk_cinterop_sizeof"
        guard !symbols.lookupAll(fqName: sizeOfFQName).contains(where: { id in
            guard let symbol = symbols.symbol(id), symbol.kind == .function,
                  symbol.visibility == .public,
                  symbols.externalLinkName(for: id) == link,
                  let signature = symbols.functionSignature(for: id)
            else { return false }
            return signature.receiverType == nil && signature.parameterTypes.isEmpty
                && signature.returnType == types.longType
                && signature.typeParameterSymbols.count == 1
                && signature.typeParameterUpperBoundsList == [[cVariableType]]
                && signature.reifiedTypeParameterIndices == [0]
                && signature.contextReceiverTypes.isEmpty && signature.contextParameterTypes.isEmpty
                && !signature.isSuspend && !signature.canThrow
        }) else { return }
        let parameter = symbols.lookup(fqName: sizeOfFQName + [interner.intern("T")]) ?? symbols.define(
            kind: .typeParameter,
            name: interner.intern("T"),
            fqName: sizeOfFQName + [interner.intern("T")],
            declSite: nil,
            visibility: .private,
            flags: [.synthetic, .reifiedTypeParameter]
        )
        symbols.setTypeParameterUpperBounds([cVariableType], for: parameter)
        registerSyntheticNativeTopLevelFunction(
            named: "sizeOf",
            packageFQName: cinteropPkg,
            receiverType: nil,
            parameters: [],
            returnType: types.longType,
            typeParameterSymbols: [parameter],
            typeParameterUpperBoundsList: [[cVariableType]],
            reifiedTypeParameterIndices: [0],
            externalLinkName: link,
            symbols: symbols,
            interner: interner
        )
    }

    // A reified nominal member carries both its class binder and its distinct
    // method binder. Match the linked source/imported signature after headers
    // rather than decorating an ordinary declaration with bootstrap flags.
    private func registerMissingCInteropReinterpretFallback(
        owner: SymbolID, pointedType: TypeID, symbols: SymbolTable, types: TypeSystem,
        interner: StringInterner, sourceManager: SourceManager
    ) {
        guard let ownerInfo = symbols.symbol(owner),
              let element = types.nominalTypeParameterSymbols(for: owner).first
        else { return }
        let fqName = ownerInfo.fqName + [interner.intern("reinterpret")]
        if symbols.deferWorkUntilImportedMemberMaterializes(at: fqName, work: { [self] in
            registerMissingCInteropReinterpretFallback(
                owner: owner, pointedType: pointedType, symbols: symbols, types: types,
                interner: interner, sourceManager: sourceManager
            )
        }) { return }

        let elementType = types.make(.typeParam(TypeParamType(symbol: element, nullability: .nonNull)))
        let receiver = types.make(.classType(ClassType(
            classSymbol: owner, args: [.invariant(elementType)], nullability: .nonNull
        )))
        let link = "kk_cpointer_reinterpret"
        if symbols.lookupAll(fqName: fqName).contains(where: { candidate in
            guard let declaration = symbols.symbol(candidate),
                  declaration.kind == .function, declaration.visibility == .public,
                  symbols.parentSymbol(for: candidate) == owner,
                  (symbols.isImportedStdlibSymbol(candidate) ||
                    (!declaration.flags.contains(.importedLibrary) &&
                        declaration.declSite.map {
                            sourceManager.hasBundledDeclarationAuthority(for: $0.start.file)
                        } == true)),
                  symbols.externalLinkName(for: candidate) == link,
                  let signature = symbols.functionSignature(for: candidate),
                  signature.receiverType == receiver, signature.parameterTypes.isEmpty,
                  signature.typeParameterSymbols.count == 2,
                  signature.typeParameterSymbols.first == element,
                  signature.classTypeParameterCount == 1,
                  signature.reifiedTypeParameterIndices == [1],
                  signature.typeParameterUpperBoundsList == [[pointedType], [pointedType]],
                  signature.contextReceiverTypes.isEmpty, signature.contextParameterTypes.isEmpty,
                  !signature.isSuspend, !signature.canThrow
            else { return false }
            let resultParameter = types.make(.typeParam(TypeParamType(
                symbol: signature.typeParameterSymbols[1], nullability: .nonNull
            )))
            return signature.returnType == types.make(.classType(ClassType(
                classSymbol: owner, args: [.invariant(resultParameter)], nullability: .nonNull
            )))
        }) { return }

        let name = interner.intern("R")
        let parameter = symbols.define(
            kind: .typeParameter, name: name, fqName: fqName + [name],
            declSite: nil, visibility: .private, flags: [.synthetic, .reifiedTypeParameter]
        )
        symbols.setTypeParameterUpperBounds([pointedType], for: parameter)
        let resultParameter = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
        let result = types.make(.classType(ClassType(
            classSymbol: owner, args: [.invariant(resultParameter)], nullability: .nonNull
        )))
        registerSyntheticNativeMemberFunction(
            named: "reinterpret", ownerSymbol: owner, receiverType: receiver,
            parameters: [], returnType: result, typeParameterSymbols: [element, parameter],
            typeParameterUpperBoundsList: [[pointedType], [pointedType]], classTypeParameterCount: 1,
            reifiedTypeParameterIndices: [1], externalLinkName: link,
            symbols: symbols, interner: interner
        )
    }

    /// The existing compiler ABI requires the concrete pointee type token.
    /// Preserve its historical non-null/rawPtr signature when the bundled
    /// ordinary declaration (or an exact old stdlib declaration) is absent.
    private func registerMissingCInteropInterpretPointerFallback(
        cinteropPkg: [InternedString], pointer: SymbolID, pointedType: TypeID,
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner, sourceManager: SourceManager
    ) {
        guard let nativePtr = symbols.lookupNominal(fqName: cinteropPkg + [interner.intern("NativePtr")])
        else { return }
        let nativePtrType = types.make(.classType(ClassType(classSymbol: nativePtr, args: [], nullability: .nonNull)))
        let fqName = cinteropPkg + [interner.intern("interpretCPointer")]
        let link = "kk_interpret_cpointer"
        let rawName = interner.intern("rawPtr")
        guard !symbols.lookupAll(fqName: fqName).contains(where: { id in
            guard let declaration = symbols.symbol(id), declaration.kind == .function,
                  declaration.visibility == .public,
                  (symbols.isImportedStdlibSymbol(id) ||
                      (!declaration.flags.contains(.importedLibrary) && declaration.declSite.map {
                          sourceManager.hasBundledDeclarationAuthority(for: $0.start.file)
                      } == true)),
                  symbols.externalLinkName(for: id) == link,
                  let sig = symbols.functionSignature(for: id),
                  sig.receiverType == nil, sig.parameterTypes == [nativePtrType],
                  sig.hasStableParameterNames, sig.valueParameterSymbols.count == 1,
                  let raw = sig.valueParameterSymbols.first, symbols.symbol(raw)?.name == rawName,
                  !sig.valueParameterHasDefaultValues.contains(true), !sig.valueParameterIsVararg.contains(true),
                  sig.classTypeParameterCount == 0, sig.typeParameterSymbols.count == 1,
                  sig.typeParameterUpperBoundsList == [[pointedType]], sig.reifiedTypeParameterIndices == [0],
                  sig.contextReceiverTypes.isEmpty, sig.contextParameterTypes.isEmpty,
                  !sig.isSuspend, !sig.canThrow,
                  case let .classType(result) = types.kind(of: sig.returnType),
                  result.classSymbol == pointer, result.nullability == .nonNull,
                  result.args.count == 1, case let .invariant(element) = result.args[0],
                  case let .typeParam(parameter) = types.kind(of: element),
                  parameter.symbol == sig.typeParameterSymbols[0], parameter.nullability == .nonNull,
                  parameter.capture == nil
            else { return false }
            return true
        }) else { return }
        let tName = interner.intern("T")
        let originalBinder = fqName + [tName]
        // A different ordinary overload may own its own T at the historical
        // binder name. Never adopt or rewrite that declaration's parameter.
        let binderFQName = symbols.lookupAll(fqName: originalBinder).isEmpty
            ? originalBinder : fqName + [interner.intern("$compat"), tName]
        let binder = symbols.define(kind: .typeParameter, name: tName, fqName: binderFQName,
            declSite: nil, visibility: .private, flags: [.synthetic, .reifiedTypeParameter])
        symbols.setTypeParameterUpperBounds([pointedType], for: binder)
        let element = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
        let result = types.make(.classType(ClassType(classSymbol: pointer,
            args: [.invariant(element)], nullability: .nonNull)))
        registerSyntheticNativeTopLevelFunction(
            named: "interpretCPointer", packageFQName: cinteropPkg, receiverType: nil,
            parameters: [(name: "rawPtr", type: nativePtrType)], returnType: result,
            typeParameterSymbols: [binder], typeParameterUpperBoundsList: [[pointedType]],
            reifiedTypeParameterIndices: [0], externalLinkName: link,
            reuseOnlyMatchingSyntheticFallback: true, symbols: symbols, interner: interner
        )
    }

    /// The ordinary linked NativePtr member owns this conversion when its
    /// header or imported signature exists. Preserve older/bare handle support.
    private func registerMissingCInteropNativePtrToLongFallback(
        cinteropPkg: [InternedString], symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        let ownerFQName = cinteropPkg + [interner.intern("NativePtr")]
        guard let owner = symbols.lookupNominal(fqName: ownerFQName) else { return }
        let receiver = types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let link = "kk_native_ptr_toLong"
        guard !symbols.lookupAll(fqName: ownerFQName + [interner.intern("toLong")]).contains(where: { id in
            guard let signature = symbols.functionSignature(for: id),
                  symbols.parentSymbol(for: id) == owner,
                  symbols.externalLinkName(for: id) == link
            else { return false }
            return signature.receiverType == receiver && signature.parameterTypes.isEmpty
                && signature.returnType == types.longType && signature.typeParameterSymbols.isEmpty
                && signature.contextReceiverTypes.isEmpty && signature.contextParameterTypes.isEmpty
                && !signature.isSuspend && !signature.canThrow
        }) else { return }
        registerSyntheticNativeMemberFunction(
            named: "toLong", ownerSymbol: owner, receiverType: receiver,
            parameters: [], returnType: types.longType, externalLinkName: link,
            symbols: symbols, interner: interner
        )
    }

    private func registerMissingCInteropPointerToLongFallback(
        cinteropPkg: [InternedString],
        cPointerSymbol: SymbolID,
        cPointedType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        // Preserve the no-stdlib/older-library contract without registering
        // a second declaration when the normal CInterop source is present.
        let toLongFQName = cinteropPkg + [interner.intern("toLong")]
        if symbols.lookupAll(fqName: toLongFQName).contains(where: { candidate in
            guard symbols.externalLinkName(for: candidate) == "kk_cpointer_toLong",
                  let signature = symbols.functionSignature(for: candidate),
                  signature.parameterTypes.isEmpty, signature.returnType == types.longType,
                  signature.typeParameterSymbols.count == 1,
                  signature.classTypeParameterCount == 0,
                  signature.typeParameterUpperBoundsList == [[cPointedType]],
                  signature.contextReceiverTypes.isEmpty, signature.contextParameterTypes.isEmpty,
                  signature.reifiedTypeParameterIndices.isEmpty,
                  !signature.isSuspend, !signature.canThrow,
                  let parameter = signature.typeParameterSymbols.first,
                  let receiver = signature.receiverType,
                  case let .classType(receiverClass) = types.kind(of: receiver),
                  receiverClass.classSymbol == cPointerSymbol,
                  receiverClass.nullability == .nullable,
                  receiverClass.args.count == 1,
                  case let .invariant(element) = receiverClass.args[0],
                  case let .typeParam(receiverParameter) = types.kind(of: element)
            else { return false }
            return receiverParameter.symbol == parameter
                && receiverParameter.nullability == .nonNull && receiverParameter.capture == nil
        }) { return }
        let pointerToLongFunctionName = interner.intern("toLong")
        let pointerToLongFunctionFQName = cinteropPkg + [pointerToLongFunctionName]
        let pointerToLongTypeParameterName = interner.intern("T")
        let pointerToLongTypeParameterFQName = pointerToLongFunctionFQName + [pointerToLongTypeParameterName]
        let pointerToLongTypeParameterSymbol: SymbolID = if let existing = symbols.lookup(
            fqName: pointerToLongTypeParameterFQName
        ) {
            existing
        } else {
            symbols.define(
                kind: .typeParameter,
                name: pointerToLongTypeParameterName,
                fqName: pointerToLongTypeParameterFQName,
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
        }
        symbols.insertFlags([.synthetic], for: pointerToLongTypeParameterSymbol)
        symbols.setTypeParameterUpperBounds([cPointedType], for: pointerToLongTypeParameterSymbol)
        let pointerToLongTypeParameterType = types.make(.typeParam(TypeParamType(
            symbol: pointerToLongTypeParameterSymbol,
            nullability: .nonNull
        )))
        let pointerToLongNullableReceiverType = types.make(.classType(ClassType(
            classSymbol: cPointerSymbol,
            args: [.invariant(pointerToLongTypeParameterType)],
            nullability: .nullable
        )))
        registerSyntheticNativeTopLevelFunction(
            named: "toLong",
            packageFQName: cinteropPkg,
            receiverType: pointerToLongNullableReceiverType,
            parameters: [],
            returnType: types.longType,
            typeParameterSymbols: [pointerToLongTypeParameterSymbol],
            typeParameterUpperBoundsList: [[cPointedType]],
            externalLinkName: "kk_cpointer_toLong",
            flags: [.synthetic, .inlineFunction],
            symbols: symbols,
            interner: interner
        )
    }

    func registerCInteropCPointerMembers(
        cinteropPkg: [InternedString],
        cPointerSymbol: SymbolID,
        cPointedType: TypeID,
        byteVarOfSymbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> TypeID {
        configureSingleTypeParameterNominal(
            ownerSymbol: cPointerSymbol,
            fqName: cinteropPkg + [interner.intern("CPointer")],
            parameterName: "T",
            supertype: nil,
            symbols: symbols,
            types: types,
            interner: interner
        )
        var cPointerElementType = cPointedType
        if let cPointerTypeParameter = types.nominalTypeParameterSymbols(for: cPointerSymbol).first {
            symbols.setTypeParameterUpperBounds([cPointedType], for: cPointerTypeParameter)
            cPointerElementType = types.make(.typeParam(TypeParamType(
                symbol: cPointerTypeParameter,
                nullability: .nonNull
            )))
        }
        let cPointerStarType = types.make(.classType(ClassType(
            classSymbol: cPointerSymbol,
            args: [.star],
            nullability: .nonNull
        )))

        let pointedOwner = cinteropPkg + [interner.intern("CPointer")]
        let pointedName = interner.intern("pointed")
        let pointedLink = "kk_cpointer_pointed"
        if !BundledSyntheticStubRegistration.bundledIndex.containsSourceLinkedMemberProperty(
            owner: pointedOwner, name: pointedName, link: pointedLink
        ), !symbols.lookupAll(fqName: pointedOwner + [pointedName]).contains(where: { property in
            guard let declaration = symbols.symbol(property),
                  declaration.kind == .property, declaration.visibility == .public,
                  !declaration.flags.contains(.mutable), symbols.isImportedStdlibSymbol(property),
                  symbols.parentSymbol(for: property) == cPointerSymbol,
                  symbols.externalLinkName(for: property) == pointedLink
            else { return false }
            return symbols.propertyType(for: property) == cPointerElementType
        }) {
            registerAtomicReadOnlyProperty(
                ownerSymbol: cPointerSymbol, propertyName: "pointed",
                valueType: cPointerElementType, getterLinkName: pointedLink,
                symbols: symbols, interner: interner
            )
        }

        // Match the authored alias spelling in the source index and the
        // expanded ByteVarOf<Byte> receiver in imported metadata.
        let byteVarType = types.make(.classType(ClassType(
            classSymbol: byteVarOfSymbol,
            args: [.invariant(types.byteType)],
            nullability: .nonNull
        )))
        let receiverType = types.make(.classType(ClassType(
            classSymbol: cPointerSymbol,
            args: [.invariant(byteVarType)],
            nullability: .nonNull
        )))
        registerLinkedConcreteExtensionFallback(
            BundledLinkedConcreteExtensionSignature(
                packageFQName: cinteropPkg,
                name: interner.intern("toKString"),
                receiver: BundledLinkedNominalType(
                    cinteropPkg + [interner.intern("CPointer")],
                    arguments: [BundledLinkedNominalType(cinteropPkg + [interner.intern("ByteVar")])]
                ),
                result: BundledLinkedNominalType([interner.intern("kotlin"), interner.intern("String")]),
                link: "kk_cpointer_toKString"
            ),
            receiverType: receiverType,
            resultType: types.stringType,
            bundledIndex: BundledSyntheticStubRegistration.bundledIndex,
            symbols: symbols,
            interner: interner
        )
        return cPointerStarType
    }

    func registerMissingCInteropNativeNullPointerFallback(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let cinteropPkg = ["kotlinx", "cinterop"].map(interner.intern)
        guard let nativePtr = symbols.lookup(fqName: cinteropPkg + [interner.intern("NativePtr")])
        else { return }
        let nativePtrType = types.make(.classType(ClassType(classSymbol: nativePtr, nullability: .nonNull)))
        let name = interner.intern("nativeNullPtr")
        let link = "kk_native_null_ptr"
        guard !symbols.lookupAll(fqName: cinteropPkg + [name]).contains(where: { symbol in
            guard symbols.externalLinkName(for: symbol) == link,
                  let signature = symbols.functionSignature(for: symbol)
            else { return false }
            return signature.receiverType == nil && signature.parameterTypes.isEmpty
                && signature.returnType == nativePtrType && signature.typeParameterSymbols.isEmpty
        }) else { return }

        // Older/no-stdlib clients still have the same zero-argument NativePtr
        // contract; do not create a second declaration beside a bundled one.
        registerSyntheticNativeTopLevelFunction(
            named: "nativeNullPtr", packageFQName: cinteropPkg, receiverType: nil,
            parameters: [], returnType: nativePtrType, externalLinkName: link,
            symbols: symbols, interner: interner
        )
    }

    func registerCInteropPointerUtilityFunctions(
        cinteropPkg: [InternedString],
        nativePtrType: TypeID,
        cVariableType: TypeID,
        cPointedType: TypeID,
        cPointerSymbol: SymbolID,
        byteVarOfSymbol: SymbolID,
        memScopeSymbol: SymbolID,
        cValuesSymbol: SymbolID,
        nativePlacementType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let alignOfName = interner.intern("alignOf")
        let alignOfFQName = cinteropPkg + [alignOfName]
        let alignOfT: SymbolID = if let existing = symbols.lookup(fqName: alignOfFQName + [interner.intern("T")]) {
            existing
        } else {
            symbols.define(
                kind: .typeParameter,
                name: interner.intern("T"),
                fqName: alignOfFQName + [interner.intern("T")],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic, .reifiedTypeParameter]
            )
        }
        symbols.setTypeParameterUpperBounds([cVariableType], for: alignOfT)
        registerSyntheticNativeTopLevelFunction(
            named: "alignOf",
            packageFQName: cinteropPkg,
            receiverType: nil,
            parameters: [],
            returnType: types.longType,
            typeParameterSymbols: [alignOfT],
            typeParameterUpperBoundsList: [[cVariableType]],
            reifiedTypeParameterIndices: [0],
            externalLinkName: "kk_cinterop_alignof",
            symbols: symbols,
            interner: interner
        )
        let longToCPointerName = interner.intern("toCPointer")
        let longToCPointerFQName = cinteropPkg + [longToCPointerName]
        let longToCPointerT: SymbolID = if let existing = symbols.lookup(fqName: longToCPointerFQName + [interner.intern("T")]) {
            existing
        } else {
            symbols.define(
                kind: .typeParameter,
                name: interner.intern("T"),
                fqName: longToCPointerFQName + [interner.intern("T")],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
        }
        symbols.setTypeParameterUpperBounds([cPointedType], for: longToCPointerT)
        let longToCPointerTType = types.make(.typeParam(TypeParamType(
            symbol: longToCPointerT,
            nullability: .nonNull
        )))
        let longToCPointerReturnType = types.make(.classType(ClassType(
            classSymbol: cPointerSymbol,
            args: [.invariant(longToCPointerTType)],
            nullability: .nullable
        )))
        registerSyntheticNativeTopLevelFunction(
            named: "toCPointer",
            packageFQName: cinteropPkg,
            receiverType: types.longType,
            parameters: [],
            returnType: longToCPointerReturnType,
            typeParameterSymbols: [longToCPointerT],
            typeParameterUpperBoundsList: [[cPointedType]],
            externalLinkName: "kk_long_to_cpointer",
            flags: [.synthetic, .inlineFunction],
            symbols: symbols,
            interner: interner
        )
        // Member extension on MemScope so `s.cstr` inside memScoped picks the
        // arena-allocated UTF-8 buffer.
        // ByteVar is a typealias for ByteVarOf<Byte>; build the arg on the
        // concrete nominal so bound checks and member lookups resolve.
        do {
            let byteVarForCstr = types.make(.classType(ClassType(
                classSymbol: byteVarOfSymbol,
                args: [.invariant(types.byteType)],
                nullability: .nonNull
            )))
            let cstrReturnType = types.make(.classType(ClassType(
                classSymbol: cPointerSymbol,
                args: [.invariant(byteVarForCstr)],
                nullability: .nonNull
            )))
            let cstrPropertyName = interner.intern("cstr")
            let cstrPropertyFQName = cinteropPkg + [interner.intern("MemScope"), cstrPropertyName]
            if !symbols.lookupAll(fqName: cstrPropertyFQName).contains(where: { symbols.symbol($0)?.kind == .property }) {
                let cstrPropertySymbol = symbols.define(
                    kind: .property,
                    name: cstrPropertyName,
                    fqName: cstrPropertyFQName,
                    declSite: nil,
                    visibility: .public,
                    flags: [.synthetic, .memberExtension]
                )
                symbols.setParentSymbol(memScopeSymbol, for: cstrPropertySymbol)
                symbols.setExtensionPropertyReceiverType(types.stringType, for: cstrPropertySymbol)
                symbols.setPropertyType(cstrReturnType, for: cstrPropertySymbol)
                symbols.setExternalLinkName("kk_string_to_cptr", for: cstrPropertySymbol)
                let cstrGetterName = interner.intern("$get")
                let cstrGetterSymbol = symbols.define(
                    kind: .function,
                    name: cstrGetterName,
                    fqName: cstrPropertyFQName + [cstrGetterName],
                    declSite: nil,
                    visibility: .public,
                    flags: [.synthetic]
                )
                symbols.setParentSymbol(cstrPropertySymbol, for: cstrGetterSymbol)
                symbols.setFunctionSignature(
                    FunctionSignature(
                        receiverType: types.stringType,
                        parameterTypes: [],
                        returnType: cstrReturnType
                    ),
                    for: cstrGetterSymbol
                )
                symbols.setExternalLinkName("kk_string_to_cptr", for: cstrGetterSymbol)
                symbols.setExtensionPropertyGetterAccessor(cstrGetterSymbol, for: cstrPropertySymbol)
                symbols.setAccessorOwnerProperty(cstrPropertySymbol, for: cstrGetterSymbol)
            }
        }
        configureSingleTypeParameterNominal(
            ownerSymbol: cValuesSymbol,
            fqName: cinteropPkg + [interner.intern("CValues")],
            parameterName: "T",
            supertype: nil,
            symbols: symbols,
            types: types,
            interner: interner
        )
        if let cValuesT = types.nominalTypeParameterSymbols(for: cValuesSymbol).first {
            let cValuesTType = types.make(.typeParam(TypeParamType(
                symbol: cValuesT,
                nullability: .nonNull
            )))
            let cValuesGenericType = types.make(.classType(ClassType(
                classSymbol: cValuesSymbol,
                args: [.invariant(cValuesTType)],
                nullability: .nonNull
            )))
            let getPointerReturnType = types.make(.classType(ClassType(
                classSymbol: cPointerSymbol,
                args: [.invariant(cValuesTType)],
                nullability: .nonNull
            )))
            registerSyntheticNativeMemberFunction(
                named: "getPointer",
                ownerSymbol: cValuesSymbol,
                receiverType: cValuesGenericType,
                parameters: [(name: "scope", type: nativePlacementType)],
                returnType: getPointerReturnType,
                typeParameterSymbols: [cValuesT],
                classTypeParameterCount: 1,
                externalLinkName: "kk_cvalues_get_pointer",
                symbols: symbols,
                interner: interner
            )
        }
    }
}
