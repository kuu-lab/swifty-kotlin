/// The selected iterator interface owns the nominal type; a same-name
/// factory is only a callable. Keep bootstrap and use-site lookup aligned.
func lookupCollectionIteratorInterface(fqName: [InternedString], symbols: SymbolTable) -> SymbolID? {
    symbols.lookupAll(fqName: fqName).first { symbols.symbol($0)?.kind == .interface }
}

extension DataFlowSemaPhase {
    /// A same-name factory is a callable, not the abstract class that owns
    /// constructors, type parameters, and collection inheritance.
    func ensureSyntheticAbstractCollectionClass(
        name: InternedString,
        fqName: [InternedString],
        symbols: SymbolTable
    ) -> SymbolID {
        if let existing = symbols.lookupAll(fqName: fqName).first(where: {
            symbols.symbol($0)?.kind == .class
        }) {
            return existing
        }
        return symbols.define(
            kind: .class, name: name, fqName: fqName, declSite: nil,
            visibility: .public, flags: [.synthetic, .abstractType]
        )
    }

    func ensureSyntheticAbstractCollectionTypeParameter(
        owner: SymbolID,
        fqName: [InternedString],
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> SymbolID {
        // Keep the legacy binder spelling unless a same-name factory can own
        // that spelling. Reuse an already registered class binder; otherwise
        // use the ordinary class-header owner namespace for a collision.
        if symbols.lookupAll(fqName: fqName).contains(where: {
            symbols.symbol($0)?.kind == .function
        }) {
            if let existing = types.nominalTypeParameterSymbols(for: owner).first {
                return existing
            }
            let name = interner.intern("E")
            if !symbols.lookupAll(fqName: fqName + [name]).isEmpty {
                return symbols.define(
                    kind: .typeParameter, name: name,
                    fqName: fqName + [interner.intern("$class\(owner.rawValue)"), name],
                    declSite: nil, visibility: .private, flags: []
                )
            }
        }
        return ensureSyntheticTypeParameterSymbol(
            named: "E", in: fqName, symbols: symbols, interner: interner
        )
    }

    func registerSyntheticAbstractCollectionConstructor(
        ownerSymbol: SymbolID,
        ownerFQName: [InternedString],
        ownerType: TypeID,
        typeParameterSymbol: SymbolID,
        symbols: SymbolTable,
        interner: StringInterner
    ) {
        let initName = interner.intern("<init>")
        let initFQName = ownerFQName + [initName]
        if symbols.lookup(fqName: initFQName) == nil {
            let initSymbol = symbols.define(
                kind: .constructor,
                name: initName,
                fqName: initFQName,
                declSite: nil,
                visibility: .protected,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(ownerSymbol, for: initSymbol)
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: nil,
                    parameterTypes: [],
                    returnType: ownerType,
                    valueParameterSymbols: [],
                    valueParameterHasDefaultValues: [],
                    valueParameterIsVararg: [],
                    typeParameterSymbols: [typeParameterSymbol],
                    classTypeParameterCount: 1
                ),
                for: initSymbol
            )
        }
    }

