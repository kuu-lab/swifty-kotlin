func kclassSupertypeDisplayNamesJoined(
    for symbolID: SymbolID,
    sema: SemaModule,
    interner: StringInterner
) -> String? {
    guard let symbol = sema.symbols.symbol(symbolID) else { return nil }
    let entries: [(display: String, isClass: Bool)] = sema.symbols.directSupertypes(for: symbolID).compactMap {
        guard let superSymbol = sema.symbols.symbol($0),
              let display = kclassSupertypeDisplayName(
                  child: symbolID,
                  superSymbol: superSymbol,
                  sema: sema,
                  interner: interner
              )
        else { return nil }
        return (display, superSymbol.kind == .class)
    }
    return LeanParser.kclassSupertypesJoined(
        kind: symbol.kind,
        qualifiedName: symbol.fqName.map { interner.resolve($0) }.joined(separator: "."),
        simpleName: interner.resolve(symbol.name),
        entries: entries
    )
}

private func kclassSupertypeDisplayName(
    child: SymbolID,
    superSymbol: SemanticSymbol,
    sema: SemaModule,
    interner: StringInterner
) -> String? {
    let superFQName = RuntimeTypeCheckToken.reflectionQualifiedName(
        of: superSymbol, sema: sema, interner: interner
    )
    guard !superFQName.isEmpty else { return nil }
    let args = sema.types.nominalSupertypeTypeArgs(for: child, supertype: superSymbol.id)
    guard !args.isEmpty else { return superFQName }
    let rendered = args.map { arg -> String in
        switch arg {
        case .star:
            return "*"
        case .invariant(let type), .out(let type), .in(let type):
            return sema.types.displayName(of: type, symbols: sema.symbols, interner: interner)
        }
    }
    return "\(superFQName)<\(rendered.joined(separator: ", "))>"
}

func emitKClassCompanionAndNestedRegistration(
    classSymbol: SymbolID,
    typeTokenExpr: KIRExprID,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) {
    guard let symbol = sema.symbols.symbol(classSymbol) else { return }
    let intType = sema.types.intType
    let stringType = sema.types.stringType

    func nestedTokenExpr(for nested: SymbolID) -> KIRExprID {
        let nestedType = sema.types.make(.classType(ClassType(
            classSymbol: nested, args: [], nullability: .nonNull
        )))
        let token = RuntimeTypeCheckToken.encode(type: nestedType, sema: sema, interner: interner)
        let expr = arena.appendExpr(.intLiteral(token), type: intType)
        instructions.append(.constValue(result: expr, value: .intLiteral(token)))
        return expr
    }

    func nestedNameExpr(for nested: SymbolID) -> KIRExprID {
        let nestedFQName = sema.symbols.symbol(nested)?.fqName
            .map { interner.resolve($0) }.joined(separator: ".") ?? ""
        let interned = interner.intern(nestedFQName)
        let expr = arena.appendExpr(.stringLiteral(interned), type: stringType)
        instructions.append(.constValue(result: expr, value: .stringLiteral(interned)))
        return expr
    }

    func emitRegistration(_ callee: String, nested: SymbolID) {
        let tokenExpr = nestedTokenExpr(for: nested)
        let nameExpr = nestedNameExpr(for: nested)
        instructions.append(.call(
            callee: interner.intern(callee),
            arguments: [typeTokenExpr, tokenExpr, nameExpr],
            result: arena.appendTemporary(type: intType),
            canThrow: false
        ))
    }

    if let companion = sema.symbols.companionObjectSymbol(for: classSymbol) {
        emitRegistration("__kk_kclass_register_companion", nested: companion)
    }

    for child in sema.symbols.declaredChildren(of: symbol.id) {
        guard let childSym = sema.symbols.symbol(child),
              !childSym.flags.contains(.synthetic)
        else { continue }
        switch childSym.kind {
        case .class, .interface, .object, .enumClass, .annotationClass:
            emitRegistration("__kk_kclass_register_nested_class", nested: child)
        default:
            break
        }
    }
}
