extension DataFlowSemaPhase {
    func registerCInteropPrimitiveVarStubs(
        cinteropPkg: [InternedString],
        cinteropPkgSymbol: SymbolID?,
        cPrimitiveVarSymbol: SymbolID,
        cPointerSymbol: SymbolID,
        nativePtrType: TypeID,
        booleanVarOfSymbol: SymbolID,
        byteVarOfSymbol: SymbolID,
        cPointerVarOfSymbol: SymbolID,
        cStructVarSymbol: SymbolID,
        cEnumVarSymbol: SymbolID,
        cVariableSymbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        // Every variable subtype has the same raw address type and ABI.
        // Unlike ptr (whose CPointer type argument is concrete), rawPtr
        // needs no leaf-specific redeclaration.
        registerCVariableRawPointerProperty(
            ownerSymbol: cVariableSymbol, nativePtrType: nativePtrType,
            symbols: symbols, interner: interner
        )
        // KUU-1375: primitive `*Var` classes subtype `CPrimitiveVar` (which is a
        // `CVariable`) so `alloc<IntVar>()` satisfies its `T : CVariable` bound.
        let primitiveVarKinds: [(name: String, valueType: TypeID, linkPrefix: String)] = [
            (name: "UByteVar", valueType: types.ubyteType, linkPrefix: "kk_cvar_ubyte"),
            (name: "ShortVar", valueType: types.shortType, linkPrefix: "kk_cvar_short"),
            (name: "UShortVar", valueType: types.ushortType, linkPrefix: "kk_cvar_ushort"),
            (name: "IntVar", valueType: types.intType, linkPrefix: "kk_cvar_int"),
            (name: "UIntVar", valueType: types.uintType, linkPrefix: "kk_cvar_uint"),
            (name: "LongVar", valueType: types.longType, linkPrefix: "kk_cvar_long"),
            (name: "ULongVar", valueType: types.ulongType, linkPrefix: "kk_cvar_ulong"),
            (name: "FloatVar", valueType: types.floatType, linkPrefix: "kk_cvar_float"),
            (name: "DoubleVar", valueType: types.doubleType, linkPrefix: "kk_cvar_double"),
        ]
        for (primitiveVar, primitiveValueType, linkPrefix) in primitiveVarKinds {
            let symbol = ensureClassSymbol(
                named: primitiveVar,
                in: cinteropPkg,
                symbols: symbols,
                interner: interner
            )
            if let cinteropPkgSymbol {
                symbols.setParentSymbol(cinteropPkgSymbol, for: symbol)
            }
            let type = types.make(.classType(ClassType(
                classSymbol: symbol,
                args: [],
                nullability: .nonNull
            )))
            symbols.setPropertyType(type, for: symbol)
            symbols.setDirectSupertypes([cPrimitiveVarSymbol], for: symbol)
            types.setNominalDirectSupertypes([cPrimitiveVarSymbol], for: symbol)
            registerRuntimeBackedValuePropertyUnlessOwned(
                ownerSymbol: symbol,
                valueType: primitiveValueType,
                getterLinkName: "\(linkPrefix)_load",
                symbols: symbols,
                interner: interner
            )
            let primitivePtrType = types.make(.classType(ClassType(
                classSymbol: cPointerSymbol,
                args: [.invariant(type)],
                nullability: .nonNull
            )))
            registerAtomicReadOnlyProperty(
                ownerSymbol: symbol,
                propertyName: "ptr",
                valueType: primitivePtrType,
                getterLinkName: "kk_cvar_ptr",
                symbols: symbols,
                interner: interner
            )
        }
        registerRuntimeBackedValuePropertyUnlessOwned(
            ownerSymbol: booleanVarOfSymbol,
            valueType: types.booleanType,
            getterLinkName: "kk_cvar_bool_load",
            symbols: symbols,
            interner: interner
        )
        registerRuntimeBackedValuePropertyUnlessOwned(
            ownerSymbol: byteVarOfSymbol,
            valueType: types.byteType,
            getterLinkName: "kk_cvar_byte_load",
            symbols: symbols,
            interner: interner
        )
        if let cPointerVarOfT = types.nominalTypeParameterSymbols(for: cPointerVarOfSymbol).first {
            let cPointerVarOfTType = types.make(.typeParam(TypeParamType(
                symbol: cPointerVarOfT,
                nullability: .nonNull
            )))
            registerRuntimeBackedValuePropertyUnlessOwned(
                ownerSymbol: cPointerVarOfSymbol,
                valueType: cPointerVarOfTType,
                getterLinkName: "kk_cvar_cpointer_load",
                setterLinkName: "kk_cvar_cpointer_store",
                symbols: symbols,
                interner: interner
            )
        }
        for genericVarSymbol in [booleanVarOfSymbol, byteVarOfSymbol, cPointerVarOfSymbol] {
            guard let tSym = types.nominalTypeParameterSymbols(for: genericVarSymbol).first
            else { continue }
            let tType = types.make(.typeParam(TypeParamType(symbol: tSym, nullability: .nonNull)))
            let genericVarType = types.make(.classType(ClassType(
                classSymbol: genericVarSymbol,
                args: [.invariant(tType)],
                nullability: .nonNull
            )))
            let genericPtrType = types.make(.classType(ClassType(
                classSymbol: cPointerSymbol,
                args: [.invariant(genericVarType)],
                nullability: .nonNull
            )))
            registerAtomicReadOnlyProperty(
                ownerSymbol: genericVarSymbol,
                propertyName: "ptr",
                valueType: genericPtrType,
                getterLinkName: "kk_cvar_ptr",
                symbols: symbols,
                interner: interner
            )
        }
        for aggregateVarSymbol in [cStructVarSymbol, cEnumVarSymbol, cVariableSymbol] {
            guard symbols.symbol(aggregateVarSymbol) != nil else { continue }
            let aggregateVarType = types.make(.classType(ClassType(
                classSymbol: aggregateVarSymbol,
                args: [],
                nullability: .nonNull
            )))
            let aggregatePtrType = types.make(.classType(ClassType(
                classSymbol: cPointerSymbol,
                args: [.invariant(aggregateVarType)],
                nullability: .nonNull
            )))
            registerAtomicReadOnlyProperty(
                ownerSymbol: aggregateVarSymbol,
                propertyName: "ptr",
                valueType: aggregatePtrType,
                getterLinkName: "kk_cvar_ptr",
                symbols: symbols,
                interner: interner
            )
        }
    }

