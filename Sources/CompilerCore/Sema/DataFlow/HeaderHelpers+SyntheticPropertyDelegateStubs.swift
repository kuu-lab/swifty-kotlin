
extension DataFlowSemaPhase {
    /// Preserve the reflection handle's ordinary constructor metadata in
    /// stdlib-free/bootstrap compilation without installing a call-site rescue.
    func registerBootstrapKClassConstructors(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner,
        bundledIndex: BundledDeclarationIndex
    ) {
        guard let kClass = types.kClassInterfaceSymbol,
              let classInfo = symbols.symbol(kClass),
              !bundledIndex.containsNominal(fqName: classInfo.fqName),
              !symbols.isSourceBackedSymbol(kClass),
              let kFunction = types.kFunctionInterfaceSymbol,
              let functionInfo = symbols.symbol(kFunction),
              let collection = symbols.lookupNominal(fqName: ["kotlin", "collections", "Collection"].map(interner.intern))
        else { return }

        let name = interner.intern("constructors")
        let fqName = classInfo.fqName + [name]
        guard symbols.lookup(fqName: fqName) == nil else { return }

        func ensureParameter(
            _ name: String, owner: SemanticSymbol, variance: TypeVariance, upper: TypeID
        ) -> SymbolID {
            if let existing = types.nominalTypeParameterSymbols(for: owner.id).first { return existing }
            let symbol = ensureSyntheticTypeParameterSymbol(
                named: name, in: owner.fqName, symbols: symbols, interner: interner
            )
            symbols.setParentSymbol(owner.id, for: symbol)
            symbols.setTypeParameterUpperBounds([upper], for: symbol)
            types.setNominalTypeParameterSymbols([symbol], for: owner.id)
            types.setNominalTypeParameterVariances([variance], for: owner.id)
            types.setNominalTypeParameterUpperBounds([[upper]], for: owner.id)
            return symbol
        }

        let classParameter = ensureParameter("T", owner: classInfo, variance: .invariant, upper: types.anyType)
        if !bundledIndex.containsNominal(fqName: functionInfo.fqName), !symbols.isSourceBackedSymbol(kFunction) {
            let returns = ensureParameter("R", owner: functionInfo, variance: .out, upper: types.nullableAnyType)
            if let kCallable = types.kCallableInterfaceSymbol {
                let returnType = types.make(.typeParam(TypeParamType(symbol: returns, nullability: .nonNull)))
                types.setNominalSupertypeTypeArgs([.invariant(returnType)], for: kFunction, supertype: kCallable)
            }
        }
        let classTypeArgument = types.make(.typeParam(TypeParamType(symbol: classParameter, nullability: .nonNull)))
        let constructorType = types.make(.classType(ClassType(
            classSymbol: kFunction, args: [.invariant(classTypeArgument)]
        )))
        let property = defineSyntheticReflectProperty(
            name: name, fqName: fqName, owner: kClass, symbols: symbols
        )
        symbols.setExternalLinkName("__kk_kclass_constructors", for: property)
        symbols.setPropertyType(
            types.make(.classType(ClassType(classSymbol: collection, args: [.invariant(constructorType)]))),
            for: property
        )
    }

    func registerSyntheticPropertyInterfaceStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        bundledIndex: BundledDeclarationIndex
    ) {
        let kotlinReflectPkg = ensurePackage(
            path: ["kotlin", "reflect"], symbols: symbols, interner: interner
        )
        let kPropertySymbol = ensureInterfaceSymbol(
            named: "KProperty", in: kotlinReflectPkg, symbols: symbols, interner: interner
        )
        let kCallableFQName = kotlinReflectPkg + [interner.intern("KCallable")]
        let hasSourceBackedKCallable = bundledIndex.containsNominal(fqName: kCallableFQName)
            || symbols.lookup(fqName: kCallableFQName).map(symbols.isSourceBackedSymbol) == true

        registerSyntheticKTypeStubs(
            symbols: symbols, types: types, interner: interner,
            kotlinReflectPkg: kotlinReflectPkg, bundledIndex: bundledIndex
        )
        registerSyntheticKParameterStub(
            symbols: symbols,
            types: types,
            interner: interner,
            kotlinReflectPkg: kotlinReflectPkg,
            bundledIndex: bundledIndex
        )

        let stringType = types.stringType

        let kCallableSymbol = ensureInterfaceSymbol(
            named: "KCallable", in: kotlinReflectPkg, symbols: symbols, interner: interner
        )
        types.kCallableInterfaceSymbol = kCallableSymbol
        // Keep KCallable's generic shell so early synthetic declarations can
        // refer to it before bundled headers are collected.
        let returnTypeParameterName = interner.intern("R")
        let returnTypeParameterFQ = (symbols.symbol(kCallableSymbol)?.fqName
            ?? kotlinReflectPkg + [interner.intern("KCallable")]) + [returnTypeParameterName]
        // An imported callable already owns its decoded return binder.
        // Only absent metadata needs the early bootstrap shell.
        let importedParameters = symbols.symbol(kCallableSymbol)?.flags.contains(.importedLibrary) == true
            ? types.nominalTypeParameterSymbols(for: kCallableSymbol) : []
        let importedParameter = importedParameters.count == 1 ? importedParameters.first : nil
        let returnTypeParameterSymbol = importedParameter ?? ensureReflectTypeParameter(
            name: returnTypeParameterName, fqName: returnTypeParameterFQ, owner: kCallableSymbol, symbols: symbols
        )
        if importedParameter == nil {
            types.setNominalTypeParameterSymbols([returnTypeParameterSymbol], for: kCallableSymbol)
            types.setNominalTypeParameterVariances([.out], for: kCallableSymbol)
        }
        addSyntheticDirectSupertypes(
            [kCallableSymbol], to: kPropertySymbol,
            symbols: symbols, types: types
        )
        if !hasSourceBackedKCallable, let kCallableInfo = symbols.symbol(kCallableSymbol) {
            // Reflective calls need a genuine vararg declaration even when the
            // bundled KCallable interface is not loaded. Its body and itable
            // slot are provided by the existing callable-reference runtime.
            let resultType = types.make(.typeParam(TypeParamType(
                symbol: returnTypeParameterSymbol, nullability: .nonNull
            )))
            let receiverType = types.make(.classType(ClassType(
                classSymbol: kCallableSymbol, args: [.invariant(resultType)], nullability: .nonNull
            )))
            registerSyntheticFunctionStub(
                named: "call", ownerFQName: kCallableInfo.fqName, parentSymbol: kCallableSymbol,
                receiverType: receiverType,
                parameters: [("args", types.nullableAnyType, false, true)],
                returnType: resultType,
                externalLinkName: "",
                canThrow: true,
                typeParameterSymbols: [returnTypeParameterSymbol],
                typeParameterUpperBoundsList: [[types.nullableAnyType]],
                classTypeParameterCount: 1,
                symbols: symbols,
                interner: interner
            )

            registerSyntheticReflectIdentityProperties(
                ownerSymbol: kCallableSymbol, ownerFQName: kCallableInfo.fqName,
                kotlinReflectPkg: kotlinReflectPkg, stringType: stringType,
                symbols: symbols, types: types, interner: interner
            )
        }
        let kMutablePropertySymbol = ensureInterfaceSymbol(
            named: "KMutableProperty", in: kotlinReflectPkg, symbols: symbols, interner: interner
        )
        let mutablePropertyFQName = kotlinReflectPkg + [interner.intern("KMutableProperty")]
        let setterFQName = mutablePropertyFQName + [interner.intern("Setter")]
        let hasDeclaredMutableProperty = bundledIndex.containsNominal(fqName: mutablePropertyFQName)
            || symbols.isSourceBackedSymbol(kMutablePropertySymbol)
        let hasDeclaredSetter = bundledIndex.containsNominal(fqName: setterFQName)
            || symbols.lookupAll(fqName: setterFQName).contains {
                symbols.symbol($0)?.kind == .interface && symbols.isSourceBackedSymbol($0)
            }
        // Setter.property is inherited from KProperty.Accessor; it need not
        // be present in the direct member index of an authored Setter.
        if !(hasDeclaredMutableProperty && hasDeclaredSetter),
           !bundledIndex.contains(ownerFQName: setterFQName, name: interner.intern("property"), arity: 0) {
            registerSyntheticKMutablePropertyStub(
                kMutablePropertySymbol: kMutablePropertySymbol,
                kPropertySymbol: kPropertySymbol,
                symbols: symbols,
                types: types,
                interner: interner
            )
        }
        if !bundledIndex.contains(
            ownerFQName: kotlinReflectPkg + [interner.intern("KProperty0")],
            name: interner.intern("get"),
            arity: 0
        ) {
            let kProperty0Symbol = ensureInterfaceSymbol(
                named: "KProperty0", in: kotlinReflectPkg, symbols: symbols, interner: interner
            )
            let kProperty1Symbol = ensureInterfaceSymbol(
                named: "KProperty1", in: kotlinReflectPkg, symbols: symbols, interner: interner
            )
            let kMutableProperty0Symbol = ensureInterfaceSymbol(
                named: "KMutableProperty0", in: kotlinReflectPkg, symbols: symbols, interner: interner
            )
            let kMutableProperty1Symbol = ensureInterfaceSymbol(
                named: "KMutableProperty1", in: kotlinReflectPkg, symbols: symbols, interner: interner
            )
            registerSyntheticKProperty1Stub(
                kPropertySymbol: kPropertySymbol,
                kotlinReflectPkg: kotlinReflectPkg,
                symbols: symbols,
                types: types,
                interner: interner
            )
            registerSyntheticKProperty0Stub(
                kPropertySymbol: kPropertySymbol,
                kotlinReflectPkg: kotlinReflectPkg,
                symbols: symbols,
                types: types,
                interner: interner
            )
            registerSyntheticKMutableProperty0Stub(
                kMutableProperty0Symbol: kMutableProperty0Symbol,
                kMutablePropertySymbol: kMutablePropertySymbol,
                kProperty0Symbol: kProperty0Symbol,
                symbols: symbols,
                types: types,
                interner: interner
            )
            registerSyntheticKMutableProperty1Stub(
                kMutableProperty1Symbol: kMutableProperty1Symbol,
                kMutablePropertySymbol: kMutablePropertySymbol,
                kProperty1Symbol: kProperty1Symbol,
                symbols: symbols,
                types: types,
                interner: interner
            )
        }

        let kFunctionSymbol = ensureInterfaceSymbol(
            named: "KFunction", in: kotlinReflectPkg, symbols: symbols, interner: interner
        )
        types.kFunctionInterfaceSymbol = kFunctionSymbol
        let kFunctionFQName = kotlinReflectPkg + [interner.intern("KFunction")]
        let hasSourceBackedKFunction = bundledIndex.containsNominal(fqName: kFunctionFQName)
            || symbols.symbol(kFunctionSymbol)?.declSite != nil
        let hasImportedKFunctionBinder = symbols.symbol(kFunctionSymbol)?.flags.contains(.importedLibrary) == true
            && types.nominalTypeParameterSymbols(for: kFunctionSymbol).count == 1
        // The sibling's presence cannot establish this nominal's ownership:
        // retain complete imported metadata, while missing metadata still
        // needs the historical generic shell.
        if !hasSourceBackedKFunction, !hasImportedKFunctionBinder, let kFunctionInfo = symbols.symbol(kFunctionSymbol) {
            let parameter = symbols.define(
                kind: .typeParameter, name: returnTypeParameterName,
                fqName: kFunctionInfo.fqName + [returnTypeParameterName],
                declSite: nil, visibility: .private, flags: [.synthetic]
            )
            symbols.setParentSymbol(kFunctionSymbol, for: parameter)
            types.setNominalTypeParameterSymbols([parameter], for: kFunctionSymbol)
            types.setNominalTypeParameterVariances([.out], for: kFunctionSymbol)
            let result = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
            symbols.setSupertypeTypeArgs([.invariant(result)], for: kFunctionSymbol, supertype: kCallableSymbol)
            types.setNominalSupertypeTypeArgs([.invariant(result)], for: kFunctionSymbol, supertype: kCallableSymbol)
        }
        addSyntheticDirectSupertypes(
            [kCallableSymbol], to: kFunctionSymbol,
            symbols: symbols, types: types
        )

        let kClassifierSymbol = ensureInterfaceSymbol(
            named: "KClassifier", in: kotlinReflectPkg, symbols: symbols, interner: interner
        )
        let kClassSymbol = ensureInterfaceSymbol(
            named: "KClass", in: kotlinReflectPkg, symbols: symbols, interner: interner
        )
        types.kClassInterfaceSymbol = kClassSymbol
        addSyntheticDirectSupertypes(
            [kClassifierSymbol], to: kClassSymbol,
            symbols: symbols, types: types
        )

        if !hasSourceBackedKCallable, let kFunctionInfo = symbols.symbol(kFunctionSymbol) {
            let isSuspendName = interner.intern("isSuspend")
            let isSuspendFQ = kFunctionInfo.fqName + [isSuspendName]
            if symbols.lookup(fqName: isSuspendFQ) == nil {
                let isSuspendSymbol = defineSyntheticReflectProperty(
                    name: isSuspendName, fqName: isSuspendFQ, owner: kFunctionSymbol, symbols: symbols
                )
                symbols.setPropertyType(types.booleanType, for: isSuspendSymbol)
            }
        }
    }

    private func ensureReflectTypeParameter(
        name: InternedString,
        fqName: [InternedString],
        owner: SymbolID,
        symbols: SymbolTable
    ) -> SymbolID {
        if let existing = symbols.lookup(fqName: fqName) {
            return existing
        }
        let parameter = symbols.define(
            kind: .typeParameter,
            name: name,
            fqName: fqName,
            declSite: nil,
            visibility: .private,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(owner, for: parameter)
        return parameter
    }

    private func registerReflectValueParameter(
        owner: SymbolID,
        ownerFQName: [InternedString],
        variance: TypeVariance,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> (SymbolID, TypeID) {
        let valueName = interner.intern("V")
        let valueFQ = ownerFQName + [valueName]
        let valueParamSymbol = ensureReflectTypeParameter(
            name: valueName, fqName: valueFQ, owner: owner, symbols: symbols
        )
        types.setNominalTypeParameterSymbols([valueParamSymbol], for: owner)
        types.setNominalTypeParameterVariances([variance], for: owner)
        let valueType = types.make(.typeParam(TypeParamType(
            symbol: valueParamSymbol,
            nullability: .nonNull
        )))
        return (valueParamSymbol, valueType)
    }

    private func registerSyntheticKMutablePropertyStub(
        kMutablePropertySymbol: SymbolID,
        kPropertySymbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        guard let kMutablePropertyInfo = symbols.symbol(kMutablePropertySymbol) else {
            return
        }

        let (_, valueType) = registerReflectValueParameter(
            owner: kMutablePropertySymbol, ownerFQName: kMutablePropertyInfo.fqName,
            variance: .invariant, symbols: symbols, types: types, interner: interner
        )
        addSyntheticDirectSupertypes([kPropertySymbol], to: kMutablePropertySymbol, symbols: symbols, types: types)
        let kPropertyArgs: [TypeArg] = [.invariant(valueType)]
        symbols.setSupertypeTypeArgs(kPropertyArgs, for: kMutablePropertySymbol, supertype: kPropertySymbol)
        types.setNominalSupertypeTypeArgs(kPropertyArgs, for: kMutablePropertySymbol, supertype: kPropertySymbol)

        let setterPkg = kMutablePropertyInfo.fqName
        let setterSymbol = ensureInterfaceSymbol(named: "Setter", in: setterPkg, symbols: symbols, interner: interner)
        symbols.setParentSymbol(kMutablePropertySymbol, for: setterSymbol)

        guard let setterInfo = symbols.symbol(setterSymbol) else { return }
        let (_, setterValueType) = registerReflectValueParameter(
            owner: setterSymbol, ownerFQName: setterInfo.fqName,
            variance: .invariant, symbols: symbols, types: types, interner: interner
        )

        let function1FQName = [interner.intern("kotlin"), interner.intern("Function"), interner.intern("Function1")]
        if let function1Symbol = symbols.lookup(fqName: function1FQName) {
            addSyntheticDirectSupertypes([function1Symbol], to: setterSymbol, symbols: symbols, types: types)
            let function1Args: [TypeArg] = [.in(setterValueType), .out(types.unitType)]
            symbols.setSupertypeTypeArgs(function1Args, for: setterSymbol, supertype: function1Symbol)
            types.setNominalSupertypeTypeArgs(function1Args, for: setterSymbol, supertype: function1Symbol)
        }

        let setterPropName = interner.intern("setter")
        let setterPropFQ = kMutablePropertyInfo.fqName + [setterPropName]
        if symbols.lookup(fqName: setterPropFQ) == nil {
            let setterPropSymbol = defineSyntheticReflectProperty(
                name: setterPropName, fqName: setterPropFQ,
                owner: kMutablePropertySymbol, symbols: symbols
            )
            let setterType = types.make(.classType(ClassType(
                classSymbol: setterSymbol,
                args: [.invariant(valueType)],
                nullability: .nonNull
            )))
            symbols.setPropertyType(setterType, for: setterPropSymbol)
        }
    }

    private func registerSyntheticKProperty0Stub(
        kPropertySymbol: SymbolID,
        kotlinReflectPkg: [InternedString],
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let kProperty0Symbol = ensureInterfaceSymbol(
            named: "KProperty0", in: kotlinReflectPkg, symbols: symbols, interner: interner
        )
        guard let kProperty0Info = symbols.symbol(kProperty0Symbol) else { return }

        let (valueParamSymbol, valueType) = registerReflectValueParameter(
            owner: kProperty0Symbol, ownerFQName: kProperty0Info.fqName,
            variance: .out, symbols: symbols, types: types, interner: interner
        )
        addSyntheticDirectSupertypes([kPropertySymbol], to: kProperty0Symbol, symbols: symbols, types: types)
        let valueArgs: [TypeArg] = [.out(valueType)]
        symbols.setSupertypeTypeArgs(valueArgs, for: kProperty0Symbol, supertype: kPropertySymbol)
        types.setNominalSupertypeTypeArgs(valueArgs, for: kProperty0Symbol, supertype: kPropertySymbol)

        let receiverType = types.make(.classType(ClassType(
            classSymbol: kProperty0Symbol,
            args: valueArgs,
            nullability: .nonNull
        )))
        registerSyntheticKProperty2Function(
            named: "get",
            parameterNames: [],
            ownerSymbol: kProperty0Symbol,
            ownerFQName: kProperty0Info.fqName,
            receiverType: receiverType,
            parameterTypes: [],
            returnType: valueType,
            typeParameterSymbols: [valueParamSymbol],
            flags: [.synthetic],
            symbols: symbols,
            interner: interner
        )
        registerSyntheticKProperty2Function(
            named: "getDelegate",
            parameterNames: [],
            ownerSymbol: kProperty0Symbol,
            ownerFQName: kProperty0Info.fqName,
            receiverType: receiverType,
            parameterTypes: [],
            returnType: types.nullableAnyType,
            typeParameterSymbols: [valueParamSymbol],
            flags: [.synthetic],
            symbols: symbols,
            interner: interner
        )
        registerSyntheticKProperty2Function(
            named: "invoke",
            parameterNames: [],
            ownerSymbol: kProperty0Symbol,
            ownerFQName: kProperty0Info.fqName,
            receiverType: receiverType,
            parameterTypes: [],
            returnType: valueType,
            typeParameterSymbols: [valueParamSymbol],
            flags: [.synthetic, .operatorFunction],
            symbols: symbols,
            interner: interner
        )
    }

    private func registerSyntheticKMutableProperty0Stub(
        kMutableProperty0Symbol: SymbolID,
        kMutablePropertySymbol: SymbolID,
        kProperty0Symbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        guard let kMutableProperty0Info = symbols.symbol(kMutableProperty0Symbol) else {
            return
        }

        let (valueParamSymbol, valueType) = registerReflectValueParameter(
            owner: kMutableProperty0Symbol, ownerFQName: kMutableProperty0Info.fqName,
            variance: .invariant, symbols: symbols, types: types, interner: interner
        )
        addSyntheticDirectSupertypes(
            [kProperty0Symbol, kMutablePropertySymbol],
            to: kMutableProperty0Symbol,
            symbols: symbols,
            types: types
        )
        let valueArgs: [TypeArg] = [.invariant(valueType)]
        symbols.setSupertypeTypeArgs(valueArgs, for: kMutableProperty0Symbol, supertype: kProperty0Symbol)
        symbols.setSupertypeTypeArgs(valueArgs, for: kMutableProperty0Symbol, supertype: kMutablePropertySymbol)
        types.setNominalSupertypeTypeArgs(valueArgs, for: kMutableProperty0Symbol, supertype: kProperty0Symbol)
        types.setNominalSupertypeTypeArgs(valueArgs, for: kMutableProperty0Symbol, supertype: kMutablePropertySymbol)

        let receiverType = types.make(.classType(ClassType(
            classSymbol: kMutableProperty0Symbol,
            args: valueArgs,
            nullability: .nonNull
        )))
        registerSyntheticKProperty2Function(
            named: "set",
            parameterNames: ["value"],
            ownerSymbol: kMutableProperty0Symbol,
            ownerFQName: kMutableProperty0Info.fqName,
            receiverType: receiverType,
            parameterTypes: [valueType],
            returnType: types.unitType,
            typeParameterSymbols: [valueParamSymbol],
            flags: [.synthetic],
            symbols: symbols,
            interner: interner
        )
    }

    private func registerReflectReceiverAndValueParameters(
        owner: SymbolID,
        ownerFQName: [InternedString],
        valueVariance: TypeVariance,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> ([SymbolID], [TypeID]) {
        let typeParamSpecs: [(name: String, variance: TypeVariance)] = [
            ("T", .invariant),
            ("V", valueVariance),
        ]
        var typeParamSymbols: [SymbolID] = []
        var typeParamTypes: [TypeID] = []
        for spec in typeParamSpecs {
            let paramName = interner.intern(spec.name)
            let paramFQ = ownerFQName + [paramName]
            let paramSymbol = ensureReflectTypeParameter(
                name: paramName, fqName: paramFQ, owner: owner, symbols: symbols
            )
            typeParamSymbols.append(paramSymbol)
            typeParamTypes.append(types.make(.typeParam(TypeParamType(
                symbol: paramSymbol,
                nullability: .nonNull
            ))))
        }
        types.setNominalTypeParameterSymbols(typeParamSymbols, for: owner)
        types.setNominalTypeParameterVariances(typeParamSpecs.map(\.variance), for: owner)
        return (typeParamSymbols, typeParamTypes)
    }

    private func registerSyntheticKProperty1Stub(
        kPropertySymbol: SymbolID,
        kotlinReflectPkg: [InternedString],
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let kProperty1Symbol = ensureInterfaceSymbol(
            named: "KProperty1", in: kotlinReflectPkg, symbols: symbols, interner: interner
        )
        guard let kProperty1Info = symbols.symbol(kProperty1Symbol) else { return }

        let (typeParamSymbols, typeParamTypes) = registerReflectReceiverAndValueParameters(
            owner: kProperty1Symbol, ownerFQName: kProperty1Info.fqName,
            valueVariance: .out, symbols: symbols, types: types, interner: interner
        )

        addSyntheticDirectSupertypes([kPropertySymbol], to: kProperty1Symbol, symbols: symbols, types: types)
        symbols.setSupertypeTypeArgs([.out(typeParamTypes[1])], for: kProperty1Symbol, supertype: kPropertySymbol)
        types.setNominalSupertypeTypeArgs([.out(typeParamTypes[1])], for: kProperty1Symbol, supertype: kPropertySymbol)

        let receiverType = types.make(.classType(ClassType(
            classSymbol: kProperty1Symbol,
            args: [.invariant(typeParamTypes[0]), .out(typeParamTypes[1])],
            nullability: .nonNull
        )))
        registerSyntheticKProperty2Function(
            named: "get",
            parameterNames: ["receiver"],
            ownerSymbol: kProperty1Symbol,
            ownerFQName: kProperty1Info.fqName,
            receiverType: receiverType,
            parameterTypes: [typeParamTypes[0]],
            returnType: typeParamTypes[1],
            typeParameterSymbols: typeParamSymbols,
            flags: [.synthetic],
            symbols: symbols,
            interner: interner
        )
        registerSyntheticKProperty2Function(
            named: "getDelegate",
            parameterNames: ["receiver"],
            ownerSymbol: kProperty1Symbol,
            ownerFQName: kProperty1Info.fqName,
            receiverType: receiverType,
            parameterTypes: [typeParamTypes[0]],
            returnType: types.nullableAnyType,
            typeParameterSymbols: typeParamSymbols,
            flags: [.synthetic],
            symbols: symbols,
            interner: interner
        )
        registerSyntheticKProperty2Function(
            named: "invoke",
            parameterNames: ["p1"],
            ownerSymbol: kProperty1Symbol,
            ownerFQName: kProperty1Info.fqName,
            receiverType: receiverType,
            parameterTypes: [typeParamTypes[0]],
            returnType: typeParamTypes[1],
            typeParameterSymbols: typeParamSymbols,
            flags: [.synthetic, .operatorFunction],
            symbols: symbols,
            interner: interner
        )
    }

    private func registerSyntheticKMutableProperty1Stub(
        kMutableProperty1Symbol: SymbolID,
        kMutablePropertySymbol: SymbolID,
        kProperty1Symbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        guard let kMutableProperty1Info = symbols.symbol(kMutableProperty1Symbol) else {
            return
        }

        let (typeParamSymbols, typeParamTypes) = registerReflectReceiverAndValueParameters(
            owner: kMutableProperty1Symbol, ownerFQName: kMutableProperty1Info.fqName,
            valueVariance: .invariant, symbols: symbols, types: types, interner: interner
        )

        addSyntheticDirectSupertypes(
            [kProperty1Symbol, kMutablePropertySymbol],
            to: kMutableProperty1Symbol,
            symbols: symbols,
            types: types
        )
        let kProperty1Args: [TypeArg] = [.invariant(typeParamTypes[0]), .invariant(typeParamTypes[1])]
        let kMutablePropertyArgs: [TypeArg] = [.invariant(typeParamTypes[1])]
        symbols.setSupertypeTypeArgs(kProperty1Args, for: kMutableProperty1Symbol, supertype: kProperty1Symbol)
        symbols.setSupertypeTypeArgs(kMutablePropertyArgs, for: kMutableProperty1Symbol, supertype: kMutablePropertySymbol)
        types.setNominalSupertypeTypeArgs(kProperty1Args, for: kMutableProperty1Symbol, supertype: kProperty1Symbol)
        types.setNominalSupertypeTypeArgs(kMutablePropertyArgs, for: kMutableProperty1Symbol, supertype: kMutablePropertySymbol)

        let receiverType = types.make(.classType(ClassType(
            classSymbol: kMutableProperty1Symbol,
            args: kProperty1Args,
            nullability: .nonNull
        )))
        registerSyntheticKProperty2Function(
            named: "set",
            parameterNames: ["receiver", "value"],
            ownerSymbol: kMutableProperty1Symbol,
            ownerFQName: kMutableProperty1Info.fqName,
            receiverType: receiverType,
            parameterTypes: [typeParamTypes[0], typeParamTypes[1]],
            returnType: types.unitType,
            typeParameterSymbols: typeParamSymbols,
            flags: [.synthetic],
            symbols: symbols,
            interner: interner
        )
    }

    private func registerSyntheticKProperty2Function(
        named name: String,
        parameterNames: [String],
        ownerSymbol: SymbolID,
        ownerFQName: [InternedString],
        receiverType: TypeID,
        parameterTypes: [TypeID],
        returnType: TypeID,
        typeParameterSymbols: [SymbolID],
        flags: SymbolFlags,
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        let functionName = interner.intern(name)
        let functionFQ = ownerFQName + [functionName]
        guard symbols.lookup(fqName: functionFQ) == nil else { return }
        let functionSymbol = symbols.define(
            kind: .function,
            name: functionName,
            fqName: functionFQ,
            declSite: nil,
            visibility: .public,
            flags: flags
        )
        symbols.setParentSymbol(ownerSymbol, for: functionSymbol)

        var parameterSymbols: [SymbolID] = []
        for parameterNameRaw in parameterNames {
            let parameterName = interner.intern(parameterNameRaw)
            let parameterSymbol = symbols.define(
                kind: .valueParameter,
                name: parameterName,
                fqName: functionFQ + [parameterName],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(functionSymbol, for: parameterSymbol)
            parameterSymbols.append(parameterSymbol)
        }

        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: receiverType,
                parameterTypes: parameterTypes,
                returnType: returnType,
                valueParameterSymbols: parameterSymbols,
                valueParameterHasDefaultValues: Array(repeating: false, count: parameterTypes.count),
                valueParameterIsVararg: Array(repeating: false, count: parameterTypes.count),
                typeParameterSymbols: typeParameterSymbols,
                classTypeParameterCount: typeParameterSymbols.count
            ),
            for: functionSymbol
        )
    }

    func patchKPropertyFunctionSupertypes(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let reflectPkg = [interner.intern("kotlin"), interner.intern("reflect")]
        let functionPkg = [interner.intern("kotlin"), interner.intern("Function")]
        for receiverCount in 0...2 {
            guard let property = symbols.lookup(fqName: reflectPkg + [interner.intern("KProperty\(receiverCount)")]),
                  let function = symbols.lookup(fqName: functionPkg + [interner.intern("Function\(receiverCount)")])
            else { continue }
            // KUU-2673: reading the imported shell's type parameters and
            // supertypes decodes it; patch after materialization instead.
            patchPropertyFunctionSupertype(
                property: property, function: function, receiverCount: receiverCount,
                symbols: symbols, types: types
            )
        }
    }

    private func patchPropertyFunctionSupertype(
        property: SymbolID,
        function: SymbolID,
        receiverCount: Int,
        symbols: SymbolTable,
        types: TypeSystem
    ) {
        let patch = { [self] in
            let typeParams = types.nominalTypeParameterSymbols(for: property)
            guard typeParams.count == receiverCount + 1 else { return }
            // A complete declared FunctionN edge already supplies its
            // own type arguments. Do not overwrite it with bootstrap projections.
            if symbols.isSourceBackedSymbol(property),
               symbols.directSupertypes(for: property).contains(function),
               types.directNominalSupertypes(for: property).contains(function) {
                let declared = symbols.supertypeTypeArgs(for: property, supertype: function)
                if declared.count == receiverCount + 1,
                   declared == types.nominalSupertypeTypeArgs(for: property, supertype: function) {
                    return
                }
            }
            let parameterTypes = typeParams.map {
                types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull)))
            }
            addSyntheticDirectSupertypes([function], to: property, symbols: symbols, types: types)
            let functionArgs: [TypeArg] = parameterTypes.dropLast().map { .in($0) } + [.out(parameterTypes[receiverCount])]
            symbols.setSupertypeTypeArgs(functionArgs, for: property, supertype: function)
            types.setNominalSupertypeTypeArgs(functionArgs, for: property, supertype: function)
        }
        if !symbols.deferUntilAfterImportedShellMaterializes(property, work: patch) {
            patch()
        }
    }

    private func addSyntheticDirectSupertypes(
        _ supertypes: [SymbolID],
        to symbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem
    ) {
        // KUU-2673: the read-merge-write below decodes imported shells; re-run
        // after materialization so the record's own supertypes are visible.
        if symbols.deferUntilAfterImportedShellMaterializes(symbol, work: { [self] in
            addSyntheticDirectSupertypes(supertypes, to: symbol, symbols: symbols, types: types)
        }) {
            return
        }
        var symbolSupertypes = symbols.directSupertypes(for: symbol)
        for supertype in supertypes where !symbolSupertypes.contains(supertype) {
            symbolSupertypes.append(supertype)
        }
        symbols.setDirectSupertypes(symbolSupertypes, for: symbol)

        var typeSupertypes = types.directNominalSupertypes(for: symbol)
        for supertype in supertypes where !typeSupertypes.contains(supertype) {
            typeSupertypes.append(supertype)
        }
        types.setNominalDirectSupertypes(typeSupertypes, for: symbol)
    }

    private func registerSyntheticKTypeStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinReflectPkg: [InternedString],
        bundledIndex: BundledDeclarationIndex
    ) {
        let kTypeSymbol = ensureInterfaceSymbol(
            named: "KType", in: kotlinReflectPkg, symbols: symbols, interner: interner
        )
        let kTypeType = types.make(.classType(ClassType(
            classSymbol: kTypeSymbol, args: [], nullability: .nonNull
        )))

        let typeOfName = interner.intern("typeOf")
        let typeOfReflectFQName = kotlinReflectPkg + [typeOfName]
        if !bundledIndex.contains(ownerFQName: kotlinReflectPkg, name: typeOfName, arity: 0),
           symbols.lookupAll(fqName: typeOfReflectFQName).isEmpty {
            let tParamName2 = interner.intern("T")
            let tParamFQName2 = typeOfReflectFQName + [tParamName2]
            let tParamSymbol2 = symbols.define(
                kind: .typeParameter, name: tParamName2, fqName: tParamFQName2,
                declSite: nil, visibility: .private, flags: [.reifiedTypeParameter]
            )

            let funcSymbol2 = symbols.define(
                kind: .function, name: typeOfName, fqName: typeOfReflectFQName,
                declSite: nil, visibility: .public, flags: [.synthetic, .inlineFunction]
            )
            if let pkg = symbols.lookup(fqName: kotlinReflectPkg), pkg != .invalid {
                symbols.setParentSymbol(pkg, for: funcSymbol2)
            }
            symbols.setFunctionSignature(
                FunctionSignature(
                    parameterTypes: [],
                    returnType: kTypeType,
                    isSuspend: false,
                    typeParameterSymbols: [tParamSymbol2],
                    reifiedTypeParameterIndices: [0],
                    typeParameterUpperBoundsList: [[]],
                    classTypeParameterCount: 0
                ),
                for: funcSymbol2
            )
        }
    }

    private func registerSyntheticKParameterStub(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinReflectPkg: [InternedString],
        bundledIndex: BundledDeclarationIndex
    ) {
        let kParameterSymbol = ensureInterfaceSymbol(
            named: "KParameter", in: kotlinReflectPkg, symbols: symbols, interner: interner
        )

        let kParameterFQName = kotlinReflectPkg + [interner.intern("KParameter")]
        let hasSourceBackedKParameter = bundledIndex.containsNominal(fqName: kParameterFQName)
            || symbols.isSourceBackedSymbol(kParameterSymbol)
        guard !hasSourceBackedKParameter, let kParameterInfo = symbols.symbol(kParameterSymbol) else {
            return
        }

        let kTypeSymbol = ensureInterfaceSymbol(
            named: "KType", in: kotlinReflectPkg, symbols: symbols, interner: interner
        )
        let kTypeType = types.make(.classType(ClassType(
            classSymbol: kTypeSymbol,
            args: [],
            nullability: .nonNull
        )))

        let kindName = interner.intern("Kind")
        let kindFQName = kParameterInfo.fqName + [kindName]
        let kindSymbol: SymbolID
        if let existing = symbols.lookup(fqName: kindFQName) {
            kindSymbol = existing
        } else {
            kindSymbol = symbols.define(
                kind: .enumClass,
                name: kindName,
                fqName: kindFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(kParameterSymbol, for: kindSymbol)
        }
        let kindType = types.make(.classType(ClassType(
            classSymbol: kindSymbol,
            args: [],
            nullability: .nonNull
        )))
        if !symbols.isSourceBackedSymbol(kindSymbol) {
            for entry in ["INSTANCE", "CONTEXT", "EXTENSION_RECEIVER", "VALUE"] {
                let entryName = interner.intern(entry)
                let entryFQName = kindFQName + [entryName]
                let entrySymbol: SymbolID
                if let existing = symbols.lookup(fqName: entryFQName) {
                    entrySymbol = existing
                } else {
                    entrySymbol = symbols.define(
                        kind: .field,
                        name: entryName,
                        fqName: entryFQName,
                        declSite: nil,
                        visibility: .public,
                        flags: [.synthetic]
                    )
                    symbols.setParentSymbol(kindSymbol, for: entrySymbol)
                }
                symbols.setPropertyType(kindType, for: entrySymbol)
            }
        }

        let propertySpecs: [(name: String, type: TypeID, externalLinkName: String)] = [
            ("index", types.intType, "__kk_kparameter_get_index"),
            ("name", types.makeNullable(types.stringType), "__kk_kparameter_get_name"),
            ("type", kTypeType, "__kk_kparameter_get_type"),
            ("isOptional", types.booleanType, "__kk_kparameter_is_optional"),
            ("kind", kindType, "__kk_kparameter_get_kind"),
            ("isVararg", types.booleanType, "__kk_kparameter_is_vararg"),
        ]
        for spec in propertySpecs {
            registerSyntheticKParameterProperty(
                named: spec.name,
                ownerSymbol: kParameterSymbol,
                ownerFQName: kParameterInfo.fqName,
                propertyType: spec.type,
                externalLinkName: spec.externalLinkName,
                symbols: symbols,
                interner: interner
            )
        }
    }

    private func registerSyntheticReflectIdentityProperties(
        ownerSymbol: SymbolID,
        ownerFQName: [InternedString],
        kotlinReflectPkg: [InternedString],
        stringType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let namePropName = interner.intern("name")
        let namePropFQ = ownerFQName + [namePropName]
        if symbols.lookup(fqName: namePropFQ) == nil {
            let namePropSymbol = defineSyntheticReflectProperty(
                name: namePropName, fqName: namePropFQ, owner: ownerSymbol, symbols: symbols
            )
            symbols.setPropertyType(stringType, for: namePropSymbol)
        }

        let returnTypeName = interner.intern("returnType")
        let returnTypeFQ = ownerFQName + [returnTypeName]
        if symbols.lookup(fqName: returnTypeFQ) == nil {
            let kTypeSymbol = ensureInterfaceSymbol(
                named: "KType", in: kotlinReflectPkg, symbols: symbols, interner: interner
            )
            let kTypeType = types.make(.classType(ClassType(
                classSymbol: kTypeSymbol, args: [], nullability: .nonNull
            )))
            let returnTypeSymbol = defineSyntheticReflectProperty(
                name: returnTypeName, fqName: returnTypeFQ, owner: ownerSymbol, symbols: symbols
            )
            symbols.setPropertyType(kTypeType, for: returnTypeSymbol)
        }
    }

    private func defineSyntheticReflectProperty(
        name: InternedString,
        fqName: [InternedString],
        owner: SymbolID,
        symbols: SymbolTable
    ) -> SymbolID {
        let property = symbols.define(
            kind: .property, name: name, fqName: fqName,
            declSite: nil, visibility: .public, flags: [.synthetic]
        )
        symbols.setParentSymbol(owner, for: property)
        return property
    }

    private func registerSyntheticKParameterProperty(
        named name: String,
        ownerSymbol: SymbolID,
        ownerFQName: [InternedString],
        propertyType: TypeID,
        externalLinkName: String,
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        let propertyName = interner.intern(name)
        let propertyFQName = ownerFQName + [propertyName]
        guard symbols.lookup(fqName: propertyFQName) == nil else { return }
        let propertySymbol = defineSyntheticReflectProperty(
            name: propertyName, fqName: propertyFQName, owner: ownerSymbol, symbols: symbols
        )
        symbols.setPropertyType(propertyType, for: propertySymbol)
        symbols.setExternalLinkName(externalLinkName, for: propertySymbol)
    }
}
