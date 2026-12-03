extension CallLowerer {
    func lowerTypeOfCallExpr(
        _ exprID: ExprID,
        calleeExpr: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard sema.bindings.stdlibSpecialCallKind(for: exprID) == .typeOf else {
            return nil
        }

        let knownNames = KnownCompilerNames(interner: interner)
        guard let callee = ast.arena.expr(calleeExpr) else {
            return nil
        }
        switch callee {
        case let .nameRef(name, _):
            guard name == knownNames.typeOf else { return nil }
        case let .memberCall(_, member, _, _, _):
            guard member == knownNames.typeOf else { return nil }
        default:
            return nil
        }

        let callBinding = sema.bindings.callBindings[exprID]
        let typeArg: TypeID
        if let binding = callBinding,
           !binding.substitutedTypeArguments.isEmpty
        {
            typeArg = binding.substitutedTypeArguments[0]
        } else {
            typeArg = sema.types.anyType
        }

        let resultType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
        let lowered = driver.lowerKTypeExpr(
            for: typeArg,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        let result = arena.appendTemporary(type: resultType)
        instructions.append(.copy(from: lowered, to: result))
        return result
    }

    func emitKClassMetadataRegistration(
        objectSymbol: SymbolID,
        typeID: Int64,
        includeEnclosing: Bool = false,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        guard let symbol = sema.symbols.symbol(objectSymbol) else { return }

        let intType = sema.types.intType

        let typeToken = RuntimeTypeCheckToken.encode(
            base: RuntimeTypeCheckToken.nominalBase,
            nullable: false,
            payload: typeID
        )
        let typeTokenExpr = arena.appendExpr(.intLiteral(typeToken), type: intType)
        instructions.append(.constValue(result: typeTokenExpr, value: .intLiteral(typeToken)))

        emitKClassMetadataCall(
            for: symbol, typeTokenExpr: typeTokenExpr,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
        if includeEnclosing {
            emitClassEnclosingMetadataRegistration(
                for: objectSymbol, typeTokenExpr: typeTokenExpr,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
        }
        emitKClassDisplayNameRegistration(
            symbol: objectSymbol, typeTokenExpr: typeTokenExpr,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
        emitKClassCastNameRegistration(
            symbol: objectSymbol, typeTokenExpr: typeTokenExpr,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
        emitKClassCompanionAndNestedRegistration(
            classSymbol: objectSymbol, typeTokenExpr: typeTokenExpr,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )

        emitKClassAnnotationRegistration(
            objectSymbol: objectSymbol,
            typeTokenExpr: typeTokenExpr,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )

        // KUU-1448: construction also makes this class reachable through
        // `KType.classifier`/`__kk_kclass_of` handles, so its ancestors need
        // metadata too. Seeded with `objectSymbol` so a sealed ancestor's
        // subclass walk cannot re-emit this registration.
        var visitedClassSymbols: Set<SymbolID> = [objectSymbol]
        emitTransitiveSupertypeKClassMetadataRegistrations(
            for: objectSymbol,
            visitedClassSymbols: &visitedClassSymbols,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }

    func emitKClassMetadataCall(
        for symbol: SemanticSymbol,
        classLiteralType: TypeID? = nil,
        typeTokenExpr: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        func constant(_ value: KIRExprKind) -> KIRExprID {
            let result = arena.appendExpr(value, type: sema.types.intType)
            instructions.append(.constValue(result: result, value: value))
            return result
        }

        let classSymbol = symbol.id
        let fqName = classLiteralType.flatMap { RuntimeTypeCheckToken.qualifiedName(of: $0, sema: sema, interner: interner) }
            ?? RuntimeTypeCheckToken.reflectionQualifiedName(of: symbol, sema: sema, interner: interner)
        let fqNameExpr = constant(.stringLiteral(interner.intern(fqName)))
        let simpleName = classLiteralType.flatMap { RuntimeTypeCheckToken.simpleName(of: $0, sema: sema, interner: interner) }
            ?? interner.resolve(symbol.name)
        let simpleNameExpr = constant(.stringLiteral(interner.intern(simpleName)))
        let supertypeNames = kclassSupertypeDisplayNamesJoined(for: classSymbol, sema: sema, interner: interner)
        let supertypeNameExpr = constant(supertypeNames.map { .stringLiteral(interner.intern($0)) } ?? .intLiteral(0))

        var flags: Int64 = 0
        if symbol.flags.contains(.dataType) { flags |= 1 << 0 }
        if symbol.flags.contains(.sealedType) { flags |= 1 << 1 }
        if symbol.flags.contains(.valueType) { flags |= 1 << 2 }
        if symbol.kind == .interface { flags |= 1 << 3 }
        if symbol.kind == .object { flags |= 1 << 4 }
        if symbol.kind == .enumClass { flags |= 1 << 5 }
        if symbol.kind == .annotationClass { flags |= 1 << 6 }
        let isSealed = symbol.flags.contains(.sealedType)
        let isAbstract = !isSealed && (symbol.kind == .interface || symbol.kind == .annotationClass || symbol.flags.contains(.abstractType))
        if isAbstract { flags |= 1 << 7 }
        if !isSealed && !isAbstract && !symbol.flags.contains(.openType) { flags |= 1 << 8 }
        if !isSealed && !isAbstract && symbol.flags.contains(.openType) { flags |= 1 << 9 }
        if symbol.flags.contains(.innerClass) { flags |= 1 << 10 }
        if symbol.flags.contains(.funInterface) { flags |= 1 << 12 }
        if symbol.kind == .object {
            let parentFQName = Array(symbol.fqName.dropLast())
            if let parentSymbol = sema.symbols.lookup(fqName: parentFQName),
               sema.symbols.companionObjectSymbol(for: parentSymbol) == classSymbol {
                flags |= 1 << 11
            }
        }
        let ownerKind = sema.symbols.parentSymbol(for: classSymbol)
            .flatMap { sema.symbols.symbol($0)?.kind }
        let isLocalOrAnonymous = sema.symbols.isLocalDeclSynthetic(classSymbol)
            || sema.symbols.isObjectLiteralSynthetic(classSymbol)
        if isLocalOrAnonymous
            || ownerKind.map({ [.function, .property, .local].contains($0) }) == true {
            flags |= 1 << 13
        }
        if symbol.flags.contains(.synthetic),
           sema.symbols.isObjectLiteralSynthetic(classSymbol) {
            flags |= 1 << 14
        }
        let flagsExpr = constant(.intLiteral(flags))
        let layout = sema.symbols.nominalLayout(for: classSymbol)
        let fieldCountExpr = constant(.intLiteral(layout.map { Int64($0.instanceFieldCount) } ?? -1))
        let memberCountExpr = constant(.intLiteral(layout.map { Int64($0.instanceFieldCount + $0.vtableSize) } ?? -1))
        let constructorCount = sema.symbols.declaredChildren(of: classSymbol).filter {
            sema.symbols.symbol($0)?.kind == .constructor
        }.count
        let constructorCountExpr = constant(.intLiteral(Int64(constructorCount)))

        instructions.append(.call(
            callee: interner.intern("__kk_kclass_register_metadata"),
            arguments: [typeTokenExpr, fqNameExpr, simpleNameExpr, supertypeNameExpr, flagsExpr, fieldCountExpr, memberCountExpr, constructorCountExpr],
            result: arena.appendTemporary(type: sema.types.intType),
            canThrow: false
        ))
    }
}
