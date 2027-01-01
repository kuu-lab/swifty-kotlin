
extension DataFlowSemaPhase {
    func registerSyntheticEnumStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let kotlinPkg: [InternedString] = [interner.intern("kotlin")]
        if symbols.lookup(fqName: kotlinPkg) == nil {
            _ = symbols.define(
                kind: .package, name: interner.intern("kotlin"), fqName: kotlinPkg,
                declSite: nil, visibility: .public, flags: [.synthetic]
            )
        }
        let kotlinCollectionsPkg: [InternedString] = [interner.intern("kotlin"), interner.intern("collections")]
        if symbols.lookup(fqName: kotlinCollectionsPkg) == nil {
            _ = symbols.define(
                kind: .package, name: interner.intern("collections"), fqName: kotlinCollectionsPkg,
                declSite: nil, visibility: .public, flags: [.synthetic]
            )
        }
        let kotlinEnumsPkg: [InternedString] = [interner.intern("kotlin"), interner.intern("enums")]
        if symbols.lookup(fqName: kotlinEnumsPkg) == nil {
            _ = symbols.define(
                kind: .package, name: interner.intern("enums"), fqName: kotlinEnumsPkg,
                declSite: nil, visibility: .public, flags: [.synthetic]
            )
        }

        // Bootstrap kotlin.Enum<T> with name: String, ordinal: Int. KSP-732
        // and KSP-837 declare the nominal class and its six public members in
        // `Stdlib/kotlin/Enum.kt`; bundle loading reuses this shell and its
        // source-backed members replace the fallback properties below. Keep
        // the shell's type parameter in the TypeSystem so header collection
        // does not define a fresh, orphaned `kotlin.Enum.$<id>.T`.
        let enumName = interner.intern("Enum")
        let enumFQName = kotlinPkg + [enumName]
        let enumSymbol = ensureEnumClassSymbol(symbols: symbols, interner: interner, kotlinPkg: kotlinPkg)
        let ensureEnumTypeParameters = { [self] in
            if types.nominalTypeParameterSymbols(for: enumSymbol).isEmpty {
                let enumTypeParamSymbol = ensureSyntheticTypeParameterSymbol(
                    named: "T", in: enumFQName, symbols: symbols, interner: interner
                )
                types.setNominalTypeParameterSymbols([enumTypeParamSymbol], for: enumSymbol)
                types.setNominalTypeParameterVariances([.invariant], for: enumSymbol)
            }
        }
        if !symbols.deferUntilAfterImportedShellMaterializes(enumSymbol, work: ensureEnumTypeParameters) {
            ensureEnumTypeParameters()
        }
        // `Enum<T>` is `Comparable<T>` with a concrete final `compareTo`
        // (Stdlib/kotlin/Enum.kt). The synthetic shell used when that source
        // does not participate (JVM stdlib build, --no-stdlib) carried
        // neither, so the abstract-member completeness check believed every
        // enum entry still owed `compareTo` (KUU-3764).
        let registerComparableContract = { [self] in
            registerEnumComparableContract(
                symbols: symbols,
                types: types,
                interner: interner,
                enumSymbol: enumSymbol,
                enumFQName: enumFQName,
                kotlinPkg: kotlinPkg
            )
        }
        if !symbols.deferUntilAfterImportedShellMaterializes(enumSymbol, work: registerComparableContract) {
            registerComparableContract()
        }
        registerEnumNameOrdinalProperties(
            symbols: symbols,
            types: types,
            interner: interner,
            enumSymbol: enumSymbol,
            enumFQName: kotlinPkg + [interner.intern("Enum")]
        )

