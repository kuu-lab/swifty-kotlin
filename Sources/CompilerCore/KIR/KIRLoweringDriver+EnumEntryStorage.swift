enum EnumPropertyHelperNames {
    static let getterPrefix = "$enumConstructorProperty$"
    static let setterPrefix = "$enumPropertySetter$"
    static let ensureInitName = "$enumEnsureInit$"

    private static func helperName(_ text: String) -> Bool {
        (text.hasPrefix(getterPrefix) && text.count > getterPrefix.count)
            || (text.hasPrefix(setterPrefix) && text.count > setterPrefix.count)
            || text == ensureInitName
    }

    static func isGeneratedSourceHelper(
        _ symbol: SemanticSymbol, symbols: SymbolTable, interner: StringInterner
    ) -> Bool {
        // These are the flags and owner installed by defineEnumHelperSymbol.
        // Backtick-escaped Kotlin member names may use the same spelling.
        guard symbol.kind == .function,
              symbol.flags.contains([.synthetic, .static]),
              !symbol.flags.contains(.importedLibrary),
              let owner = symbols.parentSymbolIfKnown(for: symbol.id),
              symbols.symbol(owner)?.kind == .enumClass
        else { return false }
        return helperName(interner.resolve(symbol.name))
    }

    static func isGeneratedHelper(
        _ symbol: SemanticSymbol, sema: SemaModule, interner: StringInterner
    ) -> Bool {
        let symbols = sema.symbols
        guard symbol.flags.contains(.importedLibrary) else {
            return isGeneratedSourceHelper(symbol, symbols: symbols, interner: interner)
        }
        guard symbol.kind == .function,
              let owner = symbols.parentSymbolIfKnown(for: symbol.id),
              symbols.symbol(owner)?.kind == .enumClass
        else { return false }
        let name = interner.resolve(symbol.name)
        guard helperName(name),
              // A legacy record without producer evidence must retain its
              // previous reflection behavior, not be guessed from spelling.
              symbols.importedKotlinCallableBodyOrigin(for: symbol.id) == .noSourceBody,
              let signature = symbols.functionSignature(for: symbol.id),
              signature.receiverType == nil,
              signature.contextReceiverTypes.isEmpty,
              signature.contextParameterTypes.isEmpty,
              signature.typeParameterSymbols.isEmpty,
              !signature.isSuspend
        else { return false }
        let parameterNames = signature.valueParameterSymbols.compactMap {
            symbols.symbol($0).map { interner.resolve($0.name) }
        }
        if name == ensureInitName {
            return signature.parameterTypes.isEmpty && signature.returnType == sema.types.unitType
        }
        if name.hasPrefix(getterPrefix) {
            guard signature.parameterTypes.count == 1, parameterNames == ["$receiver"],
                  case let .classType(receiver) = sema.types.kind(of: signature.parameterTypes[0])
            else { return false }
            return receiver.classSymbol == owner && receiver.nullability == .nonNull && receiver.args.isEmpty
        }
        return signature.parameterTypes.count == 2 && parameterNames == ["$receiver", "$value"]
            && signature.parameterTypes[0] == sema.types.anyType
            && signature.returnType == sema.types.unitType
    }

    /// owner symbol rawValue is not stable across .kklib boundaries, so
    /// `EnumNameAccessLoweringPass` rewrites it to the ID-free helper.
    static func placeholder(
        prefix: String,
        ownerSymbol: SymbolID,
        propertyName: InternedString,
        interner: StringInterner
    ) -> InternedString {
        interner.intern("\(prefix)\(ownerSymbol.rawValue)$\(interner.resolve(propertyName))")
    }
}

extension KIRLoweringDriver {
    private struct EnumStoredProperty {
        let name: InternedString
        let type: TypeID
        let isMutable: Bool
    }

    private struct EnumEntryBodyProperty {
        let propertyIndex: Int
        let name: InternedString
        let symbol: SymbolID
        let initializer: ExprID?
        let type: TypeID
    }

    private typealias EnumEntryBodyGetterSymbols = [[InternedString: SymbolID]]

