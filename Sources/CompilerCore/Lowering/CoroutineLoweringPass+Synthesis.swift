
extension CoroutineLoweringPass {
    struct ContinuationNominal {
        let typeSymbol: SymbolID
        let continuationType: TypeID
        let spillSlotByExpr: [KIRExprID: Int64]
    }

    func synthesizeContinuationNominalIfPossible(
        original: KIRFunction,
        loweredName: InternedString,
        plan: SuspendLoweringPlan,
        sema: SemaModule?,
        interner: StringInterner,
        originalSymbolCount: Int,
        reservedContinuationFQNames: inout Set<[InternedString]>
    ) -> ContinuationNominal? {
        guard let sema, let originalSymbol = sema.symbols.symbol(original.symbol) else {
            return nil
        }

        let typeBaseName = interner.intern(interner.resolve(loweredName) + "$Cont")
        let ownerFQNamePrefix = Array(originalSymbol.fqName.dropLast())
        let typeName = uniqueNestedSymbolName(
            preferred: typeBaseName,
            ownerFQNamePrefix: ownerFQNamePrefix,
            symbols: sema.symbols,
            originalSymbolCount: originalSymbolCount,
            reservedContinuationFQNames: &reservedContinuationFQNames,
            interner: interner
        )
        let typeFQName = ownerFQNamePrefix + [typeName]

        let typeSymbol = sema.symbols.define(
            kind: .class,
            name: typeName,
            fqName: typeFQName,
            declSite: originalSymbol.declSite,
            visibility: .private,
            flags: [.synthetic]
        )
        let continuationType = sema.types.make(
            .classType(
                ClassType(
                    classSymbol: typeSymbol,
                    args: [],
                    nullability: .nullable
                )
            )
        )

        let kotlinPkg = interner.intern("kotlin")
        let coroutinesPkg = interner.intern("coroutines")
        let continuationName = interner.intern("Continuation")
        if let continuationInterfaceSymbol = sema.symbols.lookup(fqName: [kotlinPkg, coroutinesPkg, continuationName]) {
            sema.symbols.setDirectSupertypes([continuationInterfaceSymbol], for: typeSymbol)
            sema.symbols.setSupertypeTypeArgs([.invariant(original.returnType)], for: typeSymbol, supertype: continuationInterfaceSymbol)
            sema.types.setNominalDirectSupertypes([continuationInterfaceSymbol], for: typeSymbol)
            sema.types.setNominalSupertypeTypeArgs([.invariant(original.returnType)], for: typeSymbol, supertype: continuationInterfaceSymbol)
        }

        let intType = sema.types.make(.primitive(.int, .nonNull))
        let anyNullableType = sema.types.nullableAnyType

        func defineField(_ name: String, type: TypeID) -> SymbolID {
            let fieldName = interner.intern(name)
            let fieldSymbol = sema.symbols.define(
                kind: .field,
                name: fieldName,
                fqName: typeFQName + [fieldName],
                declSite: originalSymbol.declSite,
                visibility: .private,
                flags: [.synthetic]
            )
            sema.symbols.setPropertyType(type, for: fieldSymbol)
            return fieldSymbol
        }

        let labelFieldSymbol = defineField("$label", type: intType)
        let completionFieldSymbol = defineField("$completion", type: anyNullableType)

        let spilledExprs = plan.spillPlan.slotByExpr.sorted { lhs, rhs in
            if lhs.value != rhs.value {
                return lhs.value < rhs.value
            }
            return lhs.key.rawValue < rhs.key.rawValue
        }.map(\.key)

        let objectHeaderWords = 2
        var fieldOffsets: [SymbolID: Int] = [:]
        var nextFieldOffset = objectHeaderWords
        fieldOffsets[labelFieldSymbol] = nextFieldOffset
        nextFieldOffset += 1
        fieldOffsets[completionFieldSymbol] = nextFieldOffset
        nextFieldOffset += 1
        for index in spilledExprs.indices {
            let spillFieldSymbol = defineField("$spill\(index)", type: anyNullableType)
            fieldOffsets[spillFieldSymbol] = nextFieldOffset
            nextFieldOffset += 1
        }

        sema.symbols.setNominalLayout(
            NominalLayout(
                objectHeaderWords: objectHeaderWords,
                instanceFieldCount: fieldOffsets.count,
                instanceSizeWords: objectHeaderWords + fieldOffsets.count,
                fieldOffsets: fieldOffsets,
                vtableSlots: [:],
                itableSlots: [:],
                vtableSize: 0,
                itableSize: 0,
                superClass: nil
            ),
            for: typeSymbol
        )

        var spillSlotByExpr: [KIRExprID: Int64] = [:]
        if !spilledExprs.isEmpty {
            let plannedSlots = requireLeanResult(LeanSpillSlotLayoutPlanner.slots(count: spilledExprs.count))
            for (index, exprID) in spilledExprs.enumerated() {
                spillSlotByExpr[exprID] = plannedSlots[index]
            }
        }

        return ContinuationNominal(
            typeSymbol: typeSymbol,
            continuationType: continuationType,
            spillSlotByExpr: spillSlotByExpr
        )
    }

