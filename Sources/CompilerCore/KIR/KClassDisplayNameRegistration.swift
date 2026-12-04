private func kclassDisplayName(
    for symbolID: SymbolID, sema: SemaModule, interner: StringInterner
) -> String {
    guard let symbol = sema.symbols.symbol(symbolID) else { return "" }
    // KUU-3811: the FunctionN interfaces nest under the `kotlin.Function`
    // namespace only for internal identity; their display name is the flat
    // `kotlin.FunctionN`. The parent walk below would otherwise render them
    // nested as `kotlin.Function$FunctionN`.
    if let shape = sema.types.nominalFunctionInterfaceShape(of: symbolID),
       !shape.isSuspend {
        return "kotlin.Function\(shape.arity)"
    }
    let parentID = sema.symbols.parentSymbol(for: symbolID)
        ?? sema.symbols.lookup(fqName: Array(symbol.fqName.dropLast()))
    if let parentID, let parent = sema.symbols.symbol(parentID) {
        switch parent.kind {
        case .class, .interface, .object, .enumClass, .annotationClass:
            return kclassDisplayName(for: parentID, sema: sema, interner: interner)
                + "$" + interner.resolve(symbol.name)
        default:
            break
        }
    }
    return symbol.fqName.map { interner.resolve($0) }.joined(separator: ".")
}

private func localKClassCastName(
    for symbolID: SymbolID,
    symbol: SemanticSymbol,
    sema: SemaModule,
    interner: StringInterner
) -> String? {
    let isAnonymousObject = sema.symbols.isObjectLiteralSynthetic(symbolID)
    guard isAnonymousObject || sema.symbols.isLocalDeclSynthetic(symbolID),
          let declarationRange = symbol.declSite
    else {
        return nil
    }

    guard let owner = LeanParser.localKClassCastOwner(
        for: symbol, range: declarationRange, anonymous: isAnonymousObject, symbols: sema.symbols
    ), let enclosingCallable = sema.symbols.symbol(owner.id) else {
        return nil
    }

    return LeanParser.renderLocalKClassCastName(
        owner: enclosingCallable.fqName.map { interner.resolve($0) },
        name: interner.resolve(symbol.name),
        ordinal: owner.ordinal
    )
}

func emitKClassCastNameRegistration(
    symbol: SymbolID,
    typeTokenExpr: KIRExprID,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) {
    guard let classInfo = sema.symbols.symbol(symbol),
          let castName = localKClassCastName(
              for: symbol, symbol: classInfo, sema: sema, interner: interner
          )
    else {
        return
    }
    let name = interner.intern(castName)
    let nameExpr = arena.appendExpr(.stringLiteral(name), type: sema.types.intType)
    instructions.append(.constValue(result: nameExpr, value: .stringLiteral(name)))
    instructions.append(.call(
        callee: interner.intern("__kk_kclass_register_cast_name"),
        arguments: [typeTokenExpr, nameExpr],
        result: arena.appendTemporary(type: sema.types.intType),
        canThrow: false
    ))
}

func emitKClassDisplayNameRegistration(
    symbol: SymbolID,
    typeTokenExpr: KIRExprID,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout [KIRInstruction]
) {
    let name = interner.intern(kclassDisplayName(for: symbol, sema: sema, interner: interner))
    let nameExpr = arena.appendExpr(.stringLiteral(name), type: sema.types.intType)
    instructions.append(.constValue(result: nameExpr, value: .stringLiteral(name)))
    instructions.append(.call(
        callee: interner.intern("__kk_kclass_register_display_name"),
        arguments: [typeTokenExpr, nameExpr],
        result: arena.appendTemporary(type: sema.types.intType),
        canThrow: false
    ))
}