    /// The helper names are intentionally free of the owner symbol's
    /// rawValue: symbol IDs are re-assigned on .kklib import, so an ID-bearing
    /// name would make the helper's fqName unresolvable for consumers. The
    /// enum's fqName already scopes the helper, so the property name alone is
    /// unique.
    func synthesizeEnumConstructorPropertyHelperFunctions(
        classDecl: ClassDecl,
        ownerSymbol: SymbolID,
        shared: KIRLoweringSharedContext,
        compilationCtx _: CompilationContext
    ) -> [KIRDeclID] {
        let sema = shared.sema
        let ast = shared.ast
        let interner = shared.interner
        guard let ownerInfo = sema.symbols.symbol(ownerSymbol),
              ownerInfo.kind == .enumClass,
              !classDecl.enumEntries.isEmpty
        else {
            return []
        }
        let ensureInitFQName = ownerInfo.fqName + [interner.intern(EnumPropertyHelperNames.ensureInitName)]
        guard sema.symbols.lookupAll(fqName: ensureInitFQName).isEmpty else {
            return []
        }

        let entrySymbols: [SymbolID] = classDecl.enumEntries.map { entry in
            sema.symbols.lookupAll(fqName: ownerInfo.fqName + [entry.name]).first(where: { candidate in
                sema.symbols.symbol(candidate)?.kind == .field
                    && sema.symbols.parentSymbolIfKnown(for: candidate) == ownerSymbol
            }) ?? .invalid
        }
        guard !entrySymbols.contains(.invalid) else { return [] }

        let params = classDecl.primaryConstructorParams
        let primaryConstructorSymbol = sema.symbols.symbols(atDeclSite: classDecl.range)
            .first(where: { sema.symbols.symbol($0)?.kind == .constructor })
        let primaryConstructorSignature = primaryConstructorSymbol.flatMap {
            sema.symbols.functionSignature(for: $0)
        }
            ?? FunctionSignature(parameterTypes: [], returnType: sema.types.unitType, isSuspend: false)
        let entryConstructorBindings = entrySymbols.map {
            sema.bindings.enumEntryConstructorBinding(for: $0)
        }
        let argumentMappings = classDecl.enumEntries.enumerated().map { index, entry in
            if let binding = entryConstructorBindings[index],
               binding.chosenCallee == primaryConstructorSymbol
            {
                return binding.parameterMapping
            }
            guard primaryConstructorSymbol != nil else { return [:] }
            return OverloadResolver().buildParameterMapping(
                signature: primaryConstructorSignature,
                callArgs: entry.constructorArgs.map {
                    CallArg.source(
                        $0,
                        type: sema.bindings.exprTypes[$0.expr] ?? sema.types.anyType,
                        callRange: entry.range,
                        ast: ast
                    )
                },
                symbols: sema.symbols,
                typeSystem: sema.types
            ) ?? [:]
        }

        var storedProperties: [EnumStoredProperty] = []
        var storedPropertyIndexByName: [InternedString: Int] = [:]
        func addStoredProperty(_ property: EnumStoredProperty) {
            guard storedPropertyIndexByName[property.name] == nil else { return }
            storedPropertyIndexByName[property.name] = storedProperties.count
            storedProperties.append(property)
        }
        func classPropertySymbol(named name: InternedString) -> SymbolID? {
            sema.symbols.lookupAll(fqName: ownerInfo.fqName + [name])
                .first(where: { sema.symbols.symbol($0)?.kind == .property })
        }

        for param in params where param.isProperty {
            guard let propertySymbol = classPropertySymbol(named: param.name) else { continue }
            addStoredProperty(EnumStoredProperty(
                name: param.name,
                type: sema.symbols.propertyType(for: propertySymbol) ?? sema.types.anyType,
                isMutable: param.isMutableProperty
            ))
        }
        var bodyStoredPropertySymbols: [InternedString: SymbolID] = [:]
        for declID in classDecl.memberProperties {
            guard let decl = ast.arena.decl(declID),
                  case let .propertyDecl(property) = decl,
                  !property.isSynthesizedPrimaryConstructorProperty,
                  isPlainStoredEnumProperty(property),
                  !property.modifiers.contains(.abstract),
                  let propertySymbol = sema.bindings.declSymbols[declID]
            else {
                continue
            }
            bodyStoredPropertySymbols[property.name] = propertySymbol
            addStoredProperty(EnumStoredProperty(
                name: property.name,
                type: sema.symbols.propertyType(for: propertySymbol) ?? sema.types.anyType,
                isMutable: property.isVar
            ))
        }
        for declID in classDecl.memberProperties {
            guard let decl = ast.arena.decl(declID),
                  case let .propertyDecl(property) = decl,
                  property.delegateExpression != nil,
                  let propertySymbol = sema.bindings.declSymbols[declID],
                  let delegateStorageSymbol = sema.symbols.delegateStorageSymbol(for: propertySymbol),
                  let storageSymbol = sema.symbols.symbol(delegateStorageSymbol)
            else {
                continue
            }
            bodyStoredPropertySymbols[storageSymbol.name] = propertySymbol
            addStoredProperty(EnumStoredProperty(
                name: storageSymbol.name,
                type: sema.types.anyType,
                isMutable: false
            ))
        }
        for interfaceSymbol in sema.symbols.delegatedInterfaces(forClass: ownerSymbol) {
            guard let fieldSymbol = sema.symbols.classDelegationField(
                forClass: ownerSymbol,
                interface: interfaceSymbol
            ),
                  let fieldInfo = sema.symbols.symbol(fieldSymbol)
            else {
                continue
            }
            bodyStoredPropertySymbols[fieldInfo.name] = fieldSymbol
            addStoredProperty(EnumStoredProperty(
                name: fieldInfo.name,
                type: sema.symbols.propertyType(for: fieldSymbol) ?? sema.types.anyType,
                isMutable: false
            ))
        }
        let entryBodyProperties: [[EnumEntryBodyProperty]] = classDecl.enumEntries.map { entry in
            entry.memberProperties.enumerated().compactMap { propertyIndex, declID in
                guard let decl = ast.arena.decl(declID),
                      case let .propertyDecl(property) = decl,
                      isPlainStoredEnumProperty(property),
                      property.receiverType == nil,
                      !property.modifiers.contains(.abstract),
                      let propertySymbol = sema.bindings.declSymbols[declID]
                else {
                    return nil
                }
                let type = classPropertySymbol(named: property.name).flatMap { sema.symbols.propertyType(for: $0) }
                    ?? sema.symbols.propertyType(for: propertySymbol)
                    ?? sema.types.anyType
                return EnumEntryBodyProperty(
                    propertyIndex: propertyIndex,
                    name: property.name,
                    symbol: propertySymbol,
                    initializer: property.initializer,
                    type: type
                )
            }
        }
        let entryBodyGetterSymbols: EnumEntryBodyGetterSymbols = classDecl.enumEntries.map { entry in
            var getterSymbols: [InternedString: SymbolID] = [:]
            for declID in entry.memberProperties {
                guard let decl = ast.arena.decl(declID),
                      case let .propertyDecl(property) = decl,
                      property.getter.map({ $0.body != .unit }) == true,
                      let propertySymbol = sema.bindings.declSymbols[declID]
                else {
                    continue
                }
                getterSymbols[property.name] = propertySymbol
            }
            return getterSymbols
        }
        for entryProperties in entryBodyProperties {
            for property in entryProperties {
                let isMutable = classPropertySymbol(named: property.name)
                    .flatMap { sema.symbols.symbol($0)?.flags.contains(.mutable) }
                    ?? sema.symbols.symbol(property.symbol)?.flags.contains(.mutable)
                    ?? false
                addStoredProperty(EnumStoredProperty(name: property.name, type: property.type, isMutable: isMutable))
            }
        }
        for getterSymbols in entryBodyGetterSymbols {
            for (name, propertySymbol) in getterSymbols {
                let type = classPropertySymbol(named: name).flatMap { sema.symbols.propertyType(for: $0) }
                    ?? sema.symbols.propertyType(for: propertySymbol)
                    ?? sema.types.anyType
                addStoredProperty(EnumStoredProperty(name: name, type: type, isMutable: false))
            }
        }

        // Literal getters re-lower values, so vararg identity and mutable writes require entry storage.
        var expressionShapes: [[EnumEntryStorageExpressionKind]] = []
        for (entry, mapping) in zip(classDecl.enumEntries, argumentMappings) {
            for paramIndex in params.indices {
                if let argIndex = mapping.first(where: { $0.value == paramIndex })?.key {
                    expressionShapes.append(enumEntryStorageExpressionShape(
                        entry.constructorArgs[argIndex].expr,
                        ast: ast
                    ))
                } else if let defaultExpr = params[paramIndex].defaultValue {
                    expressionShapes.append(enumEntryStorageExpressionShape(defaultExpr, ast: ast))
                }
            }
        }

        let needsStorage = requireLeanResult(LeanParser.enumEntryStorageDecision(
            hasVararg: params.contains(where: \.isVararg),
            hasMutableStoredProperty: storedProperties.contains(where: \.isMutable),
            hasNonPrimaryConstructorBinding: entryConstructorBindings.contains { binding in
                guard let chosen = binding?.chosenCallee else { return false }
                return chosen != primaryConstructorSymbol
            },
            hasClassInitBlock: !classDecl.initBlocks.isEmpty,
            hasEntryInitBlock: classDecl.enumEntries.contains(where: { !$0.initBlocks.isEmpty }),
            hasEnumBodyStoredProperty: !bodyStoredPropertySymbols.isEmpty,
            hasEntryBodyProperty: entryBodyProperties.contains(where: { !$0.isEmpty }),
            hasEntryBodyGetter: entryBodyGetterSymbols.contains(where: { !$0.isEmpty }),
            expressionShapes: expressionShapes
        ))

        if !needsStorage {
            return synthesizeLiteralEnumPropertyGetters(
                classDecl: classDecl,
                ownerInfo: ownerInfo,
                argumentMappings: argumentMappings,
                storedProperties: storedProperties,
                shared: shared
            )
        }

        return synthesizeEnumEntryStorage(
            classDecl: classDecl,
            ownerInfo: ownerInfo,
            entrySymbols: entrySymbols,
            entryConstructorBindings: entryConstructorBindings,
            argumentMappings: argumentMappings,
            primaryConstructorSymbol: primaryConstructorSymbol,
            storedProperties: storedProperties,
            bodyStoredPropertySymbols: bodyStoredPropertySymbols,
            entryBodyProperties: entryBodyProperties,
            entryBodyGetterSymbols: entryBodyGetterSymbols,
            shared: shared
        )
    }

