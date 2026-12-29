extension DataFlowSemaPhase {
    func registerCInteropPointerElementOperators(
        cinteropPkg: [InternedString],
        cPointerSymbol: SymbolID,
        cPointedType: TypeID,
        cPointerStarType: TypeID,
        nativePtrType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let classTypeParameters = types.nominalTypeParameterSymbols(for: cPointerSymbol)
        let cPointerElementType = classTypeParameters.first.map {
            types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull)))
        } ?? cPointedType
        let cPointerGenericType = types.make(.classType(ClassType(
            classSymbol: cPointerSymbol,
            args: [.invariant(cPointerElementType)],
            nullability: .nonNull
        )))

        if let nativePlacementSymbol = symbols.lookup(
            fqName: cinteropPkg + [interner.intern("NativePlacement")]
        ) {
            let scopeType = types.make(.classType(ClassType(
                classSymbol: nativePlacementSymbol,
                args: [],
                nullability: .nonNull
            )))
            registerSyntheticNativeMemberFunction(
                named: "getPointer",
                ownerSymbol: cPointerSymbol,
                receiverType: cPointerGenericType,
                parameters: [(name: "scope", type: scopeType)],
                returnType: cPointerGenericType,
                typeParameterSymbols: classTypeParameters,
                typeParameterUpperBoundsList: classTypeParameters.map { _ in [cPointedType] },
                classTypeParameterCount: 1,
                externalLinkName: "kk_cpointer_get_pointer",
                symbols: symbols,
                interner: interner
            )
        }

        registerAtomicReadOnlyProperty(
            ownerSymbol: cPointerSymbol,
            propertyName: "rawValue",
            valueType: nativePtrType,
            getterLinkName: "kk_cpointer_raw_ptr",
            symbols: symbols,
            interner: interner
        )

        // Pointer-element arrays: `CPointer<CPointerVarOf<P>>` where
        // `P : CPointer<*>`. Upstream declares `plus` and `set` (taking `P?`)
        // for this shape. Reads intentionally keep the generic
        // `CPointer<T>.get`, which yields the `CPointerVarOf<P>` var whose
        // `.value` is the stored `P?` — a dedicated `get` returning `P?`
        // would be ambiguous with the generic operator during resolution.
        if let cPointerVarOfSymbol = symbols.lookup(
            fqName: cinteropPkg + [interner.intern("CPointerVarOf")]
        ) {
            for opName in ["plus", "set"] {
                for indexTypeName in ["int", "long"] {
                    let typeParameterName = interner.intern("P")
                    let typeParameterFQName = cinteropPkg
                        + [interner.intern(opName), interner.intern("CPointerVarOf"), interner.intern(indexTypeName)]
                        + [typeParameterName]
                    let typeParameterSymbol: SymbolID = if let existing = symbols.lookup(
                        fqName: typeParameterFQName
                    ) {
                        existing
                    } else {
                        symbols.define(
                            kind: .typeParameter,
                            name: typeParameterName,
                            fqName: typeParameterFQName,
                            declSite: nil,
                            visibility: .private,
                            flags: [.synthetic]
                        )
                    }
                    symbols.setTypeParameterUpperBounds([cPointerStarType], for: typeParameterSymbol)
                    let pType = types.make(.typeParam(TypeParamType(
                        symbol: typeParameterSymbol,
                        nullability: .nonNull
                    )))
                    let pVarType = types.make(.classType(ClassType(
                        classSymbol: cPointerVarOfSymbol,
                        args: [.invariant(pType)],
                        nullability: .nonNull
                    )))
                    let indexType: TypeID = indexTypeName == "int" ? types.intType : types.longType
                    switch opName {
                    case "plus":
                        let receiverType = types.make(.classType(ClassType(
                            classSymbol: cPointerSymbol,
                            args: [.invariant(pVarType)],
                            nullability: .nullable
                        )))
                        registerSyntheticNativeTopLevelFunction(
                            named: "plus",
                            packageFQName: cinteropPkg,
                            receiverType: receiverType,
                            parameters: [(name: "index", type: indexType)],
                            returnType: receiverType,
                            typeParameterSymbols: [typeParameterSymbol],
                            typeParameterUpperBoundsList: [[cPointerStarType]],
                            externalLinkName: "kk_cpointer_plus",
                            flags: [.synthetic, .operatorFunction],
                            symbols: symbols,
                            interner: interner
                        )
                    case "set":
                        let nullablePType = types.make(.typeParam(TypeParamType(
                            symbol: typeParameterSymbol,
                            nullability: .nullable
                        )))
                        let receiverType = types.make(.classType(ClassType(
                            classSymbol: cPointerSymbol,
                            args: [.invariant(pVarType)],
                            nullability: .nonNull
                        )))
                        registerSyntheticNativeTopLevelFunction(
                            named: "set",
                            packageFQName: cinteropPkg,
                            receiverType: receiverType,
                            parameters: [
                                (name: "index", type: indexType),
                                (name: "value", type: nullablePType),
                            ],
                            returnType: types.unitType,
                            typeParameterSymbols: [typeParameterSymbol],
                            typeParameterUpperBoundsList: [[cPointerStarType]],
                            externalLinkName: "kk_cpointer_set_cpointer",
                            flags: [.synthetic, .operatorFunction],
                            symbols: symbols,
                            interner: interner
                        )
                    default:
                        break
                    }
                }
            }
        }
    }

    /// Resolve the concrete pointee/index/value signatures only after authored
    /// aliases and ordinary headers are available. Preserve generic bootstrap
    /// pointer operators in the original early registry.
    func registerMissingConcreteCInteropPointerElementOperators(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner,
        bundledIndex: BundledDeclarationIndex, sourceManager: SourceManager
    ) {
        let cinteropPkg = ["kotlinx", "cinterop"].map(interner.intern)
        guard let cPointerSymbol = symbols.lookupNominal(fqName: cinteropPkg + [interner.intern("CPointer")]) else { return }
        var elementKinds: [(pointee: TypeID, value: TypeID, nominal: BundledLinkedNominalType, valueNominal: BundledLinkedNominalType, setLinkName: String)] = []
        func appendElementKind(
            className: String,
            genericArgument: TypeID?,
            valueName: String,
            valueType: TypeID,
            setLinkName: String
        ) {
            guard let classSymbol = symbols.lookup(
                fqName: cinteropPkg + [interner.intern(className)]
            ) else { return }
            let args: [TypeArg] = genericArgument.map { [.invariant($0)] } ?? []
            let pointeeType = types.make(.classType(ClassType(
                classSymbol: classSymbol,
                args: args,
                nullability: .nonNull
            )))
            let valueNominal = BundledLinkedNominalType([interner.intern("kotlin"), interner.intern(valueName)])
            let pointeeNominal = BundledLinkedNominalType(
                cinteropPkg + [interner.intern(className)],
                arguments: genericArgument == nil ? [] : [valueNominal]
            )
            elementKinds.append((pointeeType, valueType, pointeeNominal, valueNominal, setLinkName))
        }
        appendElementKind(className: "BooleanVarOf", genericArgument: types.booleanType, valueName: "Boolean", valueType: types.booleanType, setLinkName: "kk_cpointer_set_bool")
        appendElementKind(className: "ByteVarOf", genericArgument: types.byteType, valueName: "Byte", valueType: types.byteType, setLinkName: "kk_cpointer_set_byte")
        appendElementKind(className: "ShortVar", genericArgument: nil, valueName: "Short", valueType: types.shortType, setLinkName: "kk_cpointer_set_short")
        appendElementKind(className: "IntVar", genericArgument: nil, valueName: "Int", valueType: types.intType, setLinkName: "kk_cpointer_set_int")
        appendElementKind(className: "LongVar", genericArgument: nil, valueName: "Long", valueType: types.longType, setLinkName: "kk_cpointer_set_long")
        appendElementKind(className: "UByteVar", genericArgument: nil, valueName: "UByte", valueType: types.ubyteType, setLinkName: "kk_cpointer_set_ubyte")
        appendElementKind(className: "UShortVar", genericArgument: nil, valueName: "UShort", valueType: types.ushortType, setLinkName: "kk_cpointer_set_ushort")
        appendElementKind(className: "UIntVar", genericArgument: nil, valueName: "UInt", valueType: types.uintType, setLinkName: "kk_cpointer_set_uint")
        appendElementKind(className: "ULongVar", genericArgument: nil, valueName: "ULong", valueType: types.ulongType, setLinkName: "kk_cpointer_set_ulong")
        appendElementKind(className: "FloatVar", genericArgument: nil, valueName: "Float", valueType: types.floatType, setLinkName: "kk_cpointer_set_float")
        appendElementKind(className: "DoubleVar", genericArgument: nil, valueName: "Double", valueType: types.doubleType, setLinkName: "kk_cpointer_set_double")

        let pointerOwner = cinteropPkg + [interner.intern("CPointer")]
        let kotlinPkg = [interner.intern("kotlin")]
        for kind in elementKinds {
            let nullableReceiverType = types.make(.classType(ClassType(
                classSymbol: cPointerSymbol,
                args: [.invariant(kind.pointee)],
                nullability: .nullable
            )))
            let nonNullReceiverType = types.make(.classType(ClassType(
                classSymbol: cPointerSymbol,
                args: [.invariant(kind.pointee)],
                nullability: .nonNull
            )))
            for (indexName, indexType) in [("Int", types.intType), ("Long", types.longType)] {
                let nullablePointer = BundledLinkedNominalType(
                    pointerOwner, arguments: [kind.nominal], nullable: true
                )
                let arithmeticSignature = BundledLinkedConcreteExtensionSignature(
                    packageFQName: cinteropPkg, name: interner.intern("plus"),
                    receiver: nullablePointer,
                    parameters: [
                        BundledLinkedExtensionParameter(name: interner.intern("index"),
                            type: BundledLinkedNominalType(kotlinPkg + [interner.intern(indexName)])),
                    ],
                    isOperator: true, result: nullablePointer, link: "kk_cpointer_plus"
                )
                registerLinkedConcreteExtensionFallback(
                    arithmeticSignature, receiverType: nullableReceiverType,
                    parameterTypes: [indexType], resultType: nullableReceiverType,
                    bundledIndex: bundledIndex, symbols: symbols, interner: interner,
                    sourceManager: sourceManager
                )
                let signature = BundledLinkedConcreteExtensionSignature(
                    packageFQName: cinteropPkg, name: interner.intern("set"),
                    receiver: BundledLinkedNominalType(pointerOwner, arguments: [kind.nominal]),
                    parameters: [
                        BundledLinkedExtensionParameter(name: interner.intern("index"),
                            type: BundledLinkedNominalType(kotlinPkg + [interner.intern(indexName)])),
                        BundledLinkedExtensionParameter(name: interner.intern("value"), type: kind.valueNominal),
                    ],
                    isOperator: true,
                    result: BundledLinkedNominalType(kotlinPkg + [interner.intern("Unit")]),
                    link: kind.setLinkName
                )
                registerLinkedConcreteExtensionFallback(
                    signature, receiverType: nonNullReceiverType,
                    parameterTypes: [indexType, kind.value], resultType: types.unitType,
                    bundledIndex: bundledIndex, symbols: symbols, interner: interner,
                    sourceManager: sourceManager
                )
            }
        }

    }
}
