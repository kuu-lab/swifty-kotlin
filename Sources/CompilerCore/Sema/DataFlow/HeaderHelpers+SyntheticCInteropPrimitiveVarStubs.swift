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
            registerAtomicReadOnlyProperty(
                ownerSymbol: symbol,
                propertyName: "rawPtr",
                valueType: nativePtrType,
                getterLinkName: "kk_cvar_raw_ptr",
                symbols: symbols,
                interner: interner
            )
        }
        registerAtomicValueProperty(
            ownerSymbol: booleanVarOfSymbol,
            valueType: types.booleanType,
            getterLinkName: "kk_cvar_bool_load",
            symbols: symbols,
            interner: interner
        )
        registerAtomicValueProperty(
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
            registerAtomicReadOnlyProperty(
                ownerSymbol: genericVarSymbol,
                propertyName: "rawPtr",
                valueType: nativePtrType,
                getterLinkName: "kk_cvar_raw_ptr",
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
            registerAtomicReadOnlyProperty(
                ownerSymbol: aggregateVarSymbol,
                propertyName: "rawPtr",
                valueType: nativePtrType,
                getterLinkName: "kk_cvar_raw_ptr",
                symbols: symbols,
                interner: interner
            )
        }
    }

    func registerCInteropUnsignedVarStubs(
        cinteropPkg: [InternedString],
        cValuesSymbol: SymbolID,
        cPointerSymbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        // Bundled linked declarations own these complete array/result
        // signatures. Keep bootstrap fallbacks only for missing declarations.
        let index = BundledSyntheticStubRegistration.bundledIndex
        let cValuesOwner = cinteropPkg + [interner.intern("CValues")]
        let arrayConversions = [
            ("UIntArray", "UIntVar", "kk_uIntArray_toCValues"),
            ("ULongArray", "ULongVar", "kk_uLongArray_toCValues"),
            ("UByteArray", "UByteVar", "kk_uByteArray_toCValues"),
        ]
        for (arrayName, elementName, link) in arrayConversions {
            let elementFQName = cinteropPkg + [interner.intern(elementName)]
            guard let elementSymbol = symbols.lookup(fqName: elementFQName) else { continue }
            let elementType = types.make(.classType(ClassType(
                classSymbol: elementSymbol, args: [], nullability: .nonNull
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
                    cValuesOwner, arguments: [BundledLinkedNominalType(elementFQName)]
                ),
                link: link
            )
            registerLinkedConcreteExtensionFallback(
                signature, receiverType: receiverType, resultType: resultType,
                bundledIndex: index, symbols: symbols, interner: interner
            )
        }
        // Explicit signatures distinguish concrete CPointer overloads even
        // before the imported metadata has materialized.
        let decoderIndex = BundledSyntheticStubRegistration.bundledIndex
        let pointerOwner = cinteropPkg + [interner.intern("CPointer")]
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
                bundledIndex: decoderIndex, symbols: symbols, interner: interner
            )
        }
    }
}