    /// Keep the historical rawPtr slot before the aggregate ptr slots.
    /// An authored external getter supplies its own type and runtime link in
    /// ordinary member header collection; the early anchor is solely the
    /// existing open-owner layout identity, not a second semantic stub.
    func registerCVariableRawPointerProperty(
        ownerSymbol: SymbolID, nativePtrType: TypeID,
        symbols: SymbolTable, interner: StringInterner
    ) {
        guard let owner = symbols.symbol(ownerSymbol) else { return }
        let name = interner.intern("rawPtr")
        let link = "kk_cvar_raw_ptr"
        if BundledSyntheticStubRegistration.bundledIndex.containsSourceLinkedMemberProperty(
            owner: owner.fqName, name: name, link: link
        ) {
            let fqName = owner.fqName + [name]
            if !symbols.lookupAll(fqName: fqName).contains(where: { symbols.symbol($0)?.kind == .property }) {
                let anchor = symbols.define(
                    kind: .property, name: name, fqName: fqName, declSite: nil,
                    visibility: .public, flags: [.synthetic]
                )
                if symbols.symbol(anchor)?.kind == .property {
                    symbols.setParentSymbol(ownerSymbol, for: anchor)
                }
            }
            return
        }
        registerAtomicReadOnlyProperty(
            ownerSymbol: ownerSymbol, propertyName: "rawPtr", valueType: nativePtrType,
            getterLinkName: link, symbols: symbols, interner: interner
        )
    }

