extension DataFlowSemaPhase {
    /// Source declarations do not carry the synthetic throwing-function flag,
    /// but this bridge has an outThrown ABI channel that must remain visible to
    /// Sema and later lowering passes.
    func patchSourceBackedNativeUnhandledExceptionHookContract(
        symbols: SymbolTable,
        interner: StringInterner,
        bundledIndex: BundledDeclarationIndex
    ) {
        let nativePkg = [
            interner.intern("kotlin"),
            interner.intern("native"),
        ]
        let functionName = interner.intern("processUnhandledException")
        guard bundledIndex.contains(
            ownerFQName: nativePkg,
            name: functionName,
            arity: 1
        ),
        let functionSymbol = symbols.lookup(fqName: nativePkg + [functionName])
        else {
            return
        }
        if symbols.deferUntilAfterImportedShellMaterializes(functionSymbol, work: { [self] in
            patchSourceBackedNativeUnhandledExceptionHookContract(
                symbols: symbols,
                interner: interner,
                bundledIndex: bundledIndex
            )
        }) {
            return
        }
        guard let signature = symbols.functionSignature(for: functionSymbol) else {
            return
        }

        symbols.insertFlags([.throwingFunction], for: functionSymbol)
        guard !signature.canThrow else { return }
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: signature.receiverType,
                parameterTypes: signature.parameterTypes,
                returnType: signature.returnType,
                isSuspend: signature.isSuspend,
                canThrow: true,
                valueParameterSymbols: signature.valueParameterSymbols,
                valueParameterHasDefaultValues: signature.valueParameterHasDefaultValues,
                valueParameterIsVararg: signature.valueParameterIsVararg,
                valueParameterAllowsNonLocalReturn: signature.valueParameterAllowsNonLocalReturn,
                hasStableParameterNames: signature.hasStableParameterNames,
                typeParameterSymbols: signature.typeParameterSymbols,
                reifiedTypeParameterIndices: signature.reifiedTypeParameterIndices,
                typeParameterUpperBounds: signature.typeParameterUpperBounds,
                typeParameterUpperBoundsList: signature.typeParameterUpperBoundsList,
                classTypeParameterCount: signature.classTypeParameterCount
            ),
            for: functionSymbol
        )
    }

    func registerSyntheticNativeByteArrayAccessorStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let nativePkg = ensurePackage(
            path: ["kotlin", "native"],
            symbols: symbols,
            interner: interner
        )
        let index = BundledSyntheticStubRegistration.bundledIndex
        let byteArrayOwner = [interner.intern("kotlin"), interner.intern("ByteArray")]
        // Source extensions are indexed by receiver; imported metadata can
        // also identify the declaration by its package. Keep the synthetic
        // compatibility row only when that declaration is genuinely absent.
        func hasDeclaredAccessor(_ name: String, arity: Int) -> Bool {
            let member = interner.intern(name)
            return index.contains(ownerFQName: byteArrayOwner, name: member, arity: arity)
                || index.contains(ownerFQName: nativePkg, name: member, arity: arity)
        }
        let byteArrayType = syntheticClassType(
            packagePath: ["kotlin"],
            name: "ByteArray",
            symbols: symbols,
            types: types,
            interner: interner
        )

        let accessors: [(name: String, returnType: TypeID, externalLinkName: String, annotations: [MetadataAnnotationRecord])] = [
            ("getByteAt", types.byteType, "kk_native_byteArray_getByteAt", experimentalNativeApiAnnotations()),
            ("getShortAt", types.shortType, "kk_native_byteArray_getShortAt", experimentalNativeApiAnnotations()),
            ("getIntAt", types.intType, "kk_native_byteArray_getIntAt", experimentalNativeApiAnnotations()),
            ("getLongAt", types.longType, "kk_native_byteArray_getLongAt", experimentalNativeApiAnnotations()),
            ("getUByteAt", types.ubyteType, "kk_native_byteArray_getUByteAt", experimentalNativeUnsignedApiAnnotations()),
            ("getUShortAt", types.ushortType, "kk_native_byteArray_getUShortAt", experimentalNativeUnsignedApiAnnotations()),
            ("getUIntAt", types.uintType, "kk_native_byteArray_getUIntAt", experimentalNativeUnsignedApiAnnotations()),
            ("getULongAt", types.ulongType, "kk_native_byteArray_getULongAt", experimentalNativeUnsignedApiAnnotations()),
            ("getCharAt", types.charType, "kk_native_byteArray_getCharAt", experimentalNativeApiAnnotations()),
            ("getFloatAt", types.floatType, "kk_native_byteArray_getFloatAt", experimentalNativeApiAnnotations()),
            ("getDoubleAt", types.doubleType, "kk_native_byteArray_getDoubleAt", experimentalNativeApiAnnotations()),
        ]
        for accessor in accessors where !hasDeclaredAccessor(accessor.name, arity: 1) {
            registerSyntheticNativeTopLevelFunction(
                named: accessor.name,
                packageFQName: nativePkg,
                receiverType: byteArrayType,
                parameters: [(name: "index", type: types.intType)],
                returnType: accessor.returnType,
                annotations: accessor.annotations,
                externalLinkName: accessor.externalLinkName,
                symbols: symbols,
                interner: interner
            )
        }

        let setters: [(name: String, valueType: TypeID, externalLinkName: String, annotations: [MetadataAnnotationRecord])] = [
            ("setByteAt", types.byteType, "kk_native_byteArray_setByteAt", experimentalNativeApiAnnotations()),
            ("setShortAt", types.shortType, "kk_native_byteArray_setShortAt", experimentalNativeApiAnnotations()),
            ("setIntAt", types.intType, "kk_native_byteArray_setIntAt", experimentalNativeApiAnnotations()),
            ("setLongAt", types.longType, "kk_native_byteArray_setLongAt", experimentalNativeApiAnnotations()),
            ("setUByteAt", types.ubyteType, "kk_native_byteArray_setUByteAt", experimentalNativeUnsignedApiAnnotations()),
            ("setUShortAt", types.ushortType, "kk_native_byteArray_setUShortAt", experimentalNativeUnsignedApiAnnotations()),
            ("setUIntAt", types.uintType, "kk_native_byteArray_setUIntAt", experimentalNativeUnsignedApiAnnotations()),
            ("setULongAt", types.ulongType, "kk_native_byteArray_setULongAt", experimentalNativeUnsignedApiAnnotations()),
            ("setCharAt", types.charType, "kk_native_byteArray_setCharAt", experimentalNativeApiAnnotations()),
            ("setFloatAt", types.floatType, "kk_native_byteArray_setFloatAt", experimentalNativeApiAnnotations()),
            ("setDoubleAt", types.doubleType, "kk_native_byteArray_setDoubleAt", experimentalNativeApiAnnotations()),
        ]
        for setter in setters where !hasDeclaredAccessor(setter.name, arity: 2) {
            registerSyntheticNativeTopLevelFunction(
                named: setter.name,
                packageFQName: nativePkg,
                receiverType: byteArrayType,
                parameters: [
                    (name: "index", type: types.intType),
                    (name: "value", type: setter.valueType),
                ],
                returnType: types.unitType,
                annotations: setter.annotations,
                externalLinkName: setter.externalLinkName,
                symbols: symbols,
                interner: interner
            )
        }
    }

    func registerSyntheticNativeIdentityHashCodeStub(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let nativePkg = ensurePackage(
            path: ["kotlin", "native"],
            symbols: symbols,
            interner: interner
        )
        // Source AST indexes extensions by receiver, whereas artifact metadata
        // can use the declaration package for the built-in Any type.
        let index = BundledSyntheticStubRegistration.bundledIndex
        let name = interner.intern("identityHashCode")
        let anyOwner = [interner.intern("kotlin"), interner.intern("Any")]
        guard !index.contains(ownerFQName: anyOwner, name: name, arity: 0),
              !index.contains(ownerFQName: nativePkg, name: name, arity: 0)
        else { return }
        registerSyntheticNativeTopLevelFunction(
            named: "identityHashCode",
            packageFQName: nativePkg,
            receiverType: types.makeNullable(types.anyType),
            parameters: [],
            returnType: types.intType,
            annotations: experimentalNativeApiAnnotations(),
            externalLinkName: "kk_native_identityHashCode",
            symbols: symbols,
            interner: interner
        )
    }
}
