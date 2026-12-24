
extension CallLowerer {
    func lowerEnumValuesCallExpr(
        _ exprID: ExprID,
        args: [CallArgument],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        // Preserve the intrinsic and its hidden token until inline expansion
        // supplies the concrete enum. The marker is preserved in serialized
        // inline bodies; native template bodies cannot execute the intrinsic.
        if let binding = sema.bindings.callBindings[exprID],
           let type = binding.substitutedTypeArguments.first,
           case let .typeParam(parameter) = sema.types.kind(of: type),
           sema.bindings.stdlibSpecialCallKind(for: exprID) == .enumValues {
            let token = lowerEnumTypeParameterToken(parameter.symbol, sema: sema, arena: arena, instructions: &instructions)
            let result = arena.appendTemporary(type: sema.bindings.exprTypes[exprID])
            emitReifiedEnumValues(symbol: binding.chosenCallee, token: token, result: result,
                                  interner: interner, instructions: &instructions)
            return result
        }
        guard sema.bindings.stdlibSpecialCallKind(for: exprID) == .enumValues else { return nil }
        return lowerEnumEntryCollectionCallExpr(
            exprID,
            args: args,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }

    func lowerEnumEntriesCallExpr(
        _ exprID: ExprID,
        args: [CallArgument],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard sema.bindings.stdlibSpecialCallKind(for: exprID) == .enumEntries else { return nil }
        if let binding = sema.bindings.callBindings[exprID],
           sema.wellKnownSymbols.enumIntrinsic(for: binding.chosenCallee) == .enumEntries,
           let type = binding.substitutedTypeArguments.first,
           case let .typeParam(parameter) = sema.types.kind(of: type),
           let values = sema.symbols.lookupAll(fqName: KnownCompilerNames(interner: interner).kotlinEnumValuesFQName)
               .first(where: { sema.wellKnownSymbols.enumIntrinsic(for: $0) == .enumValues })
        {
            let token = lowerEnumTypeParameterToken(parameter.symbol, sema: sema, arena: arena, instructions: &instructions)
            let array = arena.appendTemporary(type: sema.types.anyType)
            emitReifiedEnumValues(symbol: values, token: token, result: array,
                                  interner: interner, instructions: &instructions)
            let count = arena.appendTemporary(type: sema.types.intType)
            instructions.append(.call(callee: interner.intern("__kk_array_size"), arguments: [array],
                                      result: count, canThrow: false))

            // The encoded nominal token's unsigned payload is the same stable
            // class ID used by the concrete enum's generated entries property.
            let shift = arena.appendExpr(.intLiteral(RuntimeTypeCheckToken.payloadShift), type: sema.types.intType)
            instructions.append(.constValue(result: shift, value: .intLiteral(RuntimeTypeCheckToken.payloadShift)))
            let classID = arena.appendTemporary(type: sema.types.longType)
            instructions.append(.call(callee: interner.intern("kk_op_ushr"), arguments: [token, shift],
                                      result: classID, canThrow: false))
            let result = arena.appendTemporary(type: sema.bindings.exprTypes[exprID])
            instructions.append(.call(callee: interner.intern("kk_enum_make_entries_list_cached"),
                                      arguments: [array, count, classID], result: result, canThrow: false))
            return result
        }
        return lowerEnumEntryCollectionCallExpr(
            exprID,
            args: args,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }

    private func lowerEnumTypeParameterToken(
        _ parameter: SymbolID, sema: SemaModule, arena: KIRArena, instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let tokenSymbol = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: parameter)
        if let capturedToken = driver.ctx.localValue(for: tokenSymbol) {
            return capturedToken
        }
        let token = arena.appendExpr(.symbolRef(tokenSymbol), type: sema.types.intType)
        instructions.append(.constValue(result: token, value: .symbolRef(tokenSymbol)))
        return token
    }

    private func emitReifiedEnumValues(
        symbol: SymbolID, token: KIRExprID, result: KIRExprID, interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        instructions.append(.call(symbol: symbol, callee: interner.intern("$reifiedEnumValues"),
                                  arguments: [token], result: result, canThrow: false))
    }

    private func lowerEnumEntryCollectionCallExpr(
        _ exprID: ExprID,
        args: [CallArgument],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        let enumTypeArgument = sema.bindings.callBindings[exprID]?.substitutedTypeArguments.first
            .flatMap { resolveConcreteEnumTypeArgument($0, sema: sema) }
        let plan = LeanParser.enumStdlibExpansionPlan(EnumStdlibExpansionInput(
            stdlibKind: enumStdlibKindCode(sema.bindings.stdlibSpecialCallKind(for: exprID)),
            argumentCount: UInt64(args.count),
            concreteEnumTypeArgument: enumTypeArgument != nil,
            hasCompanionTarget: false,
            companionValueOfTarget: false,
            enumValueOfTarget: false
        ))
        let runtimeCalleeName: String
        switch plan {
        case .enumValues:
            runtimeCalleeName = "kk_enum_make_values_array"
        case .enumEntries:
            runtimeCalleeName = "kk_enum_make_entries_list_cached"
        default:
            return nil
        }

        guard let enumTypeArgument else { return nil }
        return emitEnumEntryCollection(
            classType: enumTypeArgument.classType, nominalSymbol: enumTypeArgument.nominalSymbol,
            boundType: sema.bindings.exprTypes[exprID] ?? sema.types.anyType, runtimeCalleeName: runtimeCalleeName,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
    }

    func lowerEnumValueOfCallExpr(
        _ exprID: ExprID,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard let callBinding = sema.bindings.callBindings[exprID],
              sema.wellKnownSymbols.enumIntrinsic(for: callBinding.chosenCallee) == .enumValueOf
        else { return nil }
        let enumTypeArgument = callBinding.substitutedTypeArguments.first
            .flatMap { resolveConcreteEnumTypeArgument($0, sema: sema) }
        let valueOfName = interner.intern("valueOf")
        let companionTargetSymbol = enumTypeArgument.flatMap {
            sema.symbols.companionObjectSymbol(for: $0.classType.classSymbol)
        }
        let nominalSymbol = enumTypeArgument?.nominalSymbol
        let companionFQName = companionTargetSymbol.flatMap { sema.symbols.symbol($0)?.fqName }
            ?? nominalSymbol?.fqName
        let companionValueOfSymbol = companionTargetSymbol.flatMap { _ in
            companionFQName.flatMap { sema.symbols.lookupAll(fqName: $0 + [valueOfName]).first }
        }
        let enumValueOfSymbol = nominalSymbol.flatMap {
            sema.symbols.lookupAll(fqName: $0.fqName + [valueOfName]).first
        }
        let plan = LeanParser.enumStdlibExpansionPlan(EnumStdlibExpansionInput(
            stdlibKind: enumStdlibKindCode(.enumValueOf),
            argumentCount: UInt64(args.count),
            concreteEnumTypeArgument: enumTypeArgument != nil,
            hasCompanionTarget: companionTargetSymbol != nil,
            companionValueOfTarget: companionValueOfSymbol != nil,
            enumValueOfTarget: enumValueOfSymbol != nil
        ))

        guard case let .enumValueOf(target) = plan,
              let enumTypeArgument
        else { return nil }
        let targetSymbol: SymbolID
        let valueOfSymbol: SymbolID
        switch target {
        case .companion:
            guard let companionTargetSymbol, let companionValueOfSymbol else { return nil }
            targetSymbol = companionTargetSymbol
            valueOfSymbol = companionValueOfSymbol
        case .enumType:
            guard let enumValueOfSymbol else { return nil }
            targetSymbol = enumTypeArgument.nominalSymbol.id
            valueOfSymbol = enumValueOfSymbol
        }

        let targetType = sema.types.make(.classType(ClassType(
            classSymbol: targetSymbol,
            args: [],
            nullability: .nonNull
        )))
        let boundType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType

        let targetReceiverExpr = arena.appendExpr(.symbolRef(targetSymbol), type: targetType)
        instructions.append(.constValue(result: targetReceiverExpr, value: .symbolRef(targetSymbol)))

        let nameArg = driver.lowerExpr(
            args[0].expr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )

        let result = arena.appendTemporary(type: boundType)
        instructions.append(.call(
            symbol: valueOfSymbol,
            callee: valueOfName,
            arguments: [targetReceiverExpr, nameArg],
            result: result,
            canThrow: true
        ))
        return result
    }
}

private func resolveConcreteEnumTypeArgument(
    _ type: TypeID,
    sema: SemaModule
) -> (classType: ClassType, nominalSymbol: SemanticSymbol)? {
    guard case let .classType(classType) = sema.types.kind(of: type),
          let nominalSymbol = sema.symbols.symbol(classType.classSymbol),
          nominalSymbol.kind == .enumClass
    else { return nil }
    return (classType, nominalSymbol)
}

private func enumStdlibKindCode(_ kind: StdlibSpecialCallKind?) -> UInt8 {
    guard let kind else { return 0 }
    switch kind {
    case .enumValues: return 1
    case .enumEntries: return 2
    case .enumValueOf: return 3
    default: return 0
    }
}

/// Emits the enum's lazy initializer — `$enumEnsureInit$`, whose body also
/// runs the companion's lazy init — modelling the JVM `<clinit>` that any
/// enum API (`values`, `valueOf`, `entries`, `enumValues`, `enumEntries`,
/// `enumValueOf`) must trigger on first access.
///
/// Call sites lowered while the enum class itself is still unlowered (a
/// forward reference in source order) cannot resolve the helper symbol yet;
/// a `.symbolRef` to the first entry field is emitted instead and
/// `insertEnumLazyInitTriggers` rewrites it into the init calls, preserving
/// the entries-then-companion order. Storage-free literal enums have no
/// ensure-init — only a companion carrying init side effects needs a call.
func emitEnumLazyInitGuard(
    enumSymbol: SymbolID,
    entryFieldSymbols: [SymbolID],
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) {
    let ensureInitName = interner.intern(EnumPropertyHelperNames.ensureInitName)
    let enumEnsureInit = sema.symbols.symbol(enumSymbol).flatMap { enumInfo in
        sema.symbols.lookupAll(
            fqName: enumInfo.fqName + [ensureInitName]
        ).first(where: { sema.symbols.symbol($0)?.kind == .function })
    }
    let companionSymbol = sema.symbols.companionObjectSymbolIfKnown(for: enumSymbol)
    let lazyInitName = companionSymbol.map {
        interner.intern("__companion_lazy_init_\($0.rawValue)")
    }
    let localCompanionInit = lazyInitName.flatMap { name in
        arena.declarations.first(where: { decl in
            guard case let .function(function) = decl else { return false }
            return function.name == name
        }).flatMap { decl -> SymbolID? in
            guard case let .function(function) = decl else { return nil }
            return function.symbol
        }
    }
    let importedCompanionInit = companionSymbol.flatMap {
        sema.symbols.objectLazyInitializerSymbol(for: $0)
    }.flatMap { symbol in
        sema.symbols.symbol(symbol) == nil ? nil : symbol
    }
    guard let choice = LeanParser.enumLazyInitGuardChoice(
        enumEnsureInit: enumEnsureInit,
        localCompanionInit: localCompanionInit,
        importedCompanionInit: importedCompanionInit,
        entryMarker: entryFieldSymbols.first
    ) else {
        preconditionFailure("Lean enum lazy-init guard decision failed")
    }
    switch choice {
    case .none:
        break
    case let .enumEnsureInit(symbol):
        instructions.append(.call(
            symbol: symbol,
            callee: ensureInitName,
            arguments: [],
            result: arena.appendTemporary(type: sema.types.unitType),
            canThrow: true
        ))
    case let .localCompanionInit(symbol):
        guard let lazyInitName else {
            preconditionFailure("Lean selected a missing local companion initializer")
        }
        instructions.append(.call(
            symbol: symbol,
            callee: lazyInitName,
            arguments: [],
            result: arena.appendTemporary(type: sema.types.unitType),
            canThrow: true
        ))
    case let .importedCompanionInit(symbol):
        guard let importedInfo = sema.symbols.symbol(symbol) else {
            preconditionFailure("Lean selected an unknown imported companion initializer")
        }
        instructions.append(.call(
            symbol: symbol,
            callee: importedInfo.name,
            arguments: [],
            result: arena.appendTemporary(type: sema.types.unitType),
            canThrow: true
        ))
    case let .forwardReferenceMarker(symbol):
        let marker = arena.appendExpr(.symbolRef(symbol), type: sema.types.anyType)
        instructions.append(.constValue(result: marker, value: .symbolRef(symbol)))
    }
}

func emitEnumEntryCollection(
    classType: ClassType,
    nominalSymbol: SemanticSymbol,
    boundType: TypeID,
    runtimeCalleeName: String,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) -> KIRExprID {
    let intType = sema.types.intType

    let fieldOffsets = sema.symbols.nominalLayout(for: nominalSymbol.id)?.fieldOffsets ?? [:]
    let entries = sema.symbols.children(of: nominalSymbol.id)
        .compactMap { sema.symbols.symbol($0) }
        .filter { $0.kind == .field }
        .sorted(by: {
            let lhsOffset = $0.declSite?.start.offset ?? Int.max
            let rhsOffset = $1.declSite?.start.offset ?? Int.max
            if lhsOffset != rhsOffset { return lhsOffset < rhsOffset }
            let lhsFieldOffset = fieldOffsets[$0.id] ?? Int.max
            let rhsFieldOffset = fieldOffsets[$1.id] ?? Int.max
            if lhsFieldOffset != rhsFieldOffset { return lhsFieldOffset < rhsFieldOffset }
            return $0.id.rawValue < $1.id.rawValue
        })

    // Kotlin runs the enum's `<clinit>` — entry and companion init blocks —
    // the first time any enum API is touched, including these entry-point
    // collections.
    emitEnumLazyInitGuard(
        enumSymbol: classType.classSymbol,
        entryFieldSymbols: entries.map(\.id),
        sema: sema,
        arena: arena,
        interner: interner,
        instructions: &instructions
    )

    let enumValuesArray = arena.appendTemporary(type: sema.types.anyType)
    let entriesCountExpr = arena.appendExpr(.intLiteral(Int64(entries.count)), type: intType)
    instructions.append(.constValue(result: entriesCountExpr, value: .intLiteral(Int64(entries.count))))
    instructions.append(.call(callee: interner.intern("kk_array_new"), arguments: [entriesCountExpr], result: enumValuesArray, canThrow: false))

    let stringType = sema.types.stringType
    let boxOrdinalCallee = interner.intern("kk_enum_box_ordinal")
    let classID = RuntimeTypeCheckToken.stableNominalTypeID(
        symbol: classType.classSymbol,
        symbols: sema.symbols,
        interner: interner
    )
    let classIDExpr = arena.appendExpr(.intLiteral(classID), type: intType)
    instructions.append(.constValue(result: classIDExpr, value: .intLiteral(classID)))
    for (index, entry) in entries.enumerated() {
        let indexExpr = arena.appendExpr(.intLiteral(Int64(index)), type: intType)
        instructions.append(.constValue(result: indexExpr, value: .intLiteral(Int64(index))))

        let nameExpr = arena.appendExpr(.stringLiteral(entry.name), type: stringType)
        instructions.append(.constValue(result: nameExpr, value: .stringLiteral(entry.name)))

        // Box the ordinal (tagged with its declared name and the enum
        // class's stable nominal type ID, see kk_enum_box_ordinal) instead
        // of storing a pre-baked name string -- see the matching fix in
        // DataEnumSealedSynthesisPass+EnumSynthesis.swift's
        // appendEnumOrdinalArrayCreation for the full rationale. This is
        // a separate, duplicated code path (enumValues<T>()/enumEntries<T>()
        // rather than T.values()/T.entries) that had the same bug.
        let entryExpr = arena.appendTemporary(type: sema.types.anyType)
        instructions.append(.call(callee: boxOrdinalCallee, arguments: [indexExpr, nameExpr, classIDExpr], result: entryExpr, canThrow: false))
        instructions.append(.call(
            callee: interner.intern("kk_array_set"),
            arguments: [enumValuesArray, indexExpr, entryExpr],
            result: nil,
            canThrow: false
        ))
    }

    let enumName = interner.resolve(nominalSymbol.name)
    let countHelperName = interner.intern("\(enumName)$enumValuesCount")
    let countHelperFQName = nominalSymbol.fqName + [countHelperName]
    let countSymbol = sema.symbols.lookupAll(fqName: countHelperFQName).first

    let countExpr: KIRExprID
    if let countSymbol {
        let countResult = arena.appendTemporary(type: intType)
        instructions.append(.call(symbol: countSymbol, callee: countHelperName, arguments: [], result: countResult, canThrow: false))
        countExpr = countResult
    } else {
        let countLiteral = arena.appendExpr(.intLiteral(Int64(entries.count)), type: intType)
        instructions.append(.constValue(result: countLiteral, value: .intLiteral(Int64(entries.count))))
        countExpr = countLiteral
    }

    let cachedClassIDExpr = arena.appendExpr(.intLiteral(classID), type: intType)
    instructions.append(.constValue(result: cachedClassIDExpr, value: .intLiteral(classID)))

    let result = arena.appendTemporary(type: boundType)
    instructions.append(.call(
        callee: interner.intern(runtimeCalleeName),
        arguments: [enumValuesArray, countExpr, cachedClassIDExpr],
        result: result,
        canThrow: false
    ))
    return result
}