    /// Resolve the authored array signatures after type aliases and headers,
    /// rather than requiring an equivalent Kotlin declaration to use the
    /// exact fully qualified spelling of an early syntax key.
    func registerMissingCInteropArrayCValuesFallbacks(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner,
        bundledIndex: BundledDeclarationIndex, sourceManager: SourceManager
    ) {
        let cinteropPkg = ["kotlinx", "cinterop"].map(interner.intern)
        let cValuesOwner = cinteropPkg + [interner.intern("CValues")]
        guard let cValuesSymbol = symbols.lookupNominal(fqName: cValuesOwner) else { return }
        let byteNominal = BundledLinkedNominalType([interner.intern("kotlin"), interner.intern("Byte")])
        let arrayConversions = [
            ("ByteArray", "ByteVarOf", "kk_byteArray_toCValues", [byteNominal], [TypeArg.invariant(types.byteType)]),
            ("UIntArray", "UIntVar", "kk_uIntArray_toCValues", [], []),
            ("ULongArray", "ULongVar", "kk_uLongArray_toCValues", [], []),
            ("UByteArray", "UByteVar", "kk_uByteArray_toCValues", [], []),
        ]
        for (arrayName, elementName, link, nominalArguments, typeArguments) in arrayConversions {
            let elementFQName = cinteropPkg + [interner.intern(elementName)]
            guard let elementSymbol = symbols.lookupNominal(fqName: elementFQName) else { continue }
            let elementType = types.make(.classType(ClassType(
                classSymbol: elementSymbol, args: typeArguments, nullability: .nonNull
            )))
            let receiverType = syntheticClassType(
                packagePath: ["kotlin"], name: arrayName,
                symbols: symbols, types: types, interner: interner
            )
            let resultType = types.make(.classType(ClassType(
                classSymbol: cValuesSymbol, args: [.invariant(elementType)], nullability: .nonNull
            )))
            let signature = BundledLinkedConcreteExtensionSignature(
                packageFQName: cinteropPkg, name: interner.intern("toCValues"),
                receiver: BundledLinkedNominalType([interner.intern("kotlin"), interner.intern(arrayName)]),
                result: BundledLinkedNominalType(
                    cValuesOwner, arguments: [BundledLinkedNominalType(elementFQName, arguments: nominalArguments)]
                ),
                link: link
            )
            registerLinkedConcreteExtensionFallback(
                signature, receiverType: receiverType, resultType: resultType,
                bundledIndex: bundledIndex, symbols: symbols, interner: interner,
                sourceManager: sourceManager
            )
        }
    }

    /// Resolve the four concrete decoder rows after ordinary headers so
    /// imported aliases and equivalent authored source spellings share the
    /// same declaration ownership check as other linked concrete extensions.
    func registerMissingCInteropWideStringFallbacks(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner,
        bundledIndex: BundledDeclarationIndex, sourceManager: SourceManager
    ) {
        let cinteropPkg = ["kotlinx", "cinterop"].map(interner.intern)
        let pointerOwner = cinteropPkg + [interner.intern("CPointer")]
        guard let cPointerSymbol = symbols.lookupNominal(fqName: pointerOwner) else { return }
        let result = BundledLinkedNominalType([interner.intern("kotlin"), interner.intern("String")])
        let decoders = [
            ("toKStringFromUtf32", "IntVar", "kk_cpointer_toKStringFromUtf32"),
            ("toKString", "ShortVar", "kk_cpointer_toKStringFromUtf16"),
            ("toKStringFromUtf16", "UShortVar", "kk_cpointer_toKStringFromUtf16"),
            ("toKString", "UShortVar", "kk_cpointer_toKStringFromUtf16"),
        ]
        for (spelling, elementName, link) in decoders {
            let elementFQName = cinteropPkg + [interner.intern(elementName)]
            guard let elementSymbol = symbols.lookup(fqName: elementFQName) else { continue }
            let elementType = types.make(.classType(ClassType(
                classSymbol: elementSymbol, args: [], nullability: .nonNull
            )))
            let receiverType = types.make(.classType(ClassType(
                classSymbol: cPointerSymbol, args: [.invariant(elementType)], nullability: .nonNull
            )))
            let signature = BundledLinkedConcreteExtensionSignature(
                packageFQName: cinteropPkg, name: interner.intern(spelling),
                receiver: BundledLinkedNominalType(
                    pointerOwner, arguments: [BundledLinkedNominalType(elementFQName)]
                ),
                result: result, link: link
            )
            registerLinkedConcreteExtensionFallback(
                signature, receiverType: receiverType, resultType: types.stringType,
                bundledIndex: bundledIndex, symbols: symbols, interner: interner,
                sourceManager: sourceManager
            )
        }
    }
}
