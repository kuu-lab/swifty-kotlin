struct ParcelizePlugin: CompilerPlugin {
    let id = "org.jetbrains.kotlin.parcelize"

    private let defaultTriggers: Set<String> = [
        "kotlinx.parcelize.Parcelize",
        "kotlin.android.parcel.Parcelize",
    ]

    func applyPostInheritanceSemaTransform(_ context: CompilerPluginSemaContext) {
        var triggers = defaultTriggers
        let additional = context.pluginConfig.optionValues(for: id, key: "additionalAnnotation")
        for ann in additional {
            triggers.insert(ann)
        }

        let symbols = context.symbols
        let interner = context.interner

        for symbol in symbols.allSymbols() {
            guard hasTriggerAnnotation(symbol.id, triggers: triggers, symbols: symbols)
            else { continue }

            switch leanParcelizeEligibility(for: symbol, symbols: symbols, interner: interner) {
            case 0:
                continue
            case 484:
                context.diagnostics.error(
                    "KSWIFTK-SEMA-0484",
                    "'@Parcelize' class must implement 'android.os.Parcelable'.",
                    range: symbol.declSite
                )
            case 485:
                context.diagnostics.error(
                    "KSWIFTK-SEMA-0485",
                    "'@Parcelize' is only supported for classes.",
                    range: symbol.declSite
                )
            case 486:
                context.diagnostics.error(
                    "KSWIFTK-SEMA-0486",
                    "'@Parcelize' is not supported for inner classes.",
                    range: symbol.declSite
                )
            case 1:
                generateParcelableMembers(for: symbol, context: context)
            case let decision:
                preconditionFailure("Lean Parcelize eligibility returned unknown action \(decision)")
            }
        }
    }

    private func hasTriggerAnnotation(
        _ symbolID: SymbolID,
        triggers: Set<String>,
        symbols: SymbolTable
    ) -> Bool {
        symbols.annotations(for: symbolID).contains { triggers.contains($0.annotationFQName) }
    }

    private func leanParcelizeEligibility(
        for symbol: SemanticSymbol,
        symbols: SymbolTable,
        interner: StringInterner
    ) -> UInt64 {
        let orderedIDs = [symbol.id] + symbols.allSymbols().map(\.id).filter { $0 != symbol.id }
        var indices: [SymbolID: UInt64] = [:]
        for (index, id) in orderedIDs.enumerated() {
            indices[id] = UInt64(index)
        }
        let nodes: [(fqName: String, simpleName: String, edges: [UInt64])] = orderedIDs.map { id in
            let semantic = symbols.symbol(id)
            let fqName = (semantic?.fqName ?? []).map { interner.resolve($0) }.joined(separator: ".")
            let simpleName = semantic.map { interner.resolve($0.name) } ?? ""
            let edges = symbols.directSupertypes(for: id).compactMap { indices[$0] }
            return (fqName: fqName, simpleName: simpleName, edges: edges)
        }
        var originBits: UInt64 = 0
        if symbol.flags.contains(.importedLibrary) { originBits |= 1 }
        if symbol.flags.contains(.synthetic) { originBits |= 2 }
        if symbol.flags.contains(.precomputedStdlibSynthetic) { originBits |= 4 }
        return requireLeanResult(LeanParser.parcelizeEligibility(
            isClass: symbol.kind == .class,
            isInner: symbol.flags.contains(.innerClass),
            originBits: originBits,
            nodes: nodes
        ))
    }

    private func generateParcelableMembers(
        for classSymbol: SemanticSymbol,
        context: CompilerPluginSemaContext
    ) {
        let symbols = context.symbols
        let types = context.types
        let interner = context.interner
        let classID = classSymbol.id

        let ownTypeParams = types.nominalTypeParameterSymbols(for: classID)
        let enclosingTypeParams = types.enclosingTypeParameterSymbols(for: classID)
        let typeParamSymbols = enclosingTypeParams + ownTypeParams
        let selfArgs: (own: [TypeArg], enclosing: [TypeArg]) = (
            own: ownTypeParams.map {
                .invariant(types.make(.typeParam(TypeParamType(symbol: $0))))
            },
            enclosing: enclosingTypeParams.map {
                .invariant(types.make(.typeParam(TypeParamType(symbol: $0))))
            }
        )
        let classType = types.make(.classType(ClassType(
            classSymbol: classID,
            args: selfArgs.own,
            enclosingTypeArgs: selfArgs.enclosing,
            nullability: .nonNull
        )))

        let describeContentsName = interner.intern("describeContents")
        var describeContentsSymbol: SymbolID? = nil
        let existingDescribeContents = symbols.lookupAll(
            fqName: classSymbol.fqName + [describeContentsName]
        ).filter {
            symbols.symbol($0)?.kind == .function
                && symbols.parentSymbol(for: $0) == classID
                && symbols.functionSignature(for: $0)?.parameterTypes.isEmpty == true
        }
        if existingDescribeContents.isEmpty {
            let descSym = symbols.defineSynthetic(
                .function, describeContentsName, fqName: classSymbol.fqName + [describeContentsName],
                parent: classID
            )
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: classType,
                    parameterTypes: [],
                    returnType: types.intType,
                    valueParameterSymbols: [],
                    typeParameterSymbols: typeParamSymbols,
                    classTypeParameterCount: typeParamSymbols.count
                ),
                for: descSym
            )
            describeContentsSymbol = descSym
        }

        let writeToParcelName = interner.intern("writeToParcel")
        var writeToParcelSymbol: SymbolID? = nil
        let existingWriteToParcel = symbols.lookupAll(
            fqName: classSymbol.fqName + [writeToParcelName]
        ).filter {
            symbols.symbol($0)?.kind == .function
                && symbols.parentSymbol(for: $0) == classID
                && symbols.functionSignature(for: $0)?.parameterTypes.count == 2
        }
        if existingWriteToParcel.isEmpty {
            let writeSym = symbols.defineSynthetic(
                .function, writeToParcelName, fqName: classSymbol.fqName + [writeToParcelName],
                parent: classID
            )

            let (parcelType, _) = resolveParcelTypeAndSymbol(symbols: symbols, types: types, interner: interner)
            let destName = interner.intern("dest")
            let flagsName = interner.intern("flags")

            let destParam = symbols.defineSynthetic(
                .valueParameter, destName, fqName: classSymbol.fqName + [writeToParcelName, destName],
                parent: writeSym, visibility: .private
            )

            let flagsParam = symbols.defineSynthetic(
                .valueParameter, flagsName, fqName: classSymbol.fqName + [writeToParcelName, flagsName],
                parent: writeSym, visibility: .private
            )

            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: classType,
                    parameterTypes: [parcelType, types.intType],
                    returnType: types.unitType,
                    valueParameterSymbols: [destParam, flagsParam],
                    typeParameterSymbols: typeParamSymbols,
                    classTypeParameterCount: typeParamSymbols.count
                ),
                for: writeSym
            )
            writeToParcelSymbol = writeSym
        }

        let ignoredAnnotations: Set<String> = [
            "kotlinx.parcelize.IgnoredOnParcel",
            "kotlin.android.parcel.IgnoredOnParcel",
        ]
        let parcelProperties = symbols.declaredChildren(of: classID).filter { childID in
            guard let child = symbols.symbol(childID),
                  child.kind == .property,
                  !child.flags.contains(.synthetic),
                  !child.flags.contains(.static)
            else { return false }
            let anns = symbols.annotations(for: childID)
            return !anns.contains { ignoredAnnotations.contains($0.annotationFQName) }
        }

        let (_, resolvedParcelSymbol) = resolveParcelTypeAndSymbol(symbols: symbols, types: types, interner: interner)
        let (parcelTypeForCreator, _) = resolveParcelTypeAndSymbol(symbols: symbols, types: types, interner: interner)
        let creatorName = interner.intern("CREATOR")
        let creatorFQ = classSymbol.fqName + [creatorName]
        var creatorSymbol: SymbolID? = symbols.lookupAll(fqName: creatorFQ).first {
            symbols.parentSymbol(for: $0) == classID
                && (symbols.symbol($0)?.kind == .object || symbols.symbol($0)?.kind == .property)
        }
        var createFromParcelSymbol: SymbolID? = nil
        var newArraySymbol: SymbolID? = nil

        if creatorSymbol == nil {
            let objSym = symbols.defineSynthetic(
                .object, creatorName, fqName: creatorFQ,
                parent: classID
            )
            if let creatorIface = resolveParcelableCreatorSymbol(symbols: symbols, interner: interner) {
                symbols.setDirectSupertypes([creatorIface], for: objSym)
                symbols.setSupertypeTypeArgs([.invariant(classType)], for: objSym, supertype: creatorIface)
            }
            creatorSymbol = objSym

            let creatorType = types.make(.classType(ClassType(
                classSymbol: objSym,
                args: [],
                nullability: .nonNull
            )))

            let createName = interner.intern("createFromParcel")
            let createFQ = creatorFQ + [createName]
            let createSym = symbols.defineSynthetic(
                .function, createName, fqName: createFQ,
                parent: objSym
            )
            let parcelParamName = interner.intern("parcel")
            let parcelParamSym = symbols.defineSynthetic(
                .valueParameter, parcelParamName, fqName: createFQ + [parcelParamName],
                parent: createSym, visibility: .private
            )
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: creatorType,
                    parameterTypes: [parcelTypeForCreator],
                    returnType: classType,
                    valueParameterSymbols: [parcelParamSym],
                    valueParameterHasDefaultValues: [false],
                    valueParameterIsVararg: [false],
                    typeParameterSymbols: typeParamSymbols,
                    classTypeParameterCount: typeParamSymbols.count
                ),
                for: createSym
            )
            createFromParcelSymbol = createSym

            let newArrayName = interner.intern("newArray")
            let newArrayFQ = creatorFQ + [newArrayName]
            let newArraySym = symbols.defineSynthetic(
                .function, newArrayName, fqName: newArrayFQ,
                parent: objSym
            )
            let sizeName = interner.intern("size")
            let sizeParamSym = symbols.defineSynthetic(
                .valueParameter, sizeName, fqName: newArrayFQ + [sizeName],
                parent: newArraySym, visibility: .private
            )
            let nullableClassType = types.makeNullable(classType)
            let arrayReturnType: TypeID = if let arraySym = symbols.lookup(fqName: [interner.intern("kotlin"), interner.intern("Array")]) {
                types.make(.classType(ClassType(
                    classSymbol: arraySym,
                    args: [.invariant(nullableClassType)],
                    nullability: .nonNull
                )))
            } else {
                types.anyType
            }
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: creatorType,
                    parameterTypes: [types.intType],
                    returnType: arrayReturnType,
                    valueParameterSymbols: [sizeParamSym],
                    valueParameterHasDefaultValues: [false],
                    valueParameterIsVararg: [false],
                    typeParameterSymbols: typeParamSymbols,
                    classTypeParameterCount: typeParamSymbols.count
                ),
                for: newArraySym
            )
            newArraySymbol = newArraySym
        }

        context.sema.parcelizeClasses[classID] = ParcelizeClassInfo(
            describeContentsMethod: describeContentsSymbol,
            writeToParcelMethod: writeToParcelSymbol,
            properties: parcelProperties,
            creatorObjectSymbol: creatorSymbol,
            createFromParcelMethod: createFromParcelSymbol,
            newArrayMethod: newArraySymbol,
            parcelSymbol: resolvedParcelSymbol
        )
    }

    private func resolveParcelableCreatorSymbol(
        symbols: SymbolTable,
        interner: StringInterner
    ) -> SymbolID? {
        let fq = [
            interner.intern("android"),
            interner.intern("os"),
            interner.intern("Parcelable"),
            interner.intern("Creator"),
        ]
        if let sym = symbols.lookup(fqName: fq) {
            return sym
        }
        return symbols.lookup(fqName: [interner.intern("Parcelable"), interner.intern("Creator")])
    }

    private func resolveParcelTypeAndSymbol(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) -> (TypeID, SymbolID?) {
        let parcelFQName = [
            interner.intern("android"),
            interner.intern("os"),
            interner.intern("Parcel"),
        ]
        if let parcelSym = symbols.lookup(fqName: parcelFQName) {
            return (types.make(.classType(ClassType(
                classSymbol: parcelSym,
                args: [],
                nullability: .nonNull
            ))), parcelSym)
        }
        if let parcelSym = symbols.lookup(fqName: [interner.intern("Parcel")]) {
            return (types.make(.classType(ClassType(
                classSymbol: parcelSym,
                args: [],
                nullability: .nonNull
            ))), parcelSym)
        }
        if let parcelSym = symbols.lookupByShortName(interner.intern("Parcel")).first(where: {
            let k = symbols.symbol($0)?.kind
            return k == .interface || k == .class
        }) {
            return (types.make(.classType(ClassType(
                classSymbol: parcelSym,
                args: [],
                nullability: .nonNull
            ))), parcelSym)
        }
        return (types.anyType, nil)
    }
}