    private func isPlainStoredEnumProperty(_ property: PropertyDecl) -> Bool {
        property.delegateExpression == nil
            && property.explicitBackingField == nil
            && (property.getter?.body ?? .unit) == .unit
            && (property.setter?.body ?? .unit) == .unit
    }

    private func enumEntryStorageExpressionShape(
        _ exprID: ExprID,
        ast: ASTModule
    ) -> [EnumEntryStorageExpressionKind] {
        var shape: [EnumEntryStorageExpressionKind] = []
        var current = exprID
        while true {
            switch ast.arena.expr(current) {
            case .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral, .floatLiteral,
                 .doubleLiteral, .charLiteral, .boolLiteral, .stringLiteral, .nullLiteral:
                shape.append(.literal)
                return shape
            case let .unaryExpr(_, operand, _):
                shape.append(.unary)
                current = operand
            default:
                shape.append(.other)
                return shape
            }
        }
    }


    private func defineEnumHelperSymbol(
        name: InternedString,
        ownerInfo: SemanticSymbol,
        declSite: SourceRange,
        sema: SemaModule
    ) -> SymbolID {
        let symbol = sema.symbols.define(
            kind: .function,
            name: name,
            fqName: ownerInfo.fqName + [name],
            declSite: declSite,
            visibility: .public,
            flags: [.synthetic, .static]
        )
        sema.symbols.setParentSymbol(ownerInfo.id, for: symbol)
        return symbol
    }

    private func defineEnumHelperParameter(
        named name: String,
        helperSymbol: SymbolID,
        declSite: SourceRange,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID {
        let paramName = interner.intern(name)
        let helperFQName = sema.symbols.symbol(helperSymbol)?.fqName ?? []
        let symbol = sema.symbols.define(
            kind: .valueParameter,
            name: paramName,
            fqName: helperFQName + [paramName],
            declSite: declSite,
            visibility: .private,
            flags: [.synthetic]
        )
        sema.symbols.setParentSymbol(helperSymbol, for: symbol)
        return symbol
    }

    private func helperFunctionExists(
        name: InternedString,
        ownerInfo: SemanticSymbol,
        sema: SemaModule
    ) -> Bool {
        sema.symbols.lookupAll(fqName: ownerInfo.fqName + [name])
            .contains(where: { sema.symbols.symbol($0)?.kind == .function })
    }

    /// `emitCase` must end its block with a return or return `false` to fall
    /// through to the next ordinal.
    private func emitEnumOrdinalSwitch(
        receiver: KIRExprID,
        entryCount: Int,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        trapResultType: TypeID?,
        body: inout KIRLoweringEmitContext,
        emitCase: (Int, inout KIRLoweringEmitContext) -> Bool
    ) {
        let intType = sema.types.intType
        let unboxedOrdinal = emitNonThrowingCall(
            callee: ABILoweringPass.primitiveUnboxingCallee(for: .int, interner: interner),
            arg: receiver,
            resultType: intType,
            arena: arena,
            into: &body.instructions
        )
        for ordinal in 0 ..< entryCount {
            let ordinalExpr = emitConstant(.intLiteral(Int64(ordinal)), type: intType, arena: arena, into: &body)
            let matchLabel = ctx.makeLoopLabel()
            let nextLabel = ctx.makeLoopLabel()
            body.append(.jumpIfEqual(lhs: unboxedOrdinal, rhs: ordinalExpr, target: matchLabel))
            body.append(.jump(nextLabel))
            body.append(.label(matchLabel))
            if !emitCase(ordinal, &body) {
                body.append(.jump(nextLabel))
            }
            body.append(.label(nextLabel))
        }
        let fallbackResult = arena.appendTemporary(type: trapResultType ?? sema.types.unitType)
        body.append(.call(
            callee: interner.intern("kk_abort_unreachable"),
            arguments: [],
            result: fallbackResult,
            canThrow: false,
            isSuperCall: false
        ))
        if trapResultType != nil {
            body.append(.returnValue(fallbackResult))
        } else {
            body.append(.returnUnit)
        }
    }

    private func appendEnumGetterHelper(
        property: EnumStoredProperty,
        ownerInfo: SemanticSymbol,
        classDecl: ClassDecl,
        shared: KIRLoweringSharedContext,
        declIDs: inout [KIRDeclID],
        emitPrologue: (inout KIRLoweringEmitContext) -> Void = { _ in },
        emitCase: (Int, inout KIRLoweringEmitContext) -> KIRExprID?
    ) {
        let sema = shared.sema
        let arena = shared.arena
        let interner = shared.interner
        let receiverType = sema.types.make(.classType(ClassType(
            classSymbol: ownerInfo.id, args: [], nullability: .nonNull
        )))
        let helperName = interner.intern(EnumPropertyHelperNames.getterPrefix + interner.resolve(property.name))
        guard !helperFunctionExists(name: helperName, ownerInfo: ownerInfo, sema: sema) else { return }
        let helperSymbol = defineEnumHelperSymbol(
            name: helperName, ownerInfo: ownerInfo, declSite: classDecl.range, sema: sema
        )
        let receiverParamSymbol = defineEnumHelperParameter(
            named: "$receiver", helperSymbol: helperSymbol, declSite: classDecl.range, sema: sema, interner: interner
        )
        sema.symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [receiverType],
                returnType: property.type,
                isSuspend: false,
                canThrow: false,
                valueParameterSymbols: [receiverParamSymbol],
                valueParameterHasDefaultValues: [false],
                valueParameterIsVararg: [false]
            ),
            for: helperSymbol
        )

