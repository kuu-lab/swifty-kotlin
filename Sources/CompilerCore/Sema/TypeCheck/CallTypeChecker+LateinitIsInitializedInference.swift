extension CallTypeChecker {
    func tryInferLateinitIsInitializedCall(
        _ id: ExprID,
        receiverID: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        let ast = ctx.ast
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)

        guard args.isEmpty,
              calleeName == knownNames.isInitialized
        else {
            return nil
        }

        let literal: Bool
        if case .callableRef = ast.arena.expr(receiverID) {
            literal = true
        } else {
            literal = false
        }

        _ = driver.inferExpr(receiverID, ctx: ctx, locals: &locals)
        var propertyInfo: SemanticSymbol?
        let decision = LeanParser.lateinitIsInitializedDecision(
            literal: literal, file: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol,
            symbolCount: sema.symbols.count
        ) { query, rawID in
            switch query {
            case .valueIsKProperty0:
                guard let receiverType = sema.bindings.exprType(for: receiverID) else { return 0 }
                return isKProperty0Receiver(receiverType, sema: sema, interner: interner) ? 1 : 0
            case .isUnbound:
                return sema.bindings.isUnboundCallableRef(receiverID) ? 1 : 0
            case .propertyFlags:
                guard let symbol = sema.bindings.identifierSymbol(for: receiverID),
                      let info = sema.symbols.symbol(symbol)
                else {
                    return 0
                }
                propertyInfo = info
                let propertyBit: UInt64 = info.kind == .property ? 1 : 0
                let lateinitBit: UInt64 = info.flags.contains(.lateinitProperty) ? 2 : 0
                return propertyBit | lateinitBit
            case .owner:
                guard let propertyInfo else { return LeanParser.absentLateinitID }
                guard let owner = sema.symbols.parentSymbol(for: propertyInfo.id) else {
                    return sema.symbols.sourceFileID(for: propertyInfo.id) == nil
                        ? LeanParser.absentLateinitID : LeanParser.lateinitPackageOwner
                }
                guard let kind = sema.symbols.symbol(owner)?.kind else { return LeanParser.absentLateinitID }
                return kind == .package ? LeanParser.lateinitPackageOwner : LeanParser.lateinitID(owner.rawValue)
            case .declaringFile:
                guard let propertyInfo else { return LeanParser.absentLateinitID }
                let file = propertyInfo.declSite?.start.file ?? sema.symbols.sourceFileID(for: propertyInfo.id)
                return LeanParser.lateinitID(file?.rawValue)
            case .parent:
                let symbol = SymbolID(rawValue: Int32(bitPattern: UInt32(rawID)))
                return LeanParser.lateinitID(sema.symbols.parentSymbol(for: symbol)?.rawValue)
            }
        }

        let message: String
        switch decision {
        case .deferToMemberLookup:
            return nil
        case .requiresPropertyLiteral:
            message = "'isInitialized' is only available on property literals."
        case .requiresLateinitProperty:
            message = "'isInitialized' is only available on lateinit property references."
        case .inaccessibleBackingField:
            let name = interner.resolve(requireLeanResult(propertyInfo).name)
            message = "backing field of '\(name)' is not accessible at this point."
        case .accept:
            let boolType = sema.types.make(.primitive(.boolean, .nonNull))
            if let isInitializedProperty = ctx.cachedScopeLookup(calleeName).first(where: { candidate in
                guard let symbol = ctx.cachedSymbol(candidate),
                      symbol.kind == .property
                else {
                    return false
                }
                return sema.symbols.extensionPropertyReceiverType(for: candidate) != nil
            }) {
                sema.bindings.bindIdentifier(id, symbol: isInitializedProperty)
            }
            sema.bindings.bindExprType(id, type: boolType)
            return boolType
        }

        sema.diagnostics.error("KSWIFTK-SEMA-LATEINIT", message, range: range)
        return driver.helpers.bindAndReturnErrorType(id, sema: sema)
    }

    private func isKProperty0Receiver(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        let reflectPackage = [interner.intern("kotlin"), interner.intern("reflect")]
        let kProperty0Name = interner.intern("KProperty0")
        guard let kProperty0Symbol = sema.symbols.lookup(
            fqName: reflectPackage + [kProperty0Name]
        ) else {
            return false
        }
        let kProperty0StarType = sema.types.make(.classType(ClassType(
            classSymbol: kProperty0Symbol,
            args: [.star],
            nullability: .nonNull
        )))
        return sema.types.isSubtype(
            sema.types.makeNonNullable(receiverType),
            kProperty0StarType
        )
    }
}