        let enumEntriesInterfaceSymbol = ensureEnumEntriesInterface(
            symbols: symbols,
            types: types,
            interner: interner,
            kotlinEnumsPkg: kotlinEnumsPkg,
            kotlinCollectionsPkg: kotlinCollectionsPkg
        )
        registerEnumEntriesGetOperator(
            symbols: symbols,
            types: types,
            interner: interner,
            kotlinEnumsPkg: kotlinEnumsPkg,
            enumEntriesSymbol: enumEntriesInterfaceSymbol
        )

    }

    private func ensureEnumClassSymbol(
        symbols: SymbolTable,
        interner: StringInterner,
        kotlinPkg: [InternedString]
    ) -> SymbolID {
        let enumName = interner.intern("Enum")
        let enumFQName = kotlinPkg + [enumName]
        if let existing = symbols.lookup(fqName: enumFQName) {
            return existing
        }
        let symbol = symbols.define(
            kind: .class,
            name: enumName,
            fqName: enumFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .abstractType]
        )
        if let pkg = symbols.lookup(fqName: kotlinPkg), pkg != .invalid {
            symbols.setParentSymbol(pkg, for: symbol)
        }
        return symbol
    }

    private func registerEnumComparableContract(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        enumSymbol: SymbolID,
        enumFQName: [InternedString],
        kotlinPkg: [InternedString]
    ) {
        guard let comparableSymbol = types.comparableInterfaceSymbol
            ?? symbols.lookup(fqName: kotlinPkg + [interner.intern("Comparable")])
        else { return }

        if !symbols.directSupertypes(for: enumSymbol).contains(comparableSymbol) {
            symbols.setDirectSupertypes(
                symbols.directSupertypes(for: enumSymbol) + [comparableSymbol],
                for: enumSymbol
            )
        }
        if !types.directNominalSupertypes(for: enumSymbol).contains(comparableSymbol) {
            types.setNominalDirectSupertypes(
                types.directNominalSupertypes(for: enumSymbol) + [comparableSymbol],
                for: enumSymbol
            )
        }

        guard let tParamSymbol = types.nominalTypeParameterSymbols(for: enumSymbol).first
        else { return }
        let tParamType = types.make(.typeParam(TypeParamType(symbol: tParamSymbol, nullability: .nonNull)))
        if symbols.supertypeTypeArgs(for: enumSymbol, supertype: comparableSymbol).isEmpty {
            let comparableArgs: [TypeArg] = [.in(tParamType)]
            symbols.setSupertypeTypeArgs(comparableArgs, for: enumSymbol, supertype: comparableSymbol)
            types.setNominalSupertypeTypeArgs(comparableArgs, for: enumSymbol, supertype: comparableSymbol)
        }
        registerEnumCompareToMember(
            symbols: symbols,
            types: types,
            interner: interner,
            enumSymbol: enumSymbol,
            enumFQName: enumFQName,
            tParamSymbol: tParamSymbol,
            tParamType: tParamType
        )
    }

    private func registerEnumCompareToMember(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        enumSymbol: SymbolID,
        enumFQName: [InternedString],
        tParamSymbol: SymbolID,
        tParamType: TypeID
    ) {
        let compareToName = interner.intern("compareTo")
        let compareToFQName = enumFQName + [compareToName]
        guard !BundledSyntheticStubRegistration.bundledIndex.contains(
            ownerFQName: enumFQName,
            name: compareToName,
            arity: 1
        ), symbols.lookupAll(fqName: compareToFQName)
            .compactMap({ symbols.symbol($0) })
            .allSatisfy({ $0.kind != .function })
        else { return }

        let otherName = interner.intern("other")
        let otherParam = symbols.define(
            kind: .valueParameter,
            name: otherName,
            fqName: compareToFQName + [otherName],
            declSite: nil,
            visibility: .private,
            flags: [.synthetic]
        )
        symbols.setPropertyType(tParamType, for: otherParam)
        let enumReceiver = types.make(.classType(ClassType(
            classSymbol: enumSymbol,
            args: [.invariant(tParamType)],
            nullability: .nonNull
        )))
        let compareToSymbol = symbols.define(
            kind: .function,
            name: compareToName,
            fqName: compareToFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .operatorFunction, .overrideMember, .finalMember]
        )
        symbols.setParentSymbol(enumSymbol, for: compareToSymbol)
        symbols.setParentSymbol(compareToSymbol, for: otherParam)
        symbols.setExternalLinkName("kk_enum_compareTo", for: compareToSymbol)
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: enumReceiver,
                parameterTypes: [tParamType],
                returnType: types.intType,
                isSuspend: false,
                valueParameterSymbols: [otherParam],
                valueParameterHasDefaultValues: [false],
                valueParameterIsVararg: [false],
                typeParameterSymbols: [tParamSymbol],
                classTypeParameterCount: 1
            ),
            for: compareToSymbol
        )
    }

    private func defineSyntheticEnumProperty(
        _ name: InternedString, type: TypeID, owner: SymbolID,
        fqName: [InternedString], symbols: SymbolTable
    ) -> SymbolID {
        let property = symbols.define(
            kind: .property,
            name: name,
            fqName: fqName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(owner, for: property)
        symbols.setPropertyType(type, for: property)
        return property
    }

    private func registerEnumNameOrdinalProperties(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        enumSymbol: SymbolID,
        enumFQName: [InternedString]
    ) {
        let stringType = types.stringType
        let intType = types.make(.primitive(.int, .nonNull))

        func ensureProperty(name: String, returnType: TypeID) {
            let nameInterned = interner.intern(name)
            // Prefer the bundled Enum.kt declarations but retain these
            // fields for the synthetic Enum shell used without the stdlib.
            guard !BundledSyntheticStubRegistration.bundledIndex.contains(
                ownerFQName: enumFQName,
                name: nameInterned,
                arity: 0
            ) else { return }
            let fqName = enumFQName + [nameInterned]
            guard symbols.lookupAll(fqName: fqName).compactMap({ symbols.symbol($0) }).allSatisfy({ $0.kind != .property }) else {
                return
            }
            _ = defineSyntheticEnumProperty(
                nameInterned, type: returnType, owner: enumSymbol, fqName: fqName, symbols: symbols
            )
        }

        ensureProperty(name: "name", returnType: stringType)
        ensureProperty(name: "ordinal", returnType: intType)
    }

    private func ensureEnumEntriesInterface(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinEnumsPkg: [InternedString],
        kotlinCollectionsPkg: [InternedString]
    ) -> SymbolID {
        let enumEntriesName = interner.intern("EnumEntries")
        let enumEntriesFQName = kotlinEnumsPkg + [enumEntriesName]
        let tParamName = interner.intern("T")
        let tParamFQName = enumEntriesFQName + [tParamName]

        let enumEntriesSymbol: SymbolID
        if let existing = symbols.lookup(fqName: enumEntriesFQName) {
            enumEntriesSymbol = existing
        } else {
            _ = symbols.define(
                kind: .typeParameter,
                name: tParamName,
                fqName: tParamFQName,
                declSite: nil,
                visibility: .private,
                flags: []
            )
            enumEntriesSymbol = symbols.define(
                kind: .interface,
                name: enumEntriesName,
                fqName: enumEntriesFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            if let pkg = symbols.lookup(fqName: kotlinEnumsPkg), pkg != .invalid {
                symbols.setParentSymbol(pkg, for: enumEntriesSymbol)
            }
        }

        guard let tParamSymbol = symbols.lookup(fqName: tParamFQName),
              let listInterfaceSymbol = symbols.lookupNominal(fqName: kotlinCollectionsPkg + [interner.intern("List")])
        else {
            return enumEntriesSymbol
        }
        let tParamType = types.make(.typeParam(TypeParamType(symbol: tParamSymbol, nullability: .nonNull)))
        types.setNominalTypeParameterSymbols([tParamSymbol], for: enumEntriesSymbol)
        types.setNominalTypeParameterVariances([.out], for: enumEntriesSymbol)
        symbols.setDirectSupertypes([listInterfaceSymbol], for: enumEntriesSymbol)
        types.setNominalDirectSupertypes([listInterfaceSymbol], for: enumEntriesSymbol)
        symbols.setSupertypeTypeArgs([.out(tParamType)], for: enumEntriesSymbol, supertype: listInterfaceSymbol)
        types.setNominalSupertypeTypeArgs([.out(tParamType)], for: enumEntriesSymbol, supertype: listInterfaceSymbol)

        return enumEntriesSymbol
    }

    /// Registers `operator fun get(index: Int): T` on `EnumEntries<T>`.
    ///
    /// `EnumEntries<T>` has no declared members or supertypes (see
    /// `ensureEnumEntriesInterface`), so without an owned `get`, indexed access
    /// (`entries[0]`) finds no `operator fun get` candidate in Sema and the KIR
    /// indexed-access lowering falls back to the generic built-in path, which
    /// always emits `kk_array_get` regardless of the receiver's actual runtime
    /// representation. `entries`'s runtime representation is a `RuntimeListBox`
    /// (`kk_enum_make_entries_list_cached`), not a `RuntimeArrayBox`, so that
    /// fallback panics at runtime (BUG-178). EnumEntries uses a dedicated
    /// checked bridge because its get contract throws on an invalid index.
    private func registerEnumEntriesGetOperator(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinEnumsPkg: [InternedString],
        enumEntriesSymbol: SymbolID
    ) {
        let enumEntriesFQName = kotlinEnumsPkg + [interner.intern("EnumEntries")]
        let tParamFQName = enumEntriesFQName + [interner.intern("T")]
        guard let tParamSymbol = symbols.lookup(fqName: tParamFQName) else { return }

        let getName = interner.intern("get")
        let getFQName = enumEntriesFQName + [getName]
        guard symbols.lookup(fqName: getFQName) == nil else { return }

        let tParamType = types.make(.typeParam(TypeParamType(symbol: tParamSymbol, nullability: .nonNull)))
        let receiverType = types.make(.classType(ClassType(
            classSymbol: enumEntriesSymbol,
            args: [.out(tParamType)],
            nullability: .nonNull
        )))
        let getSymbol = symbols.define(
            kind: .function,
            name: getName,
            fqName: getFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .operatorFunction, .throwingFunction]
        )
        symbols.setParentSymbol(enumEntriesSymbol, for: getSymbol)
        symbols.setExternalLinkName("__kk_enum_entries_get", for: getSymbol)
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: receiverType,
                parameterTypes: [types.intType],
                returnType: tParamType,
                canThrow: true,
                typeParameterSymbols: [tParamSymbol],
                classTypeParameterCount: 1
            ),
            for: getSymbol
        )
    }

    func collectSyntheticEnumEntryProperties(
        ownerSymbol: SymbolID,
        ownerFQName: [InternedString],
        symbols: SymbolTable,
        types: TypeSystem,
        scope: Scope,
        interner: StringInterner
    ) {
        let stringType = types.stringType
        let intType = types.make(.primitive(.int, .nonNull))

        for (name, returnType) in [("name", stringType), ("ordinal", intType)] {
            let nameInterned = interner.intern(name)
            let fqName = ownerFQName + [nameInterned]
            guard symbols.lookupAll(fqName: fqName).compactMap({ symbols.symbol($0) }).allSatisfy({ $0.kind != .property }) else {
                continue
            }
            let propSymbol = defineSyntheticEnumProperty(
                nameInterned, type: returnType, owner: ownerSymbol, fqName: fqName, symbols: symbols
            )
            scope.insert(propSymbol)
        }
    }

    func collectSyntheticEnumValuesMember(
        ownerSymbol: SymbolID,
        ownerFQName: [InternedString],
        enumType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        scope: Scope,
        interner: StringInterner
    ) {
        if !BundledSyntheticStubRegistration.bundledIndex.contains(
            ownerFQName: ownerFQName, name: interner.intern("valueOf"), arity: 1
        ) {
            scope.insert(symbols.registerEnumValueOf(
                owner: ownerSymbol, enumType: enumType, types: types, interner: interner
            ))
        }
        let valuesName = interner.intern("values")
        guard !BundledSyntheticStubRegistration.bundledIndex.contains(
            ownerFQName: ownerFQName,
            name: valuesName,
            arity: 0
        ) else {
            return
        }
        let valuesFQName = ownerFQName + [valuesName]
        let existingFunctions = symbols.lookupAll(fqName: valuesFQName).compactMap { symbolID in
            symbols.symbol(symbolID).map { (symbolID, $0) }
        }.filter { id, symbol in
            guard symbol.kind == .function, symbol.flags.contains(.synthetic),
                  let signature = symbols.functionSignature(for: id) else { return false }
            return signature.receiverType == nil && signature.parameterTypes.isEmpty
        }
        guard !existingFunctions.contains(where: { symbols.parentSymbol(for: $0.0) == ownerSymbol }) else {
            return
        }
        let arrayFQName = [interner.intern("kotlin"), interner.intern("Array")]
        guard let arraySymbol = symbols.lookup(fqName: arrayFQName) else {
            return
        }
        let arrayType = types.make(.classType(ClassType(
            classSymbol: arraySymbol,
            args: [.invariant(enumType)],
            nullability: .nonNull
        )))
        if symbols.symbol(ownerSymbol)?.flags.contains(.actualDeclaration) == true,
           let expectStub = existingFunctions.first(where: { candidate in
               guard candidate.1.flags.contains(.synthetic),
                     let parent = symbols.parentSymbol(for: candidate.0),
                     let parentSymbol = symbols.symbol(parent)
               else {
                   return false
               }
               return parentSymbol.flags.contains(.expectDeclaration)
           }) {
            symbols.setParentSymbol(ownerSymbol, for: expectStub.0)
            symbols.setFunctionSignature(
                FunctionSignature(parameterTypes: [], returnType: arrayType, isSuspend: false),
                for: expectStub.0
            )
            scope.insert(expectStub.0)
            return
        }
        guard existingFunctions.isEmpty else { return }
        let funcSymbol = symbols.define(
            kind: .function,
            name: valuesName,
            fqName: valuesFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .static]
        )
        symbols.setParentSymbol(ownerSymbol, for: funcSymbol)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [],
                returnType: arrayType,
                isSuspend: false
            ),
            for: funcSymbol
        )
        scope.insert(funcSymbol)
    }

    func collectSyntheticEnumCompanionMembers(
        ownerSymbol: SymbolID,
        ownerFQName: [InternedString],
        companionSymbol _: SymbolID,
        companionFQName _: [InternedString],
        enumType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        scope _: Scope,
        interner: StringInterner
    ) {
        let enumEntriesName = interner.intern("EnumEntries")
        let enumEntriesFQName = [interner.intern("kotlin"), interner.intern("enums"), enumEntriesName]
        guard let enumEntriesSymbol = symbols.lookup(fqName: enumEntriesFQName) else { return }

        let entriesName = interner.intern("entries")
        let entriesFQName = ownerFQName + [entriesName]
        // Always synthesize `entries` on the enum class: Kotlin generates it
        // unconditionally and lets ordinary member-scope order shadow it, so a
        // user instance property (for example a primary-constructor
        // `val entries`) coexists with the synthetic and keeps winning
        // instance lookups. Only an already-registered static `entries` (an
        // imported or re-registered stub) suppresses a second definition.
        let hasStaticEntries = symbols.lookupAll(fqName: entriesFQName).contains { candidate in
            guard let candidateSymbol = symbols.symbol(candidate) else { return false }
            return candidateSymbol.kind == .property && candidateSymbol.flags.contains(.static)
        }
        if !hasStaticEntries {
            let entriesType = types.make(.classType(ClassType(
                classSymbol: enumEntriesSymbol,
                args: [.invariant(enumType)],
                nullability: .nonNull
            )))
            let propSymbol = symbols.define(
                kind: .property,
                name: entriesName,
                fqName: entriesFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic, .static]
            )
            // `define` may return an existing symbol at this FQName — only
            // annotate the one that is actually the synthetic stub so a
            // user-declared `entries` keeps its own type and ownership.
            if symbols.symbol(propSymbol)?.flags.contains(.synthetic) == true {
                symbols.setParentSymbol(ownerSymbol, for: propSymbol)
                symbols.setPropertyType(entriesType, for: propSymbol)
            }
        }
    }
}

