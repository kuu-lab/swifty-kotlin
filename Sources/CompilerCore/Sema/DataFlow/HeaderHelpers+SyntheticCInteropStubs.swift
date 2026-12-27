extension DataFlowSemaPhase {
    func registerSyntheticCInteropStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let cinteropPkg = ensurePackage(
            path: ["kotlinx", "cinterop"],
            symbols: symbols,
            interner: interner
        )
        let cinteropPkgSymbol = symbols.lookup(fqName: cinteropPkg)

        let experimentalForeignApiSymbol = ensureAnnotationClassSymbol(
            named: "ExperimentalForeignApi",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        if let cinteropPkgSymbol {
            symbols.setParentSymbol(cinteropPkgSymbol, for: experimentalForeignApiSymbol)
        }
        appendStandardAnnotationMetadata(
            to: experimentalForeignApiSymbol,
            targets: [
                "AnnotationTarget.CLASS",
                "AnnotationTarget.ANNOTATION_CLASS",
                "AnnotationTarget.PROPERTY",
                "AnnotationTarget.FIELD",
                "AnnotationTarget.LOCAL_VARIABLE",
                "AnnotationTarget.VALUE_PARAMETER",
                "AnnotationTarget.CONSTRUCTOR",
                "AnnotationTarget.FUNCTION",
                "AnnotationTarget.PROPERTY_GETTER",
                "AnnotationTarget.PROPERTY_SETTER",
                "AnnotationTarget.TYPEALIAS",
            ],
            retention: "AnnotationRetention.BINARY",
            symbols: symbols
        )

        let nativePointedSymbol = ensureClassSymbol(
            named: "NativePointed",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cPointedSymbol = ensureClassSymbol(
            named: "CPointed",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cVariableSymbol = ensureClassSymbol(
            named: "CVariable",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cVariableTypeSymbol = ensureClassSymbol(
            named: "Type",
            in: cinteropPkg + [interner.intern("CVariable")],
            symbols: symbols,
            interner: interner
        )
        let cPrimitiveVarSymbol = ensureClassSymbol(
            named: "CPrimitiveVar",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cPrimitiveVarTypeSymbol = ensureClassSymbol(
            named: "Type",
            in: cinteropPkg + [interner.intern("CPrimitiveVar")],
            symbols: symbols,
            interner: interner
        )
        let cStructVarSymbol = ensureClassSymbol(
            named: "CStructVar",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cStructVarTypeSymbol = ensureClassSymbol(
            named: "Type",
            in: cinteropPkg + [interner.intern("CStructVar")],
            symbols: symbols,
            interner: interner
        )
        let cEnumSymbol = ensureInterfaceSymbol(
            named: "CEnum",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cEnumVarSymbol = ensureClassSymbol(
            named: "CEnumVar",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cFunctionSymbol = ensureClassSymbol(
            named: "CFunction",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cOpaqueSymbol = ensureClassSymbol(
            named: "COpaque",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let nativePtrSymbol = ensureClassSymbol(
            named: "NativePtr",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let nativePlacementSymbol = ensureInterfaceSymbol(
            named: "NativePlacement",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let nativeFreeablePlacementSymbol = ensureInterfaceSymbol(
            named: "NativeFreeablePlacement",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let deferScopeSymbol = ensureClassSymbol(
            named: "DeferScope",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let autofreeScopeSymbol = ensureClassSymbol(
            named: "AutofreeScope",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let arenaBaseSymbol = ensureClassSymbol(
            named: "ArenaBase",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let arenaSymbol = ensureClassSymbol(
            named: "Arena",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let memScopeSymbol = ensureClassSymbol(
            named: "MemScope",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cValuesRefSymbol = ensureClassSymbol(
            named: "CValuesRef",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cValueSymbol = ensureClassSymbol(
            named: "CValue",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cValuesSymbol = ensureClassSymbol(
            named: "CValues",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let pinnedSymbol = ensureClassSymbol(
            named: "Pinned",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cPointerSymbol = ensureClassSymbol(
            named: "CPointer",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cPointerVarSymbol = ensureSyntheticCInteropTypeAliasSymbol(
            named: "CPointerVar",
            in: cinteropPkg,
            packageSymbol: cinteropPkgSymbol,
            symbols: symbols,
            interner: interner
        ) ?? ensureClassSymbol(
            named: "CPointerVar",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let cPointerVarOfSymbol = ensureClassSymbol(
            named: "CPointerVarOf",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let booleanVarOfSymbol = ensureClassSymbol(
            named: "BooleanVarOf",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let byteVarOfSymbol = ensureClassSymbol(
            named: "ByteVarOf",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )
        let vector128Symbol = ensureClassSymbol(
            named: "Vector128",
            in: cinteropPkg,
            symbols: symbols,
            interner: interner
        )

        for symbol in [
            nativePointedSymbol,
            cPointedSymbol,
            cVariableSymbol,
            cPrimitiveVarSymbol,
            cStructVarSymbol,
            cEnumSymbol,
            cEnumVarSymbol,
            cFunctionSymbol,
            cOpaqueSymbol,
            nativePtrSymbol,
            nativePlacementSymbol,
            nativeFreeablePlacementSymbol,
            deferScopeSymbol,
            autofreeScopeSymbol,
            arenaBaseSymbol,
            arenaSymbol,
            memScopeSymbol,
            cValuesRefSymbol,
            cValueSymbol,
            cValuesSymbol,
            pinnedSymbol,
            cPointerSymbol,
            cPointerVarSymbol,
            cPointerVarOfSymbol,
            booleanVarOfSymbol,
            byteVarOfSymbol,
            vector128Symbol,
        ] {
            if let cinteropPkgSymbol {
                symbols.setParentSymbol(cinteropPkgSymbol, for: symbol)
            }
        }
        symbols.setParentSymbol(cVariableSymbol, for: cVariableTypeSymbol)
        symbols.setParentSymbol(cPrimitiveVarSymbol, for: cPrimitiveVarTypeSymbol)
        symbols.setParentSymbol(cStructVarSymbol, for: cStructVarTypeSymbol)

        func configureNominal(
            _ symbol: SymbolID,
            flags: SymbolFlags? = nil,
            supertypes: [SymbolID]? = nil
        ) -> TypeID {
            let type = types.make(.classType(ClassType(
                classSymbol: symbol,
                args: [],
                nullability: .nonNull
            )))
            symbols.setPropertyType(type, for: symbol)
            if let flags {
                symbols.insertFlags(flags, for: symbol)
            }
            if let supertypes {
                symbols.setDirectSupertypes(supertypes, for: symbol)
                types.setNominalDirectSupertypes(supertypes, for: symbol)
            }
            return type
        }

        let nativePointedType = configureNominal(nativePointedSymbol)

        let cPointedType = configureNominal(cPointedSymbol, flags: [.abstractType], supertypes: [nativePointedSymbol])

        let cVariableType = configureNominal(cVariableSymbol, flags: [.abstractType], supertypes: [cPointedSymbol])

        let cVariableTypeClassType = configureNominal(cVariableTypeSymbol, flags: [.openType])
        appendMetadataAnnotations(
            [
                MetadataAnnotationRecord(
                    annotationFQName: "kotlin.Deprecated",
                    arguments: ["message = \"Use sizeOf<T>() or alignOf<T>() instead.\""]
                ),
            ],
            to: cVariableTypeSymbol,
            symbols: symbols
        )

        let cPrimitiveVarType = configureNominal(
            cPrimitiveVarSymbol,
            flags: [.sealedType, .abstractType, .openType],
            supertypes: [cVariableSymbol]
        )

        let cPrimitiveVarTypeClassType = configureNominal(
            cPrimitiveVarTypeSymbol,
            flags: [.openType],
            supertypes: [cVariableTypeSymbol]
        )

        let cStructVarType = configureNominal(
            cStructVarSymbol,
            flags: [.abstractType, .openType],
            supertypes: [cVariableSymbol]
        )

        let cStructVarTypeClassType = configureNominal(
            cStructVarTypeSymbol,
            flags: [.openType],
            supertypes: [cVariableTypeSymbol]
        )

        let cEnumType = configureNominal(cEnumSymbol)
        if !symbols.isSourceBackedSymbol(cEnumSymbol) {
            appendMetadataAnnotations(deprecatedCEnumAnnotations(), to: cEnumSymbol, symbols: symbols)
        }


        let cEnumVarType = configureNominal(cEnumVarSymbol, flags: [.abstractType], supertypes: [cPrimitiveVarSymbol])

        let cOpaqueType = configureNominal(cOpaqueSymbol, flags: [.abstractType], supertypes: [cPointedSymbol])

        let nativePtrType = configureNominal(nativePtrSymbol)

        let vector128Type = configureNominal(vector128Symbol)













        let nativePlacementType = configureNominal(nativePlacementSymbol)


        let nativeFreeablePlacementType = configureNominal(
            nativeFreeablePlacementSymbol,
            supertypes: [nativePlacementSymbol]
        )



        let deferScopeType = configureNominal(deferScopeSymbol, flags: [.openType])

        let autofreeScopeType = configureNominal(
            autofreeScopeSymbol,
            flags: [.abstractType],
            supertypes: [deferScopeSymbol, nativePlacementSymbol]
        )

        let arenaBaseType = configureNominal(arenaBaseSymbol, flags: [.openType], supertypes: [autofreeScopeSymbol])

        let arenaType = configureNominal(arenaSymbol, supertypes: [arenaBaseSymbol])

        let memScopeType = configureNominal(memScopeSymbol, supertypes: [arenaBaseSymbol])

        registerCInteropMemScopedStub(
            cinteropPkg: cinteropPkg,
            memScopeType: memScopeType,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerCInteropCValuesShapes(
            cinteropPkg: cinteropPkg,
            cValuesRefSymbol: cValuesRefSymbol,
            cValueSymbol: cValueSymbol,
            cValuesSymbol: cValuesSymbol,
            cPointerSymbol: cPointerSymbol,
            cPointedType: cPointedType,
            cVariableType: cVariableType,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerCInteropVarOfShapes(
            cinteropPkg: cinteropPkg,
            cPointerVarOfSymbol: cPointerVarOfSymbol,
            cFunctionSymbol: cFunctionSymbol,
            booleanVarOfSymbol: booleanVarOfSymbol,
            byteVarOfSymbol: byteVarOfSymbol,
            cVariableSymbol: cVariableSymbol,
            cVariableTypeSymbol: cVariableTypeSymbol,
            cPrimitiveVarSymbol: cPrimitiveVarSymbol,
            cPointedSymbol: cPointedSymbol,
            cPointerSymbol: cPointerSymbol,
            nativePtrType: nativePtrType,
            symbols: symbols,
            types: types,
            interner: interner
        )

        let cOpaquePointerUnderlyingType = registerCInteropPrimitiveTypeAliases(
            cinteropPkg: cinteropPkg,
            cinteropPkgSymbol: cinteropPkgSymbol,
            booleanVarOfSymbol: booleanVarOfSymbol,
            byteVarOfSymbol: byteVarOfSymbol,
            cValuesSymbol: cValuesSymbol,
            cPointerSymbol: cPointerSymbol,
            cPointedType: cPointedType,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerCInteropPinnedStubs(
            cinteropPkg: cinteropPkg,
            pinnedSymbol: pinnedSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerCInteropUsePinnedStub(
            cinteropPkg: cinteropPkg,
            cinteropPkgSymbol: cinteropPkgSymbol,
            pinnedSymbol: pinnedSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerCInteropUseContentsStub(
            cinteropPkg: cinteropPkg,
            cinteropPkgSymbol: cinteropPkgSymbol,
            cValueSymbol: cValueSymbol,
            cStructVarSymbol: cStructVarSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerCInteropPointerAliases(
            cinteropPkg: cinteropPkg,
            cinteropPkgSymbol: cinteropPkgSymbol,
            cOpaquePointerUnderlyingType: cOpaquePointerUnderlyingType,
            cPointerVarOfSymbol: cPointerVarOfSymbol,
            cPointerSymbol: cPointerSymbol,
            cPointerVarSymbol: cPointerVarSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerCInteropPrimitiveVarStubs(
            cinteropPkg: cinteropPkg,
            cinteropPkgSymbol: cinteropPkgSymbol,
            cPrimitiveVarSymbol: cPrimitiveVarSymbol,
            cPointerSymbol: cPointerSymbol,
            nativePtrType: nativePtrType,
            booleanVarOfSymbol: booleanVarOfSymbol,
            byteVarOfSymbol: byteVarOfSymbol,
            cPointerVarOfSymbol: cPointerVarOfSymbol,
            cStructVarSymbol: cStructVarSymbol,
            cEnumVarSymbol: cEnumVarSymbol,
            cVariableSymbol: cVariableSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerCInteropUnsignedVarStubs(
            cinteropPkg: cinteropPkg,
            cValuesSymbol: cValuesSymbol,
            cPointerSymbol: cPointerSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )

        let cPointerStarType = registerCInteropCPointerMembers(
            cinteropPkg: cinteropPkg,
            cPointerSymbol: cPointerSymbol,
            cPointedType: cPointedType,
            byteVarOfSymbol: byteVarOfSymbol,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerCInteropPointerElementOperators(
            cinteropPkg: cinteropPkg,
            cPointerSymbol: cPointerSymbol,
            cPointedType: cPointedType,
            cPointerStarType: cPointerStarType,
            nativePtrType: nativePtrType,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerCInteropPlacementScopeMembers(
            cinteropPkg: cinteropPkg,
            cinteropPkgSymbol: cinteropPkgSymbol,
            cVariableType: cVariableType,
            cPointerSymbol: cPointerSymbol,
            nativePlacementSymbol: nativePlacementSymbol,
            nativePlacementType: nativePlacementType,
            nativeFreeablePlacementType: nativeFreeablePlacementType,
            autofreeScopeSymbol: autofreeScopeSymbol,
            autofreeScopeType: autofreeScopeType,
            arenaSymbol: arenaSymbol,
            arenaType: arenaType,
            memScopeSymbol: memScopeSymbol,
            memScopeType: memScopeType,
            nativePtrType: nativePtrType,
            symbols: symbols,
            types: types,
            interner: interner
        )

        registerCInteropPointerUtilityFunctions(
            cinteropPkg: cinteropPkg,
            nativePtrType: nativePtrType,
            cVariableType: cVariableType,
            cPointedType: cPointedType,
            cPointerSymbol: cPointerSymbol,
            byteVarOfSymbol: byteVarOfSymbol,
            memScopeSymbol: memScopeSymbol,
            cValuesSymbol: cValuesSymbol,
            nativePlacementType: nativePlacementType,
            symbols: symbols,
            types: types,
            interner: interner
        )
    }
}