    func uniqueNestedSymbolName(
        preferred: InternedString,
        ownerFQNamePrefix: [InternedString],
        symbols: SymbolTable,
        originalSymbolCount: Int,
        reservedContinuationFQNames: inout Set<[InternedString]>,
        interner: StringInterner
    ) -> InternedString {
        var candidate = preferred
        var candidateFQName = ownerFQNamePrefix + [candidate]
        if !symbols.containsStoredFQName(candidateFQName, before: originalSymbolCount),
           reservedContinuationFQNames.insert(candidateFQName).inserted {
            return candidate
        }

        let base = interner.resolve(preferred)
        var suffix = 1
        while true {
            candidate = interner.intern("\(base)$\(suffix)")
            candidateFQName = ownerFQNamePrefix + [candidate]
            if !symbols.containsStoredFQName(candidateFQName, before: originalSymbolCount),
               reservedContinuationFQNames.insert(candidateFQName).inserted {
                return candidate
            }
            suffix += 1
        }
    }

    func defineSyntheticCoroutineFunctionSymbol(
        original: KIRFunction,
        loweredName: InternedString,
        nextSyntheticSymbol: inout Int32,
        sema: SemaModule?,
        interner: StringInterner
    ) -> (kirSymbol: SymbolID, semaSymbol: SymbolID?) {
        guard let sema, let originalSymbol = sema.symbols.symbol(original.symbol) else {
            return (
                kirSymbol: allocateSyntheticSymbol(&nextSyntheticSymbol, sema: sema, interner: interner),
                semaSymbol: nil
            )
        }
        let loweredSemaSymbol = sema.symbols.define(
            kind: .function,
            name: loweredName,
            fqName: Array(originalSymbol.fqName.dropLast()) + [loweredName],
            declSite: originalSymbol.declSite,
            visibility: originalSymbol.visibility,
            flags: [.synthetic, .static]
        )
        return (
            kirSymbol: allocateSyntheticSymbol(&nextSyntheticSymbol, sema: sema, interner: interner),
            semaSymbol: loweredSemaSymbol
        )
    }

    func defineSyntheticContinuationParameterSymbol(
        owner: SymbolID,
        loweredName _: InternedString,
        nextSyntheticSymbol: inout Int32,
        sema: SemaModule?,
        interner: StringInterner
    ) -> SymbolID {
        guard let sema, let loweredSymbol = sema.symbols.symbol(owner) else {
            return allocateSyntheticSymbol(&nextSyntheticSymbol, sema: sema, interner: interner)
        }
        let parameterName = interner.intern("$continuation")
        return sema.symbols.define(
            kind: .valueParameter,
            name: parameterName,
            fqName: loweredSymbol.fqName + [parameterName],
            declSite: loweredSymbol.declSite,
            visibility: .private,
            flags: [.synthetic]
        )
    }

    func updateLoweredFunctionSignatureIfPossible(
        loweredSymbol: SymbolID,
        continuationParameterSymbol: SymbolID,
        originalSymbol: SymbolID,
        continuationType: TypeID,
        sema: SemaModule?
    ) {
        guard let sema else {
            return
        }
        let originalSignature = sema.symbols.functionSignature(for: originalSymbol)
        let loweredParameterTypes = (originalSignature?.parameterTypes ?? []) + [continuationType]
        let loweredValueSymbols = (originalSignature?.valueParameterSymbols ?? []) + [continuationParameterSymbol]
        let loweredDefaults = (originalSignature?.valueParameterHasDefaultValues ?? []) + [false]
        let loweredVararg = (originalSignature?.valueParameterIsVararg ?? []) + [false]
        let loweredNonLocalReturn = (originalSignature?.valueParameterAllowsNonLocalReturn ?? []) + [true]
        sema.symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: originalSignature?.receiverType,
                parameterTypes: loweredParameterTypes,
                returnType: continuationType,
                isSuspend: false,
                valueParameterSymbols: loweredValueSymbols,
                valueParameterHasDefaultValues: loweredDefaults,
                valueParameterIsVararg: loweredVararg,
                valueParameterAllowsNonLocalReturn: loweredNonLocalReturn,
                typeParameterSymbols: originalSignature?.typeParameterSymbols ?? [],
                reifiedTypeParameterIndices: originalSignature?.reifiedTypeParameterIndices ?? []
            ),
            for: loweredSymbol
        )
    }
}
