extension DataFlowSemaPhase {
    func registerCInteropCValuesShapes(
        cinteropPkg: [InternedString],
        cValuesRefSymbol: SymbolID,
        cValueSymbol: SymbolID,
        cValuesSymbol: SymbolID,
        cPointerSymbol: SymbolID,
        cPointedType: TypeID,
        cVariableType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        configureSingleTypeParameterNominal(
            ownerSymbol: cValuesRefSymbol,
            fqName: cinteropPkg + [interner.intern("CValuesRef")],
            parameterName: "T",
            supertype: nil,
            symbols: symbols,
            types: types,
            interner: interner
        )
        symbols.insertFlags([.abstractType], for: cValuesRefSymbol)
        if let cValuesRefTypeParameterSymbol = types.nominalTypeParameterSymbols(for: cValuesRefSymbol).first {
            symbols.setTypeParameterUpperBounds([cPointedType], for: cValuesRefTypeParameterSymbol)
            let cValuesRefTypeParameterType = types.make(.typeParam(TypeParamType(
                symbol: cValuesRefTypeParameterSymbol,
                nullability: .nonNull
            )))
            _ = types.make(.classType(ClassType(
                classSymbol: cValuesRefSymbol,
                args: [.invariant(cValuesRefTypeParameterType)],
                nullability: .nonNull
            )))
            _ = types.make(.classType(ClassType(
                classSymbol: cPointerSymbol,
                args: [.invariant(cValuesRefTypeParameterType)],
                nullability: .nonNull
            )))


        }
        configureSingleTypeParameterNominal(
            ownerSymbol: cValueSymbol,
            fqName: cinteropPkg + [interner.intern("CValue")],
            parameterName: "T",
            supertype: cValuesSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )
        symbols.insertFlags([.abstractType], for: cValueSymbol)
        if let cValueTypeParameterSymbol = types.nominalTypeParameterSymbols(for: cValueSymbol).first {
            symbols.setTypeParameterUpperBounds([cVariableType], for: cValueTypeParameterSymbol)
            let cValueTypeParameterType = types.make(.typeParam(TypeParamType(
                symbol: cValueTypeParameterSymbol,
                nullability: .nonNull
            )))
            _ = types.make(.classType(ClassType(
                classSymbol: cValueSymbol,
                args: [.invariant(cValueTypeParameterType)],
                nullability: .nonNull
            )))

        }
    }

    func registerCInteropVarOfShapes(
        cinteropPkg: [InternedString],
        cPointerVarOfSymbol: SymbolID,
        cFunctionSymbol: SymbolID,
        booleanVarOfSymbol: SymbolID,
        byteVarOfSymbol: SymbolID,
        cVariableSymbol: SymbolID,
        cVariableTypeSymbol: SymbolID,
        cPrimitiveVarSymbol: SymbolID,
        cPointedSymbol: SymbolID,
        cPointerSymbol: SymbolID,
        nativePtrType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        configureSingleTypeParameterNominal(
            ownerSymbol: cPointerVarOfSymbol,
            fqName: cinteropPkg + [interner.intern("CPointerVarOf")],
            parameterName: "T",
            supertype: cVariableSymbol,
            supertypeIsGeneric: false,
            symbols: symbols,
            types: types,
            interner: interner
        )
        if let cPointerVarOfTypeParameterSymbol = types.nominalTypeParameterSymbols(for: cPointerVarOfSymbol).first {
            symbols.setParentSymbol(cPointerVarOfSymbol, for: cPointerVarOfTypeParameterSymbol)
            let cPointerStarType = types.make(.classType(ClassType(
                classSymbol: cPointerSymbol,
                args: [.star],
                nullability: .nonNull
            )))
            symbols.setTypeParameterUpperBounds([cPointerStarType], for: cPointerVarOfTypeParameterSymbol)
            let cPointerVarOfTypeParameterType = types.make(.typeParam(TypeParamType(
                symbol: cPointerVarOfTypeParameterSymbol,
                nullability: .nonNull
            )))
            _ = types.make(.classType(ClassType(
                classSymbol: cPointerVarOfSymbol,
                args: [.invariant(cPointerVarOfTypeParameterType)],
                nullability: .nonNull
            )))

        }
        let cPointerVarOfCompanionName = interner.intern("Companion")
        let cPointerVarOfCompanionFQName = cinteropPkg + [interner.intern("CPointerVarOf"), cPointerVarOfCompanionName]
        let cPointerVarOfCompanionSymbol: SymbolID
        if let existingCompanion = symbols.companionObjectSymbol(for: cPointerVarOfSymbol) {
            cPointerVarOfCompanionSymbol = existingCompanion
        } else if let existing = symbols.lookup(fqName: cPointerVarOfCompanionFQName),
                  symbols.symbol(existing)?.kind == .object
        {
            cPointerVarOfCompanionSymbol = existing
        } else {
            cPointerVarOfCompanionSymbol = symbols.define(
                kind: .object,
                name: cPointerVarOfCompanionName,
                fqName: cPointerVarOfCompanionFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic, .static]
            )
        }
        symbols.setParentSymbol(cPointerVarOfSymbol, for: cPointerVarOfCompanionSymbol)
        symbols.setCompanionObjectSymbol(cPointerVarOfCompanionSymbol, for: cPointerVarOfSymbol)
        let cPointerVarOfCompanionType = types.make(.classType(ClassType(
            classSymbol: cPointerVarOfCompanionSymbol,
            args: [],
            nullability: .nonNull
        )))
        symbols.setPropertyType(cPointerVarOfCompanionType, for: cPointerVarOfCompanionSymbol)
        symbols.setDirectSupertypes([cVariableTypeSymbol], for: cPointerVarOfCompanionSymbol)
        types.setNominalDirectSupertypes([cVariableTypeSymbol], for: cPointerVarOfCompanionSymbol)

