
extension DataFlowSemaPhase {
    func registerAtomicArrayFamily(
        packageFQName: [InternedString],
        className: String,
        constructorLinkName: String,
        valueType: TypeID,
        boolType: TypeID,
        unitType: TypeID,
        prefix: String,
        includeArithmetic: Bool,
        includeIndexOperators: Bool = true,
        includeIncrementAndGetAlias: Bool = false,
        includeGetAndIncrementAlias: Bool = false,
        includeGetAndDecrementAlias: Bool = false,
        includeGetAndSetAlias: Bool = false,
        includeGetAndAddAlias: Bool = false,
        includeDecrementAndGetAlias: Bool = false,
        includeAddAndGetAlias: Bool = false,
        symbols: SymbolTable,
        interner: StringInterner,
        types: TypeSystem
    ) {
        let symbol = ensureClassSymbol(
            named: className,
            in: packageFQName,
            symbols: symbols,
            interner: interner
        )
        let ownerType = types.make(.classType(ClassType(
            classSymbol: symbol,
            args: [],
            nullability: .nonNull
        )))
        symbols.setPropertyType(ownerType, for: symbol)

        registerAtomicConstructor(
            ownerSymbol: symbol,
            ownerType: ownerType,
            externalLinkName: constructorLinkName,
            paramType: types.intType,
            symbols: symbols,
            interner: interner
        )

        // Only the canonical primitive arrays declare Kotlin size accessors.
        // Keep the raw link on bootstrap and on legacy/Java array wrappers.
        let sizeName = interner.intern("size")
        let hasBundledSizeAccessor = packageFQName == ["kotlin", "concurrent", "atomics"].map(interner.intern)
            && BundledSyntheticStubRegistration.bundledIndex.contains(
                ownerFQName: packageFQName + [interner.intern(className)],
                name: sizeName,
                arity: 0
            )
        if !hasBundledSizeAccessor {
            registerAtomicReadOnlyProperty(
                ownerSymbol: symbol,
                propertyName: "size",
                valueType: types.intType,
                getterLinkName: "\(prefix)_size",
                symbols: symbols,
                interner: interner
            )
        }

        registerAtomicMember(
            ownerSymbol: symbol,
            ownerType: ownerType,
            name: "loadAt",
            externalLinkName: "\(prefix)_loadAt",
            returnType: valueType,
            parameters: [(name: "index", type: types.intType)],
            symbols: symbols,
            interner: interner
        )
        registerAtomicMember(
            ownerSymbol: symbol,
            ownerType: ownerType,
            name: "storeAt",
            externalLinkName: "\(prefix)_storeAt",
            returnType: unitType,
            parameters: [(name: "index", type: types.intType), (name: "value", type: valueType)],
            symbols: symbols,
            interner: interner
        )
        if includeIndexOperators {
            registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "get",
                externalLinkName: "\(prefix)_loadAt",
                returnType: valueType,
                parameters: [(name: "index", type: types.intType)],
                flags: [.synthetic, .operatorFunction],
                symbols: symbols,
                interner: interner
            )
            registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "set",
                externalLinkName: "\(prefix)_storeAt",
                returnType: unitType,
                parameters: [(name: "index", type: types.intType), (name: "value", type: valueType)],
                flags: [.synthetic, .operatorFunction],
                symbols: symbols,
                interner: interner
            )
        }
        registerAtomicMember(
            ownerSymbol: symbol,
            ownerType: ownerType,
            name: "exchangeAt",
            externalLinkName: "\(prefix)_exchangeAt",
            returnType: valueType,
            parameters: [(name: "index", type: types.intType), (name: "newValue", type: valueType)],
            symbols: symbols,
            interner: interner
        )
        if includeGetAndSetAlias {
            registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "getAndSet",
                externalLinkName: "\(prefix)_exchangeAt",
                returnType: valueType,
                parameters: [(name: "index", type: types.intType), (name: "newValue", type: valueType)],
                symbols: symbols,
                interner: interner
            )
        }
        registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "compareAndSetAt",
                externalLinkName: "\(prefix)_compareAndSetAt",
                returnType: boolType,
                parameters: [
                (name: "index", type: types.intType),
                (name: "expect", type: valueType),
                (name: "update", type: valueType),
            ],
            symbols: symbols,
            interner: interner
        )
        registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "compareAndExchangeAt",
                externalLinkName: "\(prefix)_compareAndExchangeAt",
                returnType: valueType,
                parameters: [
                (name: "index", type: types.intType),
                (name: "expect", type: valueType),
                (name: "update", type: valueType),
            ],
            symbols: symbols,
            interner: interner
        )

        if includeArithmetic {
            registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "fetchAndAddAt",
                externalLinkName: "\(prefix)_fetchAndAddAt",
                returnType: valueType,
                parameters: [(name: "index", type: types.intType), (name: "delta", type: valueType)],
                symbols: symbols,
                interner: interner
            )
            if includeGetAndAddAlias {
                registerAtomicMember(
                    ownerSymbol: symbol,
                    ownerType: ownerType,
                    name: "getAndAdd",
                    externalLinkName: "\(prefix)_fetchAndAddAt",
                    returnType: valueType,
                    parameters: [(name: "index", type: types.intType), (name: "delta", type: valueType)],
                    symbols: symbols,
                    interner: interner
                )
            }
            if includeIncrementAndGetAlias {
                registerAtomicMember(
                    ownerSymbol: symbol,
                    ownerType: ownerType,
                    name: "incrementAndGet",
                    externalLinkName: "\(prefix)_incrementAndFetchAt",
                    returnType: valueType,
                    parameters: [(name: "index", type: types.intType)],
                    symbols: symbols,
                    interner: interner
                )
            }
            if includeGetAndIncrementAlias {
                registerAtomicMember(
                    ownerSymbol: symbol,
                    ownerType: ownerType,
                    name: "getAndIncrement",
                    externalLinkName: "\(prefix)_fetchAndIncrementAt",
                    returnType: valueType,
                    parameters: [(name: "index", type: types.intType)],
                    symbols: symbols,
                    interner: interner
                )
            }
            if includeGetAndDecrementAlias {
                registerAtomicMember(
                    ownerSymbol: symbol,
                    ownerType: ownerType,
                    name: "getAndDecrement",
                    externalLinkName: "\(prefix)_fetchAndDecrementAt",
                    returnType: valueType,
                    parameters: [(name: "index", type: types.intType)],
                    symbols: symbols,
                    interner: interner
                )
            }
            if includeDecrementAndGetAlias {
                registerAtomicMember(
                    ownerSymbol: symbol,
                    ownerType: ownerType,
                    name: "decrementAndGet",
                    externalLinkName: "\(prefix)_decrementAndFetchAt",
                    returnType: valueType,
                    parameters: [(name: "index", type: types.intType)],
                    symbols: symbols,
                    interner: interner
                )
            }
            registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "addAndFetchAt",
                externalLinkName: "\(prefix)_addAndFetchAt",
                returnType: valueType,
                parameters: [(name: "index", type: types.intType), (name: "delta", type: valueType)],
                symbols: symbols,
                interner: interner
            )
            if includeAddAndGetAlias {
                registerAtomicMember(
                    ownerSymbol: symbol,
                    ownerType: ownerType,
                    name: "addAndGet",
                    externalLinkName: "\(prefix)_addAndFetchAt",
                    returnType: valueType,
                    parameters: [(name: "index", type: types.intType), (name: "delta", type: valueType)],
                    symbols: symbols,
                    interner: interner
                )
            }
            registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "fetchAndIncrementAt",
                externalLinkName: "\(prefix)_fetchAndIncrementAt",
                returnType: valueType,
                parameters: [(name: "index", type: types.intType)],
                symbols: symbols,
                interner: interner
            )
            registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "fetchAndDecrementAt",
                externalLinkName: "\(prefix)_fetchAndDecrementAt",
                returnType: valueType,
                parameters: [(name: "index", type: types.intType)],
                symbols: symbols,
                interner: interner
            )
            registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "incrementAndFetchAt",
                externalLinkName: "\(prefix)_incrementAndFetchAt",
                returnType: valueType,
                parameters: [(name: "index", type: types.intType)],
                symbols: symbols,
                interner: interner
            )
            registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "decrementAndFetchAt",
                externalLinkName: "\(prefix)_decrementAndFetchAt",
                returnType: valueType,
                parameters: [(name: "index", type: types.intType)],
                symbols: symbols,
                interner: interner
            )
        }
    }

    func registerAtomicRefArrayStub(
        packageFQName: [InternedString],
        className: String = "AtomicArray",
        constructorLinkName: String? = nil,
        includeIndexOperators: Bool = false,
        boolType: TypeID,
        unitType: TypeID,
        symbols: SymbolTable,
        interner: StringInterner,
        types: TypeSystem
    ) {
        let internedClassName = interner.intern(className)
        let ownerFQName = packageFQName + [internedClassName]
        let symbol = ensureClassSymbol(
            named: className,
            in: packageFQName,
            symbols: symbols,
            interner: interner
        )

        let typeParamSymbol = ensureSyntheticTypeParameterSymbol(
            named: "T",
            in: ownerFQName,
            symbols: symbols,
            interner: interner
        )
        let typeParamType = types.make(.typeParam(TypeParamType(symbol: typeParamSymbol, nullability: .nullable)))
        let ownerType = types.make(.classType(ClassType(
            classSymbol: symbol,
            args: [.invariant(typeParamType)],
            nullability: .nonNull
        )))
        types.setNominalTypeParameterSymbols([typeParamSymbol], for: symbol)
        types.setNominalTypeParameterVariances([.invariant], for: symbol)
        symbols.setPropertyType(ownerType, for: symbol)

        if let constructorLinkName {
            registerAtomicConstructor(
                ownerSymbol: symbol,
                ownerType: ownerType,
                externalLinkName: constructorLinkName,
                paramType: types.intType,
                typeParameterSymbols: [typeParamSymbol],
                classTypeParameterCount: 1,
                symbols: symbols,
                interner: interner
            )
        }

        // Canonical and Native Java reference arrays own source getters;
        // stdlib-free compilations still need the direct runtime bridge.
        let hasBundledSizeAccessor = (
            ownerFQName == ["kotlin", "concurrent", "atomics", "AtomicArray"].map(interner.intern)
                || ownerFQName == ["java", "util", "concurrent", "atomic", "AtomicReferenceArray"].map(interner.intern)
        ) && BundledSyntheticStubRegistration.bundledIndex.contains(
            ownerFQName: ownerFQName,
            name: interner.intern("size"),
            arity: 0
        )
        if !hasBundledSizeAccessor {
            registerAtomicReadOnlyProperty(
                ownerSymbol: symbol,
                propertyName: "size",
                valueType: types.intType,
                getterLinkName: "kk_atomic_ref_array_size",
                symbols: symbols,
                interner: interner
            )
        }

        registerAtomicMember(
            ownerSymbol: symbol,
            ownerType: ownerType,
            name: "loadAt",
            externalLinkName: "kk_atomic_ref_array_loadAt",
            returnType: typeParamType,
            parameters: [(name: "index", type: types.intType)],
            typeParameterSymbols: [typeParamSymbol],
            classTypeParameterCount: 1,
            symbols: symbols,
            interner: interner
        )

        registerAtomicMember(
            ownerSymbol: symbol,
            ownerType: ownerType,
            name: "storeAt",
            externalLinkName: "kk_atomic_ref_array_storeAt",
            returnType: unitType,
            parameters: [(name: "index", type: types.intType), (name: "value", type: typeParamType)],
            typeParameterSymbols: [typeParamSymbol],
            classTypeParameterCount: 1,
            symbols: symbols,
            interner: interner
        )
        if includeIndexOperators {
            registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "get",
                externalLinkName: "kk_atomic_ref_array_loadAt",
                returnType: typeParamType,
                parameters: [(name: "index", type: types.intType)],
                typeParameterSymbols: [typeParamSymbol],
                classTypeParameterCount: 1,
                flags: [.synthetic, .operatorFunction],
                symbols: symbols,
                interner: interner
            )
            registerAtomicMember(
                ownerSymbol: symbol,
                ownerType: ownerType,
                name: "set",
                externalLinkName: "kk_atomic_ref_array_storeAt",
                returnType: unitType,
                parameters: [(name: "index", type: types.intType), (name: "value", type: typeParamType)],
                typeParameterSymbols: [typeParamSymbol],
                classTypeParameterCount: 1,
                flags: [.synthetic, .operatorFunction],
                symbols: symbols,
                interner: interner
            )
        }

        registerAtomicMember(
            ownerSymbol: symbol,
            ownerType: ownerType,
            name: "exchangeAt",
            externalLinkName: "kk_atomic_ref_array_exchangeAt",
            returnType: typeParamType,
            parameters: [(name: "index", type: types.intType), (name: "newValue", type: typeParamType)],
            typeParameterSymbols: [typeParamSymbol],
            classTypeParameterCount: 1,
            symbols: symbols,
            interner: interner
        )
        registerAtomicMember(
            ownerSymbol: symbol,
            ownerType: ownerType,
            name: "compareAndSetAt",
            externalLinkName: "kk_atomic_ref_array_compareAndSetAt",
            returnType: boolType,
            parameters: [
                (name: "index", type: types.intType),
                (name: "expect", type: typeParamType),
                (name: "update", type: typeParamType),
            ],
            typeParameterSymbols: [typeParamSymbol],
            classTypeParameterCount: 1,
            symbols: symbols,
            interner: interner
        )

        registerAtomicMember(
            ownerSymbol: symbol,
            ownerType: ownerType,
            name: "compareAndExchangeAt",
            externalLinkName: "kk_atomic_ref_array_compareAndExchangeAt",
            returnType: typeParamType,
            parameters: [
                (name: "index", type: types.intType),
                (name: "expect", type: typeParamType),
                (name: "update", type: typeParamType),
            ],
            typeParameterSymbols: [typeParamSymbol],
            classTypeParameterCount: 1,
            symbols: symbols,
            interner: interner
        )
    }
}