extension SymbolTable {
    func generatedEnumFunction(
        owner: SymbolID, name: InternedString, parameterTypes: [TypeID], returnType: TypeID,
        receiverType: TypeID? = nil
    ) -> SymbolID? {
        guard let ownerSymbol = symbol(owner) else { return nil }
        let candidates = lookupAll(fqName: ownerSymbol.fqName + [name]).filter { candidate in
            guard let function = symbol(candidate), function.kind == .function,
                  function.visibility == .public, function.flags.contains(.synthetic),
                  function.flags.contains(.static) || function.flags.contains(.importedLibrary),
                  let parent = parentSymbol(for: candidate), parent == owner || actualSymbol(for: parent) == owner,
                  let signature = functionSignature(for: candidate), !signature.isSuspend,
                  signature.typeParameterSymbols.isEmpty, signature.contextReceiverTypes.isEmpty,
                  signature.contextParameterTypes.isEmpty, signature.receiverType == receiverType,
                  signature.parameterTypes == parameterTypes, signature.returnType == returnType,
                  !signature.valueParameterIsVararg.contains(true),
                  !signature.valueParameterHasDefaultValues.contains(true)
            else { return false }
            return !function.flags.contains(.importedLibrary)
                || importedKotlinCallableBodyOrigin(for: candidate) != .compiledSource
        }
        return candidates.count == 1 ? candidates[0] : nil
    }