        func registerRawPointerNominal(
            _ owner: SymbolID,
            name: String,
            supertype: SymbolID,
            bound: () -> TypeID
        ) {
            self.configureSingleTypeParameterNominal(
                ownerSymbol: owner,
                fqName: cinteropPkg + [interner.intern(name)],
                parameterName: "T",
                supertype: supertype,
                supertypeIsGeneric: false,
                symbols: symbols,
                types: types,
                interner: interner
            )
            guard let parameter = types.nominalTypeParameterSymbols(for: owner).first else { return }
            symbols.setTypeParameterUpperBounds([bound()], for: parameter)
            let parameterType = types.make(.typeParam(TypeParamType(
                symbol: parameter,
                nullability: .nonNull
            )))
            let ownerType = types.make(.classType(ClassType(
                classSymbol: owner,
                args: [.invariant(parameterType)],
                nullability: .nonNull
            )))
            self.registerNativeConcurrentConstructor(
                ownerSymbol: owner,
                ownerType: ownerType,
                parameters: [(name: "rawPtr", type: nativePtrType)],
                defaultValues: [false],
                typeParameterSymbols: [parameter],
                classTypeParameterCount: 1,
                symbols: symbols,
                interner: interner
            )
        }

        registerRawPointerNominal(cFunctionSymbol, name: "CFunction", supertype: cPointedSymbol) {
            types.anyType
        }
        registerRawPointerNominal(booleanVarOfSymbol, name: "BooleanVarOf", supertype: cPrimitiveVarSymbol) {
            types.booleanType
        }
        registerRawPointerNominal(byteVarOfSymbol, name: "ByteVarOf", supertype: cPrimitiveVarSymbol) {
            types.byteType
        }
    }

    func registerCInteropPrimitiveTypeAliases(
        cinteropPkg: [InternedString],
        cinteropPkgSymbol: SymbolID?,
        booleanVarOfSymbol: SymbolID,
        byteVarOfSymbol: SymbolID,
        cValuesSymbol: SymbolID,
        cPointerSymbol: SymbolID,
        cPointedType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> TypeID {
        let booleanVarType = types.make(.classType(ClassType(
            classSymbol: booleanVarOfSymbol,
            args: [.invariant(types.booleanType)],
            nullability: .nonNull
        )))
        registerSyntheticCInteropTypeAlias(
            named: "BooleanVar",
            in: cinteropPkg,
            packageSymbol: cinteropPkgSymbol,
            underlyingType: booleanVarType,
            symbols: symbols,
            interner: interner
        )
        let byteVarType = types.make(.classType(ClassType(
            classSymbol: byteVarOfSymbol,
            args: [.invariant(types.byteType)],
            nullability: .nonNull
        )))
        registerSyntheticCInteropTypeAlias(
            named: "ByteVar",
            in: cinteropPkg,
            packageSymbol: cinteropPkgSymbol,
            underlyingType: byteVarType,
            symbols: symbols,
            interner: interner
        )
        _ = types.make(.classType(ClassType(
            classSymbol: cValuesSymbol,
            args: [.invariant(byteVarType)],
            nullability: .nonNull
        )))

        // NOTE: ByteArray.toKString() with no explicit args is covered by the
        // ByteArray.toKString(startIndex, endIndex, throwOnInvalidSequence) overload
        // (all three parameters have default values).
        // Registering a separate zero-parameter overload here would cause ambiguity
        // when calling bytes.toKString() with no arguments.
        let byteArrayReceiverType = syntheticClassType(
            packagePath: ["kotlin"],
            name: "ByteArray",
            symbols: symbols,
            types: types,
            interner: interner
        )
        let byteArrayToCValuesReturnType = types.make(.classType(ClassType(
            classSymbol: cValuesSymbol,
            args: [.invariant(byteVarType)],
            nullability: .nonNull
        )))
        let byteVarNominal = BundledLinkedNominalType(
            cinteropPkg + [interner.intern("ByteVarOf")],
            arguments: [BundledLinkedNominalType([interner.intern("kotlin"), interner.intern("Byte")])]
        )
        let byteArraySignature = BundledLinkedConcreteExtensionSignature(
            packageFQName: cinteropPkg, name: interner.intern("toCValues"),
            receiver: BundledLinkedNominalType([interner.intern("kotlin"), interner.intern("ByteArray")]),
            result: BundledLinkedNominalType(
                cinteropPkg + [interner.intern("CValues")],
                arguments: [byteVarNominal]
            ),
            link: "kk_byteArray_toCValues"
        )
        // ByteVar is the existing alias for ByteVarOf<Byte>; claim only an
        // exact linked return shape, not an arbitrary same-name extension.
        registerLinkedConcreteExtensionFallback(
            byteArraySignature, receiverType: byteArrayReceiverType,
            resultType: byteArrayToCValuesReturnType,
            bundledIndex: BundledSyntheticStubRegistration.bundledIndex,
            symbols: symbols, interner: interner
        )

        let cOpaquePointerUnderlyingType = types.make(.classType(ClassType(
            classSymbol: cPointerSymbol,
            args: [.out(cPointedType)],
            nullability: .nonNull
        )))
        registerSyntheticCInteropTypeAlias(
            named: "COpaquePointer",
            in: cinteropPkg,
            packageSymbol: cinteropPkgSymbol,
            underlyingType: cOpaquePointerUnderlyingType,
            symbols: symbols,
            interner: interner
        )
        return cOpaquePointerUnderlyingType
    }

    func registerCInteropPointerAliases(
        cinteropPkg: [InternedString],
        cinteropPkgSymbol: SymbolID?,
        cOpaquePointerUnderlyingType: TypeID,
        cPointerVarOfSymbol: SymbolID,
        cPointerSymbol: SymbolID,
        cPointerVarSymbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let cOpaquePointerVarUnderlyingType = types.make(.classType(ClassType(
            classSymbol: cPointerVarOfSymbol,
            args: [.invariant(cOpaquePointerUnderlyingType)],
            nullability: .nonNull
        )))
        registerSyntheticCInteropTypeAlias(
            named: "COpaquePointerVar",
            in: cinteropPkg,
            packageSymbol: cinteropPkgSymbol,
            underlyingType: cOpaquePointerVarUnderlyingType,
            symbols: symbols,
            interner: interner
        )
        // CPointerVar<T> is CPointerVarOf<CPointer<T>>, not a nominal
        // pointer variable of its own. Install the underlying type before
        // validating CPointer's pointee bound in bundled Apple declarations.
        registerSyntheticCInteropSingleTypeParameterTypeAlias(
            named: "CPointerVar",
            in: cinteropPkg,
            packageSymbol: cinteropPkgSymbol,
            parameterName: "T",
            targetSymbol: cPointerVarOfSymbol,
            wrapArgument: { parameter in
                types.make(.classType(ClassType(
                    classSymbol: cPointerSymbol,
                    args: [.invariant(parameter)],
                    nullability: .nonNull
                )))
            },
            symbols: symbols,
            types: types,
            interner: interner
        )
        registerSyntheticCInteropSingleTypeParameterTypeAlias(
            named: "CArrayPointer",
            in: cinteropPkg,
            packageSymbol: cinteropPkgSymbol,
            parameterName: "T",
            targetSymbol: cPointerSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )
        registerSyntheticCInteropSingleTypeParameterTypeAlias(
            named: "CArrayPointerVar",
            in: cinteropPkg,
            packageSymbol: cinteropPkgSymbol,
            parameterName: "T",
            targetSymbol: cPointerVarSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )
    }
}