        let helperBody = ctx.withNewScope { () -> [KIRInstruction] in
            ctx.setCurrentFunctionSymbol(helperSymbol)
            ctx.beginCallableLoweringScope()
            let receiverRef = arena.appendExpr(.symbolRef(receiverParamSymbol), type: receiverType)
            var body: KIRLoweringEmitContext = [.beginBlock]
            body.append(.constValue(result: receiverRef, value: .symbolRef(receiverParamSymbol)))
            emitPrologue(&body)
            emitEnumOrdinalSwitch(
                receiver: receiverRef,
                entryCount: classDecl.enumEntries.count,
                sema: sema, arena: arena, interner: interner,
                trapResultType: property.type,
                body: &body
            ) { ordinal, caseBody in
                guard let value = emitCase(ordinal, &caseBody) else { return false }
                caseBody.append(.returnValue(value))
                return true
            }
            body.append(.endBlock)
            return body.instructions
        }
        let generatedDecls = ctx.drainGeneratedCallableDecls()
        declIDs.append(arena.appendDecl(.function(KIRFunction(
            symbol: helperSymbol,
            name: helperName,
            params: [KIRParameter(symbol: receiverParamSymbol, type: receiverType)],
            returnType: property.type,
            body: helperBody,
            isSuspend: false,
            isInline: false,
            sourceRange: nil
        ))))
        declIDs.append(contentsOf: generatedDecls)
    }


    private func synthesizeLiteralEnumPropertyGetters(
        classDecl: ClassDecl,
        ownerInfo: SemanticSymbol,
        argumentMappings: [[Int: Int]],
        storedProperties: [EnumStoredProperty],
        shared: KIRLoweringSharedContext
    ) -> [KIRDeclID] {
        let sema = shared.sema
        let arena = shared.arena
        var declIDs: [KIRDeclID] = []
        for (paramIndex, param) in classDecl.primaryConstructorParams.enumerated() where param.isProperty {
            guard let property = storedProperties.first(where: { $0.name == param.name }) else { continue }
            appendEnumGetterHelper(
                property: property,
                ownerInfo: ownerInfo,
                classDecl: classDecl,
                shared: shared,
                declIDs: &declIDs
            ) { ordinal, body in
                let entry = classDecl.enumEntries[ordinal]
                if let argIndex = argumentMappings[ordinal].first(where: { $0.value == paramIndex })?.key {
                    return lowerExpr(entry.constructorArgs[argIndex].expr, shared: shared, emit: &body)
                }
                if let defaultExpr = param.defaultValue {
                    return lowerExpr(defaultExpr, shared: shared, emit: &body)
                }
                let defaultValue = defaultKIRStorageValueKind(for: property.type, sema: sema)
                let valueExpr = emitConstant(defaultValue, type: property.type, arena: arena, into: &body)
                return valueExpr
            }
        }
        return declIDs
    }


    private func synthesizeEnumEntryStorage(
        classDecl: ClassDecl,
        ownerInfo: SemanticSymbol,
        entrySymbols: [SymbolID],
        entryConstructorBindings: [CallBinding?],
        argumentMappings: [[Int: Int]],
        primaryConstructorSymbol: SymbolID?,
        storedProperties: [EnumStoredProperty],
        bodyStoredPropertySymbols: [InternedString: SymbolID],
        entryBodyProperties: [[EnumEntryBodyProperty]],
        entryBodyGetterSymbols: EnumEntryBodyGetterSymbols,
        shared: KIRLoweringSharedContext
    ) -> [KIRDeclID] {
        let sema = shared.sema
        let arena = shared.arena
        let interner = shared.interner
        let ownerSymbol = ownerInfo.id
        var declIDs: [KIRDeclID] = []

        // Slot globals live under a pseudo-scope so they are not mistaken for
        // enum entries (direct `.field` children of the enum's fqName).
        let storageScope = ownerInfo.fqName + [interner.intern("$enumStorage")]
        func defineGlobal(_ name: String, type: TypeID) -> SymbolID {
            let interned = interner.intern(name)
            let symbol = sema.symbols.define(
                kind: .field, name: interned, fqName: storageScope + [interned],
                declSite: nil, visibility: .private, flags: [.synthetic]
            )
            declIDs.append(arena.appendDecl(.global(KIRGlobal(symbol: symbol, type: type))))
            return symbol
        }

        var classSlots: [[InternedString: SymbolID]] = []
        var entrySlots: [[InternedString: SymbolID]] = []
        let classLevelNames = Set(
            classDecl.primaryConstructorParams.filter(\.isProperty).map(\.name)
        ).union(bodyStoredPropertySymbols.keys)
        for (ordinal, entry) in classDecl.enumEntries.enumerated() {
            let entryName = interner.resolve(entry.name)
            var slots: [InternedString: SymbolID] = [:]
            for property in storedProperties where classLevelNames.contains(property.name) {
                slots[property.name] = defineGlobal("\(entryName)$\(interner.resolve(property.name))", type: property.type)
            }
            classSlots.append(slots)
            var overrides: [InternedString: SymbolID] = [:]
            for property in entryBodyProperties[ordinal] {
                overrides[property.name] = defineGlobal(
                    "\(entryName)$body$\(interner.resolve(property.name))", type: property.type
                )
            }
            entrySlots.append(overrides)
        }
        func slot(for name: InternedString, ordinal: Int) -> SymbolID? {
            entrySlots[ordinal][name] ?? classSlots[ordinal][name]
        }

        let flagSymbol = defineGlobal("$initialized", type: sema.types.booleanType)
        let ensureInitName = interner.intern(EnumPropertyHelperNames.ensureInitName)
        let ensureInitSymbol = defineEnumHelperSymbol(
            name: ensureInitName, ownerInfo: ownerInfo, declSite: classDecl.range, sema: sema
        )
        sema.symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: sema.types.unitType, isSuspend: false),
            for: ensureInitSymbol
        )

        let ensureInitBody = ctx.withNewScope { () -> [KIRInstruction] in
            ctx.setCurrentFunctionSymbol(ensureInitSymbol)
            ctx.beginCallableLoweringScope()
            var body: KIRLoweringEmitContext = [.beginBlock]
            let doneLabel = emitLazyInitFlagCheck(flagSymbol, shared: shared, body: &body)
            let initializerInstructionsStart = body.count

            // KUU-3225: `$enumEnsureInit$` is the enum class's <clinit> —
            // on the JVM its supertype companions initialize before any
            // entry is constructed.
            emitSupertypeCompanionInitCalls(
                for: ownerSymbol, sema: sema, arena: arena, interner: interner,
                instructions: &body.instructions
            )

            let enumType = sema.types.make(.classType(ClassType(
                classSymbol: ownerSymbol, args: [], nullability: .nonNull
            )))
            for (ordinal, entry) in classDecl.enumEntries.enumerated() {
                let entrySymbol = entrySymbols[ordinal]
                let thisExpr = emitConstant(.symbolRef(entrySymbol), type: enumType, arena: arena, into: &body)
                ctx.setImplicitReceiver(symbol: entrySymbol, exprID: thisExpr)

                ctx.enumEntryStorageSlots = Dictionary(
                    uniqueKeysWithValues: bodyStoredPropertySymbols.compactMap { name, propertySymbol in
                        classSlots[ordinal][name].map { (propertySymbol, $0) }
                    }
                )
                let selectedBinding = entryConstructorBindings[ordinal]
                if let constructorSymbol = selectedBinding?.chosenCallee ?? primaryConstructorSymbol {
                    let providedArguments = entry.constructorArgs.map {
                        lowerExpr($0.expr, shared: shared, emit: &body)
                    }
                    emitEnumEntryConstructorInitialization(
                        constructorSymbol: constructorSymbol,
                        arguments: entry.constructorArgs,
                        providedArguments: providedArguments,
                        binding: selectedBinding ?? CallBinding(
                            chosenCallee: constructorSymbol,
                            substitutedTypeArguments: [],
                            parameterMapping: argumentMappings[ordinal]
                        ),
                        primaryConstructorSymbol: primaryConstructorSymbol,
                        classDecl: classDecl,
                        ownerSymbol: ownerSymbol,
                        classSlots: classSlots[ordinal],
                        storedProperties: storedProperties,
                        shared: shared,
                        body: &body
                    )
                } else {
                    emitClassDelegationInitializers(
                        ownerSymbol: ownerSymbol,
                        receiverID: ctx.activeImplicitReceiverExprID()!,
                        superTypeEntries: classDecl.superTypeEntries,
                        shared: shared,
                        body: &body
                    )
                    emitClassBodyInitializers(classDecl: classDecl, shared: shared, body: &body)
                }
                ctx.enumEntryStorageSlots = [:]

                ctx.enumEntryStorageSlots = Dictionary(
                    uniqueKeysWithValues: entryBodyProperties[ordinal].compactMap { property in
                        entrySlots[ordinal][property.name].map { (property.symbol, $0) }
                    }
                )
                let entryBodyInitOrder = entry.classBodyInitOrder.isEmpty
                    ? entry.memberProperties.indices.map(ClassBodyInitMember.property)
                        + entry.initBlocks.indices.map(ClassBodyInitMember.initBlock)
                    : entry.classBodyInitOrder
                for member in entryBodyInitOrder {
                    switch member {
                    case let .property(index):
                        guard let property = entryBodyProperties[ordinal].first(where: {
                                  $0.propertyIndex == index
                              }),
                              let initializer = property.initializer,
                              let slotSymbol = entrySlots[ordinal][property.name]
                        else {
                            continue
                        }
                        let value = lowerExpr(initializer, shared: shared, emit: &body)
                        emitEnumSlotStore(value, to: slotSymbol, type: property.type, arena: arena, body: &body)
                    case let .initBlock(index):
                        guard entry.initBlocks.indices.contains(index) else { continue }
                        emitInitBlock(entry.initBlocks[index], shared: shared, body: &body)
                    }
                }
                ctx.enumEntryStorageSlots = [:]

                ctx.clearImplicitReceiver()
            }

            // Kotlin runs the enum's companion object initializer as part of
            // the enum's <clinit>, after the enum entries. Folding the call
            // here lets every enum-API surface trigger full first-access
            // initialization by calling `$enumEnsureInit$` alone — including
            // paths the entry-reference trigger pass cannot see (the
            // synthesized values/valueOf/entries bodies and enumValues).
            // KUU-3827: with no `companion object`, `companion {}` block
            // members still share that <clinit> — their `$CompanionBlocks`
            // ensure-init is the fold target instead. An enum without a
            // source companion still owns a *synthetic* companion symbol
            // (hosting values/valueOf/entries) that never registers a lazy
            // init, so resolve whichever target actually has one. A real
            // companion's ensure-init already folds the blocks call inside
            // itself, so a single call covers both.
            let companionLazyInit = sema.symbols.companionObjectSymbolIfKnown(for: ownerSymbol)
                .flatMap({ ctx.objectLazyInit(for: $0) })
                ?? sema.symbols.companionBlockObjectSymbol(for: ownerSymbol, interner: interner)
                    .flatMap({ ctx.objectLazyInit(for: $0) })
            if let companionLazyInit {
                let companionInitResult = arena.appendTemporary(type: sema.types.unitType)
                body.append(.call(
                    symbol: companionLazyInit.ensureInitSymbol,
                    callee: companionLazyInit.ensureInitName,
                    arguments: [],
                    result: companionInitResult,
                    canThrow: true
                ))
            }

            var initializerInstructions = KIRLoweringEmitContext(
                Array(body.instructions[initializerInstructionsStart..<body.endIndex])
            )
            initializerInstructions.instructionLocations = Array(
                body.instructionLocations[initializerInstructionsStart..<body.endIndex]
            )
            body.removeSubrange(initializerInstructionsStart..<body.endIndex)

            let exceptionSlot = arena.appendTemporary(type: sema.types.nullableAnyType)
            let exceptionTypeSlot = arena.appendTemporary(type: sema.types.intType)
            let nullException = arena.appendExpr(.null, type: sema.types.nullableAnyType)
            let unknownType = arena.appendExpr(.intLiteral(0), type: sema.types.intType)
            body.append(.constValue(result: nullException, value: .null))
            body.append(.constValue(result: unknownType, value: .intLiteral(0)))
            body.append(.copy(from: nullException, to: exceptionSlot))
            body.append(.copy(from: unknownType, to: exceptionTypeSlot))

            let initializerFailureLabel = ctx.makeLoopLabel()
            controlFlowLowerer.appendThrowAwareInstructions(
                initializerInstructions,
                exceptionSlot: exceptionSlot,
                exceptionTypeSlot: exceptionTypeSlot,
                thrownTarget: initializerFailureLabel,
                sema: sema,
                interner: interner,
                arena: arena,
                emit: &body
            )
            body.append(.jump(doneLabel))
            body.append(.label(initializerFailureLabel))

            let errorFQName = [interner.intern("kotlin"), interner.intern("Error")]
            let rethrowErrorLabel = ctx.makeLoopLabel()
            if let errorSymbol = sema.symbols.lookup(fqName: errorFQName) {
                let errorType = sema.types.make(.classType(ClassType(
                    classSymbol: errorSymbol,
                    args: [],
                    nullability: .nonNull
                )))
                let errorTypeToken = arena.appendExpr(
                    .intLiteral(RuntimeTypeCheckToken.encode(type: errorType, sema: sema, interner: interner)),
                    type: sema.types.intType
                )
                let isError = arena.appendTemporary(type: sema.types.booleanType)
                let trueValue = arena.appendExpr(.boolLiteral(true), type: sema.types.booleanType)
                body.append(.constValue(result: errorTypeToken, value: .intLiteral(
                    RuntimeTypeCheckToken.encode(type: errorType, sema: sema, interner: interner)
                )))
                body.append(.constValue(result: trueValue, value: .boolLiteral(true)))
                body.append(.call(
                    callee: interner.intern("kk_op_is"),
                    arguments: [exceptionSlot, errorTypeToken],
                    result: isError,
                    canThrow: false
                ))
                body.append(.jumpIfEqual(lhs: isError, rhs: trueValue, target: rethrowErrorLabel))
            }

            let wrappedException = arena.appendTemporary(type: sema.types.anyType)
            body.append(.call(
                callee: interner.intern("__kk_exception_in_initializer_error_new_cause"),
                arguments: [exceptionSlot],
                result: wrappedException,
                canThrow: false
            ))
            body.append(.rethrow(value: wrappedException))
            if sema.symbols.lookup(fqName: errorFQName) != nil {
                body.append(.label(rethrowErrorLabel))
                body.append(.rethrow(value: exceptionSlot))
            }

            body.append(.label(doneLabel))
            body.append(.returnUnit)
            body.append(.endBlock)
            return body.instructions
        }
        let ensureInitGeneratedDecls = ctx.drainGeneratedCallableDecls()
        declIDs.append(arena.appendDecl(.function(KIRFunction(
            symbol: ensureInitSymbol,
            name: ensureInitName,
            params: [],
            returnType: sema.types.unitType,
            body: ensureInitBody,
            isSuspend: false,
            isInline: false,
            sourceRange: classDecl.range
        ))))
        declIDs.append(contentsOf: ensureInitGeneratedDecls)
        ctx.registerEnumLazyInit(for: ownerSymbol, symbol: ensureInitSymbol, name: ensureInitName)

        func emitEnsureInit(_ body: inout KIRLoweringEmitContext) {
            let result = arena.appendTemporary(type: sema.types.unitType)
            body.append(.call(symbol: ensureInitSymbol, callee: ensureInitName, arguments: [], result: result, canThrow: true))
        }

        let entryCount = classDecl.enumEntries.count
        for property in storedProperties {
            appendEnumGetterHelper(
                property: property,
                ownerInfo: ownerInfo,
                classDecl: classDecl,
                shared: shared,
                declIDs: &declIDs,
                emitPrologue: emitEnsureInit
            ) { ordinal, body in
                if let propertySymbol = entryBodyGetterSymbols[ordinal][property.name] {
                    let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
                        ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
                    let getterName = sema.symbols.symbol(getterSymbol)?.name ?? interner.intern("get")
                    let enumType = sema.types.make(.classType(ClassType(
                        classSymbol: ownerSymbol, args: [], nullability: .nonNull
                    )))
                    let entryValue = emitConstant(.symbolRef(entrySymbols[ordinal]), type: enumType, arena: arena, into: &body)
                    let result = arena.appendTemporary(type: property.type)
                    body.append(.call(symbol: getterSymbol, callee: getterName, arguments: [entryValue], result: result, canThrow: true))
                    return result
                }
                guard let slotSymbol = slot(for: property.name, ordinal: ordinal) else { return nil }
                let value = arena.appendExpr(.symbolRef(slotSymbol), type: property.type)
                body.append(.loadGlobal(result: value, symbol: slotSymbol))
                return value
            }

            guard property.isMutable || bodyStoredPropertySymbols[property.name] != nil else { continue }
            let setterName = interner.intern(EnumPropertyHelperNames.setterPrefix + interner.resolve(property.name))
            guard !helperFunctionExists(name: setterName, ownerInfo: ownerInfo, sema: sema) else { continue }
            let setterSymbol = defineEnumHelperSymbol(
                name: setterName, ownerInfo: ownerInfo, declSite: classDecl.range, sema: sema
            )
            let receiverParamSymbol = defineEnumHelperParameter(
                named: "$receiver", helperSymbol: setterSymbol, declSite: classDecl.range, sema: sema, interner: interner
            )
            let valueParamSymbol = defineEnumHelperParameter(
                named: "$value", helperSymbol: setterSymbol, declSite: classDecl.range, sema: sema, interner: interner
            )
            let anyType = sema.types.anyType
            sema.symbols.setFunctionSignature(
                FunctionSignature(
                    parameterTypes: [anyType, property.type],
                    returnType: sema.types.unitType,
                    isSuspend: false,
                    canThrow: false,
                    valueParameterSymbols: [receiverParamSymbol, valueParamSymbol],
                    valueParameterHasDefaultValues: [false, false],
                    valueParameterIsVararg: [false, false]
                ),
                for: setterSymbol
            )
            let setterBody = ctx.withNewScope { () -> [KIRInstruction] in
                ctx.setCurrentFunctionSymbol(setterSymbol)
                ctx.beginCallableLoweringScope()
                let receiverRef = arena.appendExpr(.symbolRef(receiverParamSymbol), type: anyType)
                let valueRef = arena.appendExpr(.symbolRef(valueParamSymbol), type: property.type)
                var body: KIRLoweringEmitContext = [.beginBlock]
                body.append(.constValue(result: receiverRef, value: .symbolRef(receiverParamSymbol)))
                body.append(.constValue(result: valueRef, value: .symbolRef(valueParamSymbol)))
                emitEnsureInit(&body)
                emitEnumOrdinalSwitch(
                    receiver: receiverRef,
                    entryCount: entryCount,
                    sema: sema, arena: arena, interner: interner,
                    trapResultType: nil,
                    body: &body
                ) { ordinal, caseBody in
                    guard let slotSymbol = slot(for: property.name, ordinal: ordinal) else { return false }
                    emitEnumSlotStore(valueRef, to: slotSymbol, type: property.type, arena: arena, body: &caseBody)
                    caseBody.append(.returnUnit)
                    return true
                }
                body.append(.endBlock)
                return body.instructions
            }
            let generatedDecls = ctx.drainGeneratedCallableDecls()
            declIDs.append(arena.appendDecl(.function(KIRFunction(
                symbol: setterSymbol,
                name: setterName,
                params: [
                    KIRParameter(symbol: receiverParamSymbol, type: anyType),
                    KIRParameter(symbol: valueParamSymbol, type: property.type),
                ],
                returnType: sema.types.unitType,
                body: setterBody,
                isSuspend: false,
                isInline: false,
                sourceRange: nil
            ))))
            declIDs.append(contentsOf: generatedDecls)
        }
        return declIDs
    }

    private func emitEnumEntryConstructorInitialization(
        constructorSymbol: SymbolID,
        arguments: [CallArgument],
        providedArguments: [KIRExprID],
        binding: CallBinding,
        primaryConstructorSymbol: SymbolID?,
        classDecl: ClassDecl,
        ownerSymbol: SymbolID,
        classSlots: [InternedString: SymbolID],
        storedProperties: [EnumStoredProperty],
        shared: KIRLoweringSharedContext,
        body: inout KIRLoweringEmitContext
    ) {
        let sema = shared.sema
        let arena = shared.arena
        let interner = shared.interner
        guard let signature = sema.symbols.functionSignature(for: constructorSymbol) else { return }

        let isPrimary = constructorSymbol == primaryConstructorSymbol
        let constructorDeclSite = sema.symbols.symbol(constructorSymbol)?.declSite
        let secondaryConstructor = classDecl.secondaryConstructors.first {
            $0.range == constructorDeclSite
        }
        let parameters = isPrimary ? classDecl.primaryConstructorParams : secondaryConstructor?.valueParams ?? []
        let normalized = callSupportLowerer.normalizedCallArguments(
            providedArguments: providedArguments,
            callBinding: binding,
            chosenCallee: constructorSymbol,
            spreadFlags: arguments.map(\.isSpread),
            argumentLabels: arguments.map(\.label),
            sourceArgExprs: arguments.map(\.expr),
            ast: shared.ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &body.instructions
        )
        var argumentValues = normalized.arguments
        if argumentValues.count > signature.parameterTypes.count {
            argumentValues = Array(argumentValues.prefix(signature.parameterTypes.count))
        }
        while argumentValues.count < signature.parameterTypes.count {
            let index = argumentValues.count
            let type = constructorParameterStorageType(
                at: index, signature: signature, sema: sema, interner: interner
            )
            let value = defaultKIRStorageValueKind(for: type, sema: sema)
            let valueExpr = emitConstant(value, type: type, arena: arena, into: &body)
            argumentValues.append(valueExpr)
        }

        let savedParameterValues = signature.valueParameterSymbols.map { ($0, ctx.localValue(for: $0)) }
        defer {
            for (symbol, value) in savedParameterValues {
                if let value {
                    ctx.setLocalValue(value, for: symbol)
                } else {
                    ctx.clearLocalValue(for: symbol)
                }
            }
        }

        // Enum defaults are evaluated here rather than through the ordinary
        // constructor's fixed-width ABI mask. This also keeps defaults beyond
        // bit 63 and defaults that read earlier parameters intact.
        let isVararg = OverloadResolver.normalizeFlags(
            signature.valueParameterIsVararg,
            count: signature.parameterTypes.count
        )
        let hasDefault = signature.parameterTypes.indices.map { index in
            parameters.indices.contains(index) && parameters[index].defaultValue != nil
        }
        let defaultEvaluationOrder = LeanEnumEntryConstructorInitializationPlanner.authoritativeDefaultEvaluationOrder(
            parameterCount: signature.parameterTypes.count,
            suppliedParameterIndices: Array(binding.parameterMapping.values),
            isVararg: isVararg,
            hasDefault: hasDefault
        )
        let defaultedParameters = Set(defaultEvaluationOrder)
        for (index, value) in argumentValues.enumerated() where !defaultedParameters.contains(index) {
            guard signature.valueParameterSymbols.indices.contains(index) else { continue }
            ctx.setLocalValue(value, for: signature.valueParameterSymbols[index])
        }
        for index in defaultEvaluationOrder where parameters.indices.contains(index) {
            let value: KIRExprID
            if let defaultExpr = parameters[index].defaultValue {
                value = lowerExpr(defaultExpr, shared: shared, emit: &body)
            } else {
                let type = constructorParameterStorageType(
                    at: index, signature: signature, sema: sema, interner: interner
                )
                let defaultValue = defaultKIRStorageValueKind(for: type, sema: sema)
                value = arena.appendExpr(defaultValue, type: type)
                body.append(.constValue(result: value, value: defaultValue))
            }
            argumentValues[index] = value
            if signature.valueParameterSymbols.indices.contains(index) {
                ctx.setLocalValue(value, for: signature.valueParameterSymbols[index])
            }
        }

        if isPrimary {
            for (index, parameter) in parameters.enumerated() where parameter.isProperty {
                guard argumentValues.indices.contains(index),
                      let slotSymbol = classSlots[parameter.name],
                      let property = storedProperties.first(where: { $0.name == parameter.name })
                else { continue }
                emitEnumSlotStore(argumentValues[index], to: slotSymbol, type: property.type, arena: arena, body: &body)
            }
            // Class-delegation handles are stored while the constructor
            // parameters are still bound (a delegate expression like `by c`
            // may name one of them), matching the ordinary class order:
            // constructor properties, then delegation, then body initializers.
            emitClassDelegationInitializers(
                ownerSymbol: ownerSymbol,
                receiverID: ctx.activeImplicitReceiverExprID()!,
                superTypeEntries: classDecl.superTypeEntries,
                shared: shared,
                body: &body
            )
            emitClassBodyInitializers(classDecl: classDecl, shared: shared, body: &body)
            return
        }

        guard let secondaryConstructor else {
            emitClassBodyInitializers(classDecl: classDecl, shared: shared, body: &body)
            return
        }

        if let delegation = secondaryConstructor.delegationCall,
           delegation.kind == .this,
           let delegatedConstructor = sema.bindings.constructorDelegationTarget(for: constructorSymbol)
        {
            let delegatedArguments = delegation.args.map {
                lowerExpr($0.expr, shared: shared, emit: &body)
            }
            let delegatedBinding = sema.bindings.constructorDelegationCallBinding(for: constructorSymbol)
                ?? CallBinding(
                    chosenCallee: delegatedConstructor,
                    substitutedTypeArguments: [],
                    parameterMapping: [:]
                )
            emitEnumEntryConstructorInitialization(
                constructorSymbol: delegatedConstructor,
                arguments: delegation.args,
                providedArguments: delegatedArguments,
                binding: delegatedBinding,
                primaryConstructorSymbol: primaryConstructorSymbol,
                classDecl: classDecl,
                ownerSymbol: ownerSymbol,
                classSlots: classSlots,
                storedProperties: storedProperties,
                shared: shared,
                body: &body
            )
        } else {
            emitClassDelegationInitializers(
                ownerSymbol: ownerSymbol,
                receiverID: ctx.activeImplicitReceiverExprID()!,
                superTypeEntries: classDecl.superTypeEntries,
                shared: shared,
                body: &body
            )
            emitClassBodyInitializers(classDecl: classDecl, shared: shared, body: &body)
        }

        emitInitBlock(secondaryConstructor.body, shared: shared, body: &body)
    }

    func insertEnumLazyInitTriggers(arena: KIRArena, sema: SemaModule, interner: StringInterner) {
        let lazyInits = ctx.enumLazyInitByOwner
        var entryTriggerByOwner = lazyInits.mapValues {
            EnumLazyInitTrigger.entry(enumInit: $0.symbol, companionInit: nil, blockInit: nil)
        }
        var enumInitByCompanionInit: [SymbolID: SymbolID] = [:]
        var initializerNames: [SymbolID: InternedString] = [:]
        for initializer in lazyInits.values {
            initializerNames[initializer.symbol] = initializer.name
        }

        func companionInitializer(for object: SymbolID?) -> SymbolID? {
            guard let object else { return nil }
            if let local = ctx.objectLazyInit(for: object) {
                initializerNames[local.ensureInitSymbol] = local.ensureInitName
                return local.ensureInitSymbol
            }
            guard let imported = sema.symbols.objectLazyInitializerSymbol(for: object),
                  let symbol = sema.symbols.symbol(imported)
            else { return nil }
            initializerNames[imported] = symbol.name
            return imported
        }

        for owner in sema.symbols.allSymbols() where owner.kind == .enumClass {
            let companion = companionInitializer(
                for: sema.symbols.companionObjectSymbolIfKnown(for: owner.id)
            )
            let block = companionInitializer(
                for: sema.symbols.companionBlockObjectSymbol(for: owner.id, interner: interner)
            )
            guard companion != nil || block != nil else { continue }
            let enumInit = lazyInits[owner.id]?.symbol
            entryTriggerByOwner[owner.id] = .entry(enumInit: enumInit, companionInit: companion, blockInit: block)
            if let enumInit {
                for initializer in [companion, block].compactMap({ $0 }) {
                    enumInitByCompanionInit[initializer] = enumInit
                }
            }
        }

        guard !entryTriggerByOwner.isEmpty else { return }
        let enumInitializerSymbols = Set(lazyInits.values.map(\.symbol))
        var entryTriggerCache: [SymbolID: EnumLazyInitTrigger?] = [:]
        func trigger(forEntry symbol: SymbolID) -> EnumLazyInitTrigger? {
            if let cached = entryTriggerCache[symbol] { return cached }
            let trigger = sema.symbols.symbol(symbol)
                .flatMap { sema.symbols.enumOwnerSymbol(for: $0) }
                .flatMap { entryTriggerByOwner[$0] }
            entryTriggerCache.updateValue(trigger, forKey: symbol)
            return trigger
        }

        let unitType = sema.types.unitType
        let intType = sema.types.intType
        arena.transformFunctions { function in
            let triggers: [(index: Int, trigger: EnumLazyInitTrigger)] = function.body.enumerated().compactMap {
                index, instruction in
                switch instruction {
                case let .constValue(_, .symbolRef(symbol)), let .loadGlobal(_, symbol):
                    return trigger(forEntry: symbol).map { (index, $0) }
                case let .call(symbol?, _, _, _, _, _, _, _):
                    return enumInitByCompanionInit[symbol].map { (index, .companionCall(enumInit: $0)) }
                default:
                    return nil
                }
            }
            let insertions = requireLeanResult(LeanParser.enumLazyInitTriggerPlan(
                function: function.symbol,
                isEnumInitializer: enumInitializerSymbols.contains(function.symbol),
                triggers: triggers
            ))
            guard !insertions.isEmpty else { return function }
            var remainingInsertions = insertions.makeIterator()
            var next = remainingInsertions.next()
            var newBody: [KIRInstruction] = []
            var newLocations: [SourceRange?] = []
            var guardStack = FinallyGuardContextStack()
            newBody.reserveCapacity(function.body.count + insertions.count)
            newLocations.reserveCapacity(function.body.count + insertions.count)

            func appendInitializerCall(
                symbol: SymbolID,
                name: InternedString,
                result: KIRExprID,
                location: SourceRange?
            ) {
                func append(_ instruction: KIRInstruction) {
                    newBody.append(instruction)
                    newLocations.append(location)
                }

                let context = guardStack.context {
                    resolveGuardRegionThrowContext(body: function.body, beginIndex: $0)
                }
                append(.call(
                    symbol: symbol,
                    callee: name,
                    arguments: [],
                    result: result,
                    canThrow: true,
                    thrownResult: context?.exceptionSlot
                ))
                guard let context else { return }
                let unknownType = arena.appendExpr(.intLiteral(0), type: intType)
                append(.constValue(result: unknownType, value: .intLiteral(0)))
                append(.copy(from: unknownType, to: context.exceptionTypeSlot))
                append(.jumpIfNotNull(value: context.exceptionSlot, target: context.thrownTarget))
            }

            for (index, instruction) in function.body.enumerated() {
                let location = index < function.instructionLocations.count ? function.instructionLocations[index] : nil
                switch instruction {
                case .beginFinallyGuard:
                    guardStack.begin(at: index)
                case .endFinallyGuard:
                    guardStack.end()
                default:
                    break
                }
                while let insertion = next, insertion.index == index {
                    appendInitializerCall(
                        symbol: insertion.initializer,
                        name: requireLeanResult(initializerNames[insertion.initializer]),
                        result: arena.appendTemporary(type: unitType),
                        location: location
                    )
                    next = remainingInsertions.next()
                }
                newBody.append(instruction)
                newLocations.append(location)
            }
            precondition(next == nil, "Invalid instruction index in Lean enum lazy initializer plan")
            var updated = function
            updated.replaceBody(newBody, locations: newLocations)
            return updated
        }
    }
}