    func generatedEnumEntriesGetter(
        for owner: SymbolID, named name: InternedString, returning type: TypeID
    ) -> SymbolID? {
        let owners = [owner, companionObjectSymbol(for: owner)].compactMap { $0 }
        for candidate in owners {
            if let getter = generatedEnumFunction(owner: candidate, name: name, parameterTypes: [], returnType: type) {
                return getter
            }
        }
        return nil
    }

    func generatedEnumStaticFunction(
        for owner: SymbolID, named name: InternedString, types: TypeSystem, interner: StringInterner
    ) -> SymbolID? {
        guard symbol(owner)?.kind == .enumClass else { return nil }
        let enumType = types.make(.classType(ClassType(classSymbol: owner)))
        if name == interner.intern("valueOf") {
            return generatedEnumFunction(
                owner: owner, name: name, parameterTypes: [types.stringType], returnType: enumType
            )
        }
        guard name == interner.intern("values"),
              let array = lookup(fqName: [interner.intern("kotlin"), interner.intern("Array")])
        else { return nil }
        let arrayType = types.make(.classType(ClassType(classSymbol: array, args: [.invariant(enumType)])))
        return generatedEnumFunction(owner: owner, name: name, parameterTypes: [], returnType: arrayType)
    }

    func generatedEnumValueOf(
        for owner: SymbolID, types: TypeSystem, interner: StringInterner
    ) -> (function: SymbolID, receiver: SymbolID?)? {
        guard symbol(owner)?.kind == .enumClass else { return nil }
        let enumType = types.make(.classType(ClassType(classSymbol: owner)))
        let name = interner.intern("valueOf")
        if let target = generatedEnumStaticFunction(for: owner, named: name, types: types, interner: interner) {
            return (target, nil)
        }
        guard let companion = companionObjectSymbol(for: owner),
              let legacy = generatedEnumFunction(
                  owner: companion, name: name, parameterTypes: [types.stringType], returnType: enumType,
                  receiverType: types.make(.classType(ClassType(classSymbol: companion)))
              ),
              let parameter = functionSignature(for: legacy)?.valueParameterSymbols.first,
              symbol(parameter)?.name == interner.intern("name")
        else { return nil }
        return (legacy, companion)
    }

    @discardableResult
    func registerEnumValueOf(
        owner: SymbolID, enumType: TypeID, types: TypeSystem, interner: StringInterner
    ) -> SymbolID {
        if let existing = generatedEnumValueOf(for: owner, types: types, interner: interner) {
            if existing.receiver == nil {
                insertFlags(.static, for: existing.function)
            }
            return existing.function
        }
        let name = interner.intern("valueOf")
        let fqName = (symbol(owner)?.fqName ?? []) + [name]
        let parameterName = interner.intern("value")
        let function = define(
            kind: .function, name: name, fqName: fqName, declSite: nil,
            visibility: .public, flags: [.synthetic, .static]
        )
        setParentSymbol(owner, for: function)
        let parameter = define(
            kind: .valueParameter, name: parameterName, fqName: fqName + [parameterName],
            declSite: nil, visibility: .private, flags: [.synthetic]
        )
        setParentSymbol(function, for: parameter)
        setFunctionSignature(FunctionSignature(
            parameterTypes: [types.stringType], returnType: enumType, isSuspend: false,
            valueParameterSymbols: [parameter], valueParameterHasDefaultValues: [false],
            valueParameterIsVararg: [false]
        ), for: function)
        return function
    }
}