    private func registerSyntheticCollectionType(
        owner: SymbolID,
        in ownerFQName: [InternedString],
        variance: TypeVariance,
        supertypes: [(parent: SymbolID, variance: TypeVariance)],
        typeParameterSymbol: SymbolID? = nil,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> (symbol: SymbolID, type: TypeID) {
        let typeParameter = typeParameterSymbol ?? ensureSyntheticTypeParameterSymbol(
            named: "E",
            in: ownerFQName,
            symbols: symbols,
            interner: interner
        )
        let type = types.make(.typeParam(TypeParamType(symbol: typeParameter, nullability: .nonNull)))
        types.setNominalTypeParameterSymbols([typeParameter], for: owner)
        types.setNominalTypeParameterVariances([variance], for: owner)

        let parents = supertypes.map(\.parent)
        symbols.setDirectSupertypes(parents, for: owner)
        types.setNominalDirectSupertypes(parents, for: owner)
        for supertype in supertypes {
            let argument: TypeArg
            switch supertype.variance {
            case .invariant: argument = .invariant(type)
            case .out: argument = .out(type)
            case .in: argument = .in(type)
            }
            symbols.setSupertypeTypeArgs([argument], for: owner, supertype: supertype.parent)
            types.setNominalSupertypeTypeArgs([argument], for: owner, supertype: supertype.parent)
        }
        return (typeParameter, type)
    }
}


extension DataFlowSemaPhase {
    func registerSyntheticCollectionStub(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinCollectionsPkg: [InternedString],
        iterableInterfaceSymbol: SymbolID
    ) -> SymbolID {
        let collectionName = interner.intern("Collection")
        let collectionFQName = kotlinCollectionsPkg + [collectionName]
        let collectionInterfaceSymbol: SymbolID = if let existing = symbols.lookup(fqName: collectionFQName) {
            existing
        } else {
            symbols.define(
                kind: .interface,
                name: collectionName,
                fqName: collectionFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        let (typeParamSymbol, typeParamType) = registerSyntheticCollectionType(
            owner: collectionInterfaceSymbol,
            in: collectionFQName,
            variance: .out,
            supertypes: [(parent: iterableInterfaceSymbol, variance: .out)],
            symbols: symbols,
            types: types,
            interner: interner
        )

        let collectionReceiverType = types.make(.classType(ClassType(
            classSymbol: collectionInterfaceSymbol,
            args: [.out(typeParamType)],
            nullability: .nonNull
        )))

        func defineCollectionFunctionMember(
            name: String,
            parameterTypes: [TypeID],
            returnType: TypeID,
            flags: SymbolFlags,
            valueParameterNames: [String] = [],
            externalLinkName: String? = nil
        ) {
            let memberName = interner.intern(name)
            let memberFQName = collectionFQName + [memberName]
            // Native interface members are not displaced by same-shaped extensions.
            guard symbols.lookup(fqName: memberFQName) == nil else { return }
            let memberSymbol = symbols.define(
                kind: .function,
                name: memberName,
                fqName: memberFQName,
                declSite: nil,
                visibility: .public,
                flags: flags
            )
            symbols.setParentSymbol(collectionInterfaceSymbol, for: memberSymbol)
            if let externalLinkName {
                symbols.setExternalLinkName(externalLinkName, for: memberSymbol)
            }
            let valueParameterSymbols = defineSyntheticCollectionValueParameters(
                names: valueParameterNames, memberSymbol: memberSymbol,
                memberFQName: memberFQName, symbols: symbols, interner: interner
            )
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: collectionReceiverType,
                    parameterTypes: parameterTypes,
                    returnType: returnType,
                    valueParameterSymbols: valueParameterSymbols,
                    valueParameterHasDefaultValues: Array(repeating: false, count: valueParameterSymbols.count),
                    valueParameterIsVararg: Array(repeating: false, count: valueParameterSymbols.count),
                    typeParameterSymbols: [typeParamSymbol],
                    classTypeParameterCount: 1
                ),
                for: memberSymbol
            )
        }

        let sizeName = interner.intern("size")
        let sizeFQName = collectionFQName + [sizeName]
        if symbols.lookup(fqName: sizeFQName) == nil {
            let sizeSymbol = symbols.define(
                kind: .property,
                name: sizeName,
                fqName: sizeFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(collectionInterfaceSymbol, for: sizeSymbol)
            symbols.setExternalLinkName("__kk_collection_size", for: sizeSymbol)
            symbols.setPropertyType(types.intType, for: sizeSymbol)
        }

        // BUG-166: needs externalLinkName for the same reason as `contains`
        // below — without it, calling isEmpty() through a `Collection<T>`-typed
        // (rather than concrete `List<T>`/`Set<T>`-typed) receiver requires
        // virtual itable dispatch, which the built-in List/Set runtime boxes
        // never register for.
        defineCollectionFunctionMember(
            name: "isEmpty",
            parameterTypes: [],
            returnType: types.booleanType,
            flags: [.synthetic],
            externalLinkName: "__kk_collection_isEmpty_checked"
        )

        // Variance note: Collection declares `out E`, but contains() uses E in
        // parameter (contravariant) position. This matches Kotlin's own declaration
        // where `contains` has `@UnsafeVariance E` — the mismatch is intentional.
        //
        // BUG-166: externalLinkName is required here, not optional. Without it,
        // a call through a `Collection<T>`-typed receiver (as opposed to a
        // concrete `List<T>`/`Set<T>`-typed one, which resolves `contains`
        // through the name-based collection dispatch fallback before this
        // member is ever considered) binds to this member as a real
        // `chosenCallee` and requires virtual itable dispatch — but the
        // built-in List/Set runtime boxes never register themselves into the
        // itable system (they bypass kk_object_new construction entirely), so
        // dispatch panics with KSWIFTK-RUNTIME-0001 ("method not found in
        // vtable/itable"). Setting externalLinkName makes
        // CallLowerer+MemberCallDefaultsAndResolution.tryEmitVirtualDispatch
        // skip virtual dispatch and call the (already receiver-type-agnostic)
        // kk_op_contains directly instead.
        defineCollectionFunctionMember(
            name: "contains",
            parameterTypes: [typeParamType],
            returnType: types.booleanType,
            flags: [.synthetic, .operatorFunction],
            valueParameterNames: ["element"],
            externalLinkName: "kk_op_contains"
        )

        let iteratorFQName = kotlinCollectionsPkg + [interner.intern("Iterator")]
        if let iteratorSymbol = lookupCollectionIteratorInterface(fqName: iteratorFQName, symbols: symbols) {
            let iteratorReturnType = types.make(.classType(ClassType(
                classSymbol: iteratorSymbol,
                args: [.out(typeParamType)],
                nullability: .nonNull
            )))
            defineCollectionFunctionMember(
                name: "iterator",
                parameterTypes: [],
                returnType: iteratorReturnType,
                flags: [.synthetic, .operatorFunction],
                externalLinkName: "kk_list_iterator"
            )
        }

        let collectionParameterType = types.make(.classType(ClassType(
            classSymbol: collectionInterfaceSymbol,
            args: [.out(typeParamType)],
            nullability: .nonNull
        )))
        defineCollectionFunctionMember(
            name: "containsAll",
            parameterTypes: [collectionParameterType],
            returnType: types.booleanType,
            flags: [.synthetic],
            valueParameterNames: ["elements"],
            externalLinkName: "__kk_collection_containsAll_checked"
        )

        return collectionInterfaceSymbol
    }

    func registerSyntheticAbstractCollectionStub(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinCollectionsPkg: [InternedString],
        collectionInterfaceSymbol: SymbolID
    ) -> SymbolID {
        let abstractCollectionName = interner.intern("AbstractCollection")
        let abstractCollectionFQName = kotlinCollectionsPkg + [abstractCollectionName]
        let abstractCollectionSymbol = ensureSyntheticAbstractCollectionClass(
            name: abstractCollectionName, fqName: abstractCollectionFQName, symbols: symbols
        )

        let (typeParamSymbol, typeParamType) = registerSyntheticCollectionType(
            owner: abstractCollectionSymbol,
            in: abstractCollectionFQName,
            variance: .out,
            supertypes: [(parent: collectionInterfaceSymbol, variance: .out)],
            typeParameterSymbol: ensureSyntheticAbstractCollectionTypeParameter(
                owner: abstractCollectionSymbol, fqName: abstractCollectionFQName,
                symbols: symbols, types: types, interner: interner
            ),
            symbols: symbols,
            types: types,
            interner: interner
        )

        let abstractCollectionType = types.make(.classType(ClassType(
            classSymbol: abstractCollectionSymbol,
            args: [.out(typeParamType)],
            nullability: .nonNull
        )))
        symbols.setPropertyType(abstractCollectionType, for: abstractCollectionSymbol)

        // The JVM no-stdlib fallback uses this shell instead of the native
        // AbstractCollection body. Keep the JDK-provided concrete overrides
        // visible so subclasses are not asked to reimplement them.
        let collectionType = types.make(.classType(ClassType(
            classSymbol: collectionInterfaceSymbol,
            args: [.out(typeParamType)],
            nullability: .nonNull
        )))
        registerSyntheticCollectionClassFunctionStub(
            name: "contains",
            ownerSymbol: abstractCollectionSymbol,
            ownerFQName: abstractCollectionFQName,
            ownerType: abstractCollectionType,
            typeParameterSymbol: typeParamSymbol,
            parameterTypes: [typeParamType],
            returnType: types.booleanType,
            symbols: symbols,
            interner: interner
        )
        registerSyntheticCollectionClassFunctionStub(
            name: "containsAll",
            ownerSymbol: abstractCollectionSymbol,
            ownerFQName: abstractCollectionFQName,
            ownerType: abstractCollectionType,
            typeParameterSymbol: typeParamSymbol,
            parameterTypes: [collectionType],
            returnType: types.booleanType,
            symbols: symbols,
            interner: interner
        )
        registerSyntheticCollectionClassFunctionStub(
            name: "isEmpty",
            ownerSymbol: abstractCollectionSymbol,
            ownerFQName: abstractCollectionFQName,
            ownerType: abstractCollectionType,
            typeParameterSymbol: typeParamSymbol,
            parameterTypes: [],
            returnType: types.booleanType,
            symbols: symbols,
            interner: interner
        )

        registerSyntheticAbstractCollectionConstructor(
            ownerSymbol: abstractCollectionSymbol, ownerFQName: abstractCollectionFQName,
            ownerType: abstractCollectionType, typeParameterSymbol: typeParamSymbol,
            symbols: symbols, interner: interner
        )

        return abstractCollectionSymbol
    }

    func registerSyntheticCollectionClassFunctionStub(
        name: String,
        ownerSymbol: SymbolID,
        ownerFQName: [InternedString],
        ownerType: TypeID,
        typeParameterSymbol: SymbolID,
        parameterTypes: [TypeID],
        returnType: TypeID,
        symbols: SymbolTable,
        interner: StringInterner,
        matchesDeclaration: (SemanticSymbol, FunctionSignature) -> Bool = { _, _ in true }
    ) {
        let memberName = interner.intern(name)
        let memberFQName = ownerFQName + [memberName]
        let alreadyDeclared = symbols.lookupAll(fqName: memberFQName).contains { memberID in
            guard let member = symbols.symbol(memberID),
                  member.kind == .function,
                  symbols.parentSymbol(for: memberID) == ownerSymbol,
                  let signature = symbols.functionSignature(for: memberID)
            else {
                return false
            }
            return signature.parameterTypes == parameterTypes && matchesDeclaration(member, signature)
        }
        guard !alreadyDeclared else { return }

        let memberSymbol = symbols.define(
            kind: .function,
            name: memberName,
            fqName: memberFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .openType, .overrideMember]
        )
        symbols.setParentSymbol(ownerSymbol, for: memberSymbol)
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: ownerType,
                parameterTypes: parameterTypes,
                returnType: returnType,
                typeParameterSymbols: [typeParameterSymbol],
                classTypeParameterCount: 1
            ),
            for: memberSymbol
        )
    }

    private func defineSyntheticCollectionValueParameters(
        names: [String], memberSymbol: SymbolID, memberFQName: [InternedString],
        symbols: SymbolTable, interner: StringInterner
    ) -> [SymbolID] {
        names.map { parameterName in
            let interned = interner.intern(parameterName)
            let parameterSymbol = symbols.define(
                kind: .valueParameter,
                name: interned,
                fqName: memberFQName + [interned],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(memberSymbol, for: parameterSymbol)
            return parameterSymbol
        }
    }

    func registerSyntheticMutableCollectionStub(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinCollectionsPkg: [InternedString],
        collectionInterfaceSymbol: SymbolID,
        mutableIterableInterfaceSymbol: SymbolID
    ) -> SymbolID {
        let mutableCollectionName = interner.intern("MutableCollection")
        let mutableCollectionFQName = kotlinCollectionsPkg + [mutableCollectionName]
        let mutableCollectionSymbol: SymbolID = if let existing = symbols.lookup(fqName: mutableCollectionFQName) {
            existing
        } else {
            symbols.define(
                kind: .interface,
                name: mutableCollectionName,
                fqName: mutableCollectionFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        let (typeParamSymbol, typeParamType) = registerSyntheticCollectionType(
            owner: mutableCollectionSymbol,
            in: mutableCollectionFQName,
            variance: .invariant,
            supertypes: [
                (parent: collectionInterfaceSymbol, variance: .out),
                (parent: mutableIterableInterfaceSymbol, variance: .invariant),
            ],
            symbols: symbols,
            types: types,
            interner: interner
        )

        let mutableCollectionType = types.make(.classType(ClassType(
            classSymbol: mutableCollectionSymbol,
            args: [.invariant(typeParamType)],
            nullability: .nonNull
        )))
        let collectionType = types.make(.classType(ClassType(
            classSymbol: collectionInterfaceSymbol,
            args: [.out(typeParamType)],
            nullability: .nonNull
        )))

        func registerMutableCollectionFunction(
            name: String,
            parameterTypes: [TypeID],
            returnType: TypeID,
            valueParameterNames: [String] = [],
            externalLinkName: String? = nil
        ) {
            let memberName = interner.intern(name)
            let memberFQName = mutableCollectionFQName + [memberName]
            guard symbols.lookup(fqName: memberFQName) == nil else { return }
            let memberSymbol = symbols.define(
                kind: .function,
                name: memberName,
                fqName: memberFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(mutableCollectionSymbol, for: memberSymbol)
            if let externalLinkName {
                symbols.setExternalLinkName(externalLinkName, for: memberSymbol)
            }

            let valueParameterSymbols = defineSyntheticCollectionValueParameters(
                names: valueParameterNames, memberSymbol: memberSymbol,
                memberFQName: memberFQName, symbols: symbols, interner: interner
            )

            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: mutableCollectionType,
                    parameterTypes: parameterTypes,
                    returnType: returnType,
                    valueParameterSymbols: valueParameterSymbols,
                    valueParameterHasDefaultValues: Array(repeating: false, count: valueParameterSymbols.count),
                    valueParameterIsVararg: Array(repeating: false, count: valueParameterSymbols.count),
                    typeParameterSymbols: [typeParamSymbol],
                    classTypeParameterCount: 1
                ),
                for: memberSymbol
            )
        }

        registerMutableCollectionFunction(
            name: "add",
            parameterTypes: [typeParamType],
            returnType: types.booleanType,
            valueParameterNames: ["element"],
            externalLinkName: "__kk_mutable_collection_add_throwing"
        )
        registerMutableCollectionFunction(
            name: "addAll",
            parameterTypes: [collectionType],
            returnType: types.booleanType,
            valueParameterNames: ["elements"],
            externalLinkName: "__kk_mutable_collection_addAll_throwing"
        )
        registerMutableCollectionFunction(
            name: "clear",
            parameterTypes: [],
            returnType: types.unitType,
            externalLinkName: "__kk_mutable_collection_clear_throwing"
        )
        registerMutableCollectionFunction(
            name: "remove",
            parameterTypes: [typeParamType],
            returnType: types.booleanType,
            valueParameterNames: ["element"],
            externalLinkName: "__kk_mutable_collection_remove_throwing"
        )
        registerMutableCollectionFunction(
            name: "removeAll",
            parameterTypes: [collectionType],
            returnType: types.booleanType,
            valueParameterNames: ["elements"],
            externalLinkName: "__kk_mutable_collection_removeAll_throwing"
        )
        registerMutableCollectionFunction(
            name: "retainAll",
            parameterTypes: [collectionType],
            returnType: types.booleanType,
            valueParameterNames: ["elements"],
            externalLinkName: "__kk_mutable_collection_retainAll_throwing"
        )

        return mutableCollectionSymbol
    }

    func registerSyntheticAbstractMutableCollectionStub(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinCollectionsPkg: [InternedString],
        abstractCollectionSymbol: SymbolID,
        mutableCollectionInterfaceSymbol: SymbolID
    ) -> SymbolID {
        let abstractMutableCollectionName = interner.intern("AbstractMutableCollection")
        let abstractMutableCollectionFQName = kotlinCollectionsPkg + [abstractMutableCollectionName]
        let abstractMutableCollectionSymbol = ensureSyntheticAbstractCollectionClass(
            name: abstractMutableCollectionName, fqName: abstractMutableCollectionFQName, symbols: symbols
        )

        let (typeParamSymbol, typeParamType) = registerSyntheticCollectionType(
            owner: abstractMutableCollectionSymbol,
            in: abstractMutableCollectionFQName,
            variance: .invariant,
            supertypes: [
                (parent: abstractCollectionSymbol, variance: .out),
                (parent: mutableCollectionInterfaceSymbol, variance: .invariant),
            ],
            typeParameterSymbol: ensureSyntheticAbstractCollectionTypeParameter(
                owner: abstractMutableCollectionSymbol, fqName: abstractMutableCollectionFQName,
                symbols: symbols, types: types, interner: interner
            ),
            symbols: symbols,
            types: types,
            interner: interner
        )

        let abstractMutableCollectionType = types.make(.classType(ClassType(
            classSymbol: abstractMutableCollectionSymbol,
            args: [.invariant(typeParamType)],
            nullability: .nonNull
        )))
        symbols.setPropertyType(abstractMutableCollectionType, for: abstractMutableCollectionSymbol)

        registerSyntheticAbstractCollectionConstructor(
            ownerSymbol: abstractMutableCollectionSymbol, ownerFQName: abstractMutableCollectionFQName,
            ownerType: abstractMutableCollectionType, typeParameterSymbol: typeParamSymbol,
            symbols: symbols, interner: interner
        )

        return abstractMutableCollectionSymbol
    }


    private func ensureSyntheticCollectionIteratorInterface(
        name: InternedString,
        fqName: [InternedString],
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> (SymbolID, SymbolID) {
        let owner = lookupCollectionIteratorInterface(fqName: fqName, symbols: symbols) ?? symbols.define(
            kind: .interface, name: name, fqName: fqName, declSite: nil,
            visibility: .public, flags: [.synthetic]
        )
        let parameterName = interner.intern("T")
        let legacyFQName = fqName + [parameterName]
        // A same-name factory can also own the old unqualified T path.
        // Preserve the registered interface binder and use the ordinary
        // interface-header owner namespace only for an actual collision.
        let hasFactory = symbols.lookupAll(fqName: fqName).contains {
            symbols.symbol($0)?.kind == .function
        }
        if hasFactory, let existing = types.nominalTypeParameterSymbols(for: owner).first {
            return (owner, existing)
        }
        let parameterFQName = hasFactory && !symbols.lookupAll(fqName: legacyFQName).isEmpty
            ? fqName + [interner.intern("$iface\(owner.rawValue)"), parameterName]
            : legacyFQName
        let parameter = symbols.lookup(fqName: parameterFQName) ?? symbols.define(
            kind: .typeParameter, name: parameterName, fqName: parameterFQName,
            declSite: nil, visibility: .private, flags: []
        )
        return (owner, parameter)
    }

    func registerSyntheticIterableStub(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinCollectionsPkg: [InternedString],
        bundledIndex: BundledDeclarationIndex = .empty
    ) -> SymbolID {
        let iterableName = interner.intern("Iterable")
        let iterableFQName = kotlinCollectionsPkg + [iterableName]
        // A factory-only artifact can expose the callable without the
        // nominal. Only its real interface may own iteration and inheritance.
        let iterableInterfaceSymbol: SymbolID = if let existing = symbols.lookupAll(fqName: iterableFQName).first(where: {
            symbols.symbol($0)?.kind == .interface
        }) {
            existing
        } else {
            symbols.define(
                kind: .interface,
                name: iterableName,
                fqName: iterableFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        let typeParamSymbol: SymbolID
        if let existing = types.nominalTypeParameterSymbols(for: iterableInterfaceSymbol).first {
            typeParamSymbol = existing
        } else {
            typeParamSymbol = defineSyntheticInterfaceTypeParameter(
                named: "E", owner: iterableInterfaceSymbol, ownerFQName: iterableFQName,
                symbols: symbols, interner: interner
            )
        }
        if !symbols.isSourceBackedSymbol(iterableInterfaceSymbol) {
            types.setNominalTypeParameterSymbols([typeParamSymbol], for: iterableInterfaceSymbol)
            types.setNominalTypeParameterVariances([.out], for: iterableInterfaceSymbol)
        }

        let iteratorName = interner.intern("Iterator")
        let iteratorFQName = kotlinCollectionsPkg + [iteratorName]
        let (iteratorSymbol, itTypeParamSymbol) = ensureSyntheticCollectionIteratorInterface(
            name: iteratorName, fqName: iteratorFQName,
            symbols: symbols, types: types, interner: interner
        )
        types.setNominalTypeParameterSymbols([itTypeParamSymbol], for: iteratorSymbol)
        types.setNominalTypeParameterVariances([.out], for: iteratorSymbol)
        let iteratorTypeParamType = types.make(.typeParam(TypeParamType(
            symbol: itTypeParamSymbol,
            nullability: .nonNull
        )))
        let iteratorReceiverType = types.make(.classType(ClassType(
            classSymbol: iteratorSymbol,
            args: [.out(iteratorTypeParamType)],
            nullability: .nonNull
        )))

        func defineNoArgMember(
            name: InternedString, fqName: [InternedString],
            owner: SymbolID, receiver: TypeID, returns: @autoclosure () -> TypeID,
            typeParameter: SymbolID, externalLinkName: String?,
            flags: SymbolFlags, canThrow: Bool
        ) {
            let member = symbols.define(
                kind: .function, name: name, fqName: fqName,
                declSite: nil, visibility: .public, flags: flags
            )
            symbols.setParentSymbol(owner, for: member)
            if let externalLinkName {
                symbols.setExternalLinkName(externalLinkName, for: member)
            }
            symbols.setPropertyType(types.make(.functionType(FunctionType(
                params: [], returnType: returns(), isSuspend: false, nullability: .nonNull
            ))), for: member)
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: receiver,
                    parameterTypes: [],
                    returnType: returns(),
                    canThrow: canThrow,
                    typeParameterSymbols: [typeParameter],
                    classTypeParameterCount: 1
                ),
                for: member
            )
        }

        let iterFnName = interner.intern("iterator")
        let iterFnFQName = iterableFQName + [iterFnName]
        if symbols.lookup(fqName: iterFnFQName) == nil,
           !bundledIndex.contains(owner: iterableFQName, name: iterFnName, arity: 0)
        {
            let typeParamType = types.make(.typeParam(TypeParamType(
                symbol: typeParamSymbol,
                nullability: .nonNull
            )))
            let iterableReceiverType = types.make(.classType(ClassType(
                classSymbol: iterableInterfaceSymbol,
                args: [.out(typeParamType)],
                nullability: .nonNull
            )))
            let iteratorReturnType = types.make(.classType(ClassType(
                classSymbol: iteratorSymbol,
                args: [.out(typeParamType)],
                nullability: .nonNull
            )))
            // KSP-998: Explicit Iterable.iterator() calls must preserve the
            // source iterator's thrown channel and remain lazy.
            defineNoArgMember(
                name: iterFnName, fqName: iterFnFQName,
                owner: iterableInterfaceSymbol, receiver: iterableReceiverType, returns: iteratorReturnType,
                typeParameter: typeParamSymbol, externalLinkName: "kk_iterable_iterator",
                flags: [.synthetic, .operatorFunction], canThrow: true
            )
        }

        let hasNextName = interner.intern("hasNext")
        let hasNextFQName = iteratorFQName + [hasNextName]
        if symbols.lookup(fqName: hasNextFQName) == nil,
           !bundledIndex.contains(owner: iteratorFQName, name: hasNextName, arity: 0)
        {
            defineNoArgMember(
                name: hasNextName, fqName: hasNextFQName,
                owner: iteratorSymbol, receiver: iteratorReceiverType, returns: types.booleanType,
                typeParameter: itTypeParamSymbol, externalLinkName: "kk_iterator_hasNext",
                flags: [.synthetic, .operatorFunction], canThrow: false
            )
        }

        let nextName = interner.intern("next")
        let nextFQName = iteratorFQName + [nextName]
        if symbols.lookup(fqName: nextFQName) == nil,
           !bundledIndex.contains(owner: iteratorFQName, name: nextName, arity: 0)
        {
            defineNoArgMember(
                name: nextName, fqName: nextFQName,
                owner: iteratorSymbol, receiver: iteratorReceiverType, returns: iteratorTypeParamType,
                typeParameter: itTypeParamSymbol, externalLinkName: "kk_iterator_next",
                flags: [.synthetic, .operatorFunction], canThrow: false
            )
        }

        let mutableIteratorName = interner.intern("MutableIterator")
        let mutableIteratorFQName = kotlinCollectionsPkg + [mutableIteratorName]
        let (mutableIteratorSymbol, mutableIteratorTypeParamSymbol) = ensureSyntheticCollectionIteratorInterface(
            name: mutableIteratorName, fqName: mutableIteratorFQName,
            symbols: symbols, types: types, interner: interner
        )
        let mutableIteratorTypeParamType = types.make(.typeParam(TypeParamType(
            symbol: mutableIteratorTypeParamSymbol,
            nullability: .nonNull
        )))
        let mutableIteratorReceiverType = types.make(.classType(ClassType(
            classSymbol: mutableIteratorSymbol,
            args: [.out(mutableIteratorTypeParamType)],
            nullability: .nonNull
        )))
        types.setNominalTypeParameterSymbols([mutableIteratorTypeParamSymbol], for: mutableIteratorSymbol)
        types.setNominalTypeParameterVariances([.out], for: mutableIteratorSymbol)
        symbols.setDirectSupertypes([iteratorSymbol], for: mutableIteratorSymbol)
        types.setNominalDirectSupertypes([iteratorSymbol], for: mutableIteratorSymbol)
        symbols.setSupertypeTypeArgs([.out(mutableIteratorTypeParamType)], for: mutableIteratorSymbol, supertype: iteratorSymbol)
        types.setNominalSupertypeTypeArgs([.out(mutableIteratorTypeParamType)], for: mutableIteratorSymbol, supertype: iteratorSymbol)

        let removeName = interner.intern("remove")
        let removeFQName = mutableIteratorFQName + [removeName]
        if symbols.lookup(fqName: removeFQName) == nil,
           !(bundledIndex.containsNominal(fqName: mutableIteratorFQName)
             && bundledIndex.contains(owner: mutableIteratorFQName, name: removeName, arity: 0))
        {
            defineNoArgMember(
                name: removeName, fqName: removeFQName,
                owner: mutableIteratorSymbol, receiver: mutableIteratorReceiverType, returns: types.unitType,
                typeParameter: mutableIteratorTypeParamSymbol, externalLinkName: nil,
                flags: [.synthetic], canThrow: false
            )
        }

        return iterableInterfaceSymbol
    }

    func registerSyntheticMutableIterableStub(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinCollectionsPkg: [InternedString],
        iterableInterfaceSymbol: SymbolID,
        bundledIndex: BundledDeclarationIndex = .empty
    ) -> SymbolID {
        let mutableIterableName = interner.intern("MutableIterable")
        let mutableIterableFQName = kotlinCollectionsPkg + [mutableIterableName]
        let mutableIterableSymbol: SymbolID = if let existing = symbols.lookup(fqName: mutableIterableFQName) {
            existing
        } else {
            symbols.define(
                kind: .interface,
                name: mutableIterableName,
                fqName: mutableIterableFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        // Imported nominal metadata owns its binder even when the producer
        // used a different type parameter name. Keep the bootstrap only for
        // absent/incomplete metadata; do not replace the declared parent edge.
        let isImported = symbols.symbol(mutableIterableSymbol)?.flags.contains(.importedLibrary) == true
        let importedParameters = isImported ? types.nominalTypeParameterSymbols(for: mutableIterableSymbol) : []
        let importedParameter = importedParameters.count == 1 ? importedParameters.first : nil
        let typeParamSymbol = importedParameter ?? ensureSyntheticTypeParameterSymbol(
            named: "T",
            in: mutableIterableFQName,
            symbols: symbols,
            interner: interner
        )
        let typeParamType = types.make(.typeParam(TypeParamType(
            symbol: typeParamSymbol,
            nullability: .nonNull
        )))
        if importedParameter == nil {
            types.setNominalTypeParameterSymbols([typeParamSymbol], for: mutableIterableSymbol)
            types.setNominalTypeParameterVariances([.out], for: mutableIterableSymbol)
        }
        if isImported {
            // SymbolTable replaces its parent list; TypeSystem may union it.
            // Preserve each existing list and complete only the Iterable edge.
            let symbolParents = symbols.directSupertypes(for: mutableIterableSymbol)
            if !symbolParents.contains(iterableInterfaceSymbol) {
                symbols.setDirectSupertypes(symbolParents + [iterableInterfaceSymbol], for: mutableIterableSymbol)
            }
            let typeParents = types.directNominalSupertypes(for: mutableIterableSymbol)
            if !typeParents.contains(iterableInterfaceSymbol) {
                types.setNominalDirectSupertypes(typeParents + [iterableInterfaceSymbol], for: mutableIterableSymbol)
            }
            let symbolArgs = symbols.supertypeTypeArgs(for: mutableIterableSymbol, supertype: iterableInterfaceSymbol)
            let typeArgs = types.nominalSupertypeTypeArgs(for: mutableIterableSymbol, supertype: iterableInterfaceSymbol)
            let fallbackArgs: [TypeArg] = [.invariant(typeParamType)]
            if symbolArgs.isEmpty {
                symbols.setSupertypeTypeArgs(typeArgs.isEmpty ? fallbackArgs : typeArgs, for: mutableIterableSymbol, supertype: iterableInterfaceSymbol)
            }
            if typeArgs.isEmpty {
                types.setNominalSupertypeTypeArgs(symbolArgs.isEmpty ? fallbackArgs : symbolArgs, for: mutableIterableSymbol, supertype: iterableInterfaceSymbol)
            }
        } else {
            symbols.setDirectSupertypes([iterableInterfaceSymbol], for: mutableIterableSymbol)
            types.setNominalDirectSupertypes([iterableInterfaceSymbol], for: mutableIterableSymbol)
            symbols.setSupertypeTypeArgs([.invariant(typeParamType)], for: mutableIterableSymbol, supertype: iterableInterfaceSymbol)
            types.setNominalSupertypeTypeArgs([.invariant(typeParamType)], for: mutableIterableSymbol, supertype: iterableInterfaceSymbol)
        }

        let mutableIterableType = types.make(.classType(ClassType(
            classSymbol: mutableIterableSymbol,
            args: [.out(typeParamType)],
            nullability: .nonNull
        )))

        let mutableIteratorFQName = kotlinCollectionsPkg + [interner.intern("MutableIterator")]
        guard let mutableIteratorSymbol = lookupCollectionIteratorInterface(fqName: mutableIteratorFQName, symbols: symbols) else {
            assertionFailure("MutableIterator must be registered before MutableIterable")
            return mutableIterableSymbol
        }
        let mutableIteratorType = types.make(.classType(ClassType(
            classSymbol: mutableIteratorSymbol,
            args: [.out(typeParamType)],
            nullability: .nonNull
        )))

        let iteratorName = interner.intern("iterator")
        let iteratorFQName = mutableIterableFQName + [iteratorName]
        if symbols.lookup(fqName: iteratorFQName) == nil,
           !(bundledIndex.containsNominal(fqName: mutableIterableFQName)
             && bundledIndex.contains(owner: mutableIterableFQName, name: iteratorName, arity: 0))
        {
            let iteratorSymbol = symbols.define(
                kind: .function,
                name: iteratorName,
                fqName: iteratorFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic, .operatorFunction]
            )
            symbols.setParentSymbol(mutableIterableSymbol, for: iteratorSymbol)
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: mutableIterableType,
                    parameterTypes: [],
                    returnType: mutableIteratorType,
                    typeParameterSymbols: [typeParamSymbol],
                    classTypeParameterCount: 1
                ),
                for: iteratorSymbol
            )
        }

        return mutableIterableSymbol
    }

    func registerSyntheticSequenceStub(
        packageFQName: [InternedString],
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> SymbolID {
        let requestedSequenceFQName = packageFQName + [interner.intern("Sequence")]
        // A factory-only artifact may expose the callable before the
        // nominal. lookupNominal's compatibility fallback can return that
        // function; only the actual Sequence interface owns this bootstrap.
        let requestedInterface = symbols.lookupAll(fqName: requestedSequenceFQName).first {
            symbols.symbol($0)?.kind == .interface
        }
        if let existing = requestedInterface,
           symbols.isSourceBackedSymbol(existing) {
            return existing
        }
        let kotlinCollectionsPkg: [InternedString] = [
            interner.intern("kotlin"), interner.intern("collections")
        ]
        let bundledIndex = BundledSyntheticStubRegistration.bundledIndex
        let kotlinSequencesPkg: [InternedString] = [
            interner.intern("kotlin"), interner.intern("sequences")
        ]
        if symbols.lookup(fqName: kotlinSequencesPkg) == nil {
            _ = symbols.define(
                kind: .package,
                name: interner.intern("sequences"),
                fqName: kotlinSequencesPkg,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        let sequenceName = interner.intern("Sequence")
        let sequenceFQName = kotlinSequencesPkg + [sequenceName]
        let sequenceSymbol: SymbolID = if let existing = symbols.lookupAll(fqName: sequenceFQName).first(where: {
            symbols.symbol($0)?.kind == .interface
        }) {
            existing
        } else {
            symbols.define(
                kind: .interface,
                name: sequenceName,
                fqName: sequenceFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        // The ordinary factory can also declare Sequence.T. Reuse only the
        // binder registered on this nominal, never the shared FQName.
        let seqTypeParamSymbol: SymbolID?
        if let existing = types.nominalTypeParameterSymbols(for: sequenceSymbol).first {
            seqTypeParamSymbol = existing
        } else if !symbols.isSourceBackedSymbol(sequenceSymbol) {
            let parameter = defineSyntheticInterfaceTypeParameter(
                named: "T", owner: sequenceSymbol, ownerFQName: sequenceFQName,
                symbols: symbols, interner: interner
            )
            types.setNominalTypeParameterSymbols([parameter], for: sequenceSymbol)
            types.setNominalTypeParameterVariances([.out], for: sequenceSymbol)
            seqTypeParamSymbol = parameter
        } else {
            seqTypeParamSymbol = nil
        }

        let iterFnName = interner.intern("iterator")
        let iterFnFQName = sequenceFQName + [iterFnName]
        let hasSourceIterator = bundledIndex.contains(
            owner: sequenceFQName,
            name: iterFnName,
            arity: 0
        )
        if !hasSourceIterator, symbols.lookup(fqName: iterFnFQName) == nil {
            if let seqTypeParamSymbol {
                let seqTypeParamType = types.make(.typeParam(TypeParamType(
                    symbol: seqTypeParamSymbol, nullability: .nonNull
                )))
                let iteratorName = interner.intern("Iterator")
                let iteratorFQName = kotlinCollectionsPkg + [iteratorName]
                if let iteratorSymbol = lookupCollectionIteratorInterface(fqName: iteratorFQName, symbols: symbols) {
                    let iteratorReturnType = types.make(.classType(ClassType(
                        classSymbol: iteratorSymbol,
                        args: [.out(seqTypeParamType)],
                        nullability: .nonNull
                    )))
                    let iterFnSymbol = symbols.define(
                        kind: .function,
                        name: iterFnName,
                        fqName: iterFnFQName,
                        declSite: nil,
                        visibility: .public,
                        flags: [.synthetic, .operatorFunction]
                    )
                    symbols.setParentSymbol(sequenceSymbol, for: iterFnSymbol)
                    let seqReceiverType = types.make(.classType(ClassType(
                        classSymbol: sequenceSymbol,
                        args: [.out(seqTypeParamType)],
                        nullability: .nonNull
                    )))
                    symbols.setFunctionSignature(
                        FunctionSignature(
                            receiverType: seqReceiverType,
                            parameterTypes: [],
                            returnType: iteratorReturnType,
                            typeParameterSymbols: [seqTypeParamSymbol],
                            classTypeParameterCount: 1
                        ),
                        for: iterFnSymbol
                    )
                }
            }
        }

        return sequenceSymbol
    }

}
