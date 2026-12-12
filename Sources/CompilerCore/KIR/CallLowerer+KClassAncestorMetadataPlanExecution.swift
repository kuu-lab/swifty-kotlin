extension CallLowerer {
    private struct KClassActivation {
        let symbol: SymbolID
        let type: TypeID
        let tokenExpr: KIRExprID
    }

    /// Executes Lean's activation script. The script boundary is deliberately
    /// activation-shaped rather than a flat list of classes: superclass
    /// metadata, sealed-subclass registration, annotations, and Java metadata
    /// keep the same relative side-effect order as the former recursive
    /// lowering.
    func executeLeanKClassAncestorRegistrationPlan(
        _ actions: [LeanKClassAncestorRegistrationPlanner.Action],
        rootSymbol: SymbolID,
        rootType: TypeID?,
        rootTokenExpr: KIRExprID?,
        visitedClassSymbols: inout Set<SymbolID>,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        let intType = sema.types.make(.primitive(.int, .nonNull))
        var activations: [KClassActivation] = []
        var pendingToken: (symbol: SymbolID, type: TypeID, expr: KIRExprID)?
        var lastExited: KClassActivation?

        for action in actions {
            switch action {
            case let .token(symbol):
                let type = sema.types.make(.classType(ClassType(
                    classSymbol: symbol, args: [], nullability: .nonNull
                )))
                let token = RuntimeTypeCheckToken.encode(type: type, sema: sema, interner: interner)
                let tokenExpr = arena.appendExpr(.intLiteral(token), type: intType)
                instructions.append(.constValue(result: tokenExpr, value: .intLiteral(token)))
                pendingToken = (symbol, type, tokenExpr)
            case let .enter(symbol):
                let activation: KClassActivation
                if let pending = pendingToken {
                    precondition(pending.symbol == symbol, "Lean KClass token activation mismatch")
                    activation = KClassActivation(symbol: symbol, type: pending.type, tokenExpr: pending.expr)
                    pendingToken = nil
                } else {
                    precondition(activations.isEmpty && symbol == rootSymbol, "Lean KClass root activation mismatch")
                    guard let rootType, let rootTokenExpr else {
                        preconditionFailure("Lean KClass root activation requires a token")
                    }
                    activation = KClassActivation(symbol: symbol, type: rootType, tokenExpr: rootTokenExpr)
                }
                activations.append(activation)
            case .exit:
                precondition(pendingToken == nil, "Lean KClass token without activation")
                lastExited = activations.popLast()
                precondition(lastExited != nil, "Lean KClass activation underflow")
            case let .preMetadata(symbol):
                guard let activation = activations.last, activation.symbol == symbol,
                      let semanticSymbol = sema.symbols.symbol(symbol),
                      visitedClassSymbols.insert(symbol).inserted
                else {
                    preconditionFailure("Invalid Lean KClass metadata activation")
                }
                emitKClassMetadataCall(
                    for: semanticSymbol, classLiteralType: activation.type, typeTokenExpr: activation.tokenExpr,
                    sema: sema, arena: arena, interner: interner, instructions: &instructions
                )
                emitClassTypeParameterMetadataRegistration(
                    for: symbol, typeTokenExpr: activation.tokenExpr,
                    sema: sema, arena: arena, interner: interner, instructions: &instructions
                )
                emitClassEnclosingMetadataRegistration(
                    for: symbol, typeTokenExpr: activation.tokenExpr,
                    sema: sema, arena: arena, interner: interner, instructions: &instructions
                )
                emitKClassDisplayNameRegistration(
                    symbol: symbol, typeTokenExpr: activation.tokenExpr,
                    sema: sema, arena: arena, interner: interner, instructions: &instructions
                )
                emitKClassCastNameRegistration(
                    symbol: symbol, typeTokenExpr: activation.tokenExpr,
                    sema: sema, arena: arena, interner: interner, instructions: &instructions
                )
                emitKClassCompanionAndNestedRegistration(
                    classSymbol: symbol, typeTokenExpr: activation.tokenExpr,
                    sema: sema, arena: arena, interner: interner, instructions: &instructions
                )
            case let .sealedEdge(parent, child):
                guard let parentActivation = activations.last, parentActivation.symbol == parent,
                      let childActivation = lastExited, childActivation.symbol == child
                else {
                    preconditionFailure("Invalid Lean KClass sealed-edge activation")
                }
                let name = interner.intern(RuntimeTypeCheckToken.simpleName(
                    of: childActivation.type, sema: sema, interner: interner
                ) ?? "")
                let nameExpr = arena.appendExpr(.stringLiteral(name), type: sema.types.stringType)
                instructions.append(.constValue(result: nameExpr, value: .stringLiteral(name)))
                instructions.append(.call(
                    callee: interner.intern("__kk_kclass_register_sealed_subclass"),
                    arguments: [parentActivation.tokenExpr, childActivation.tokenExpr, nameExpr],
                    result: arena.appendTemporary(type: intType), canThrow: false
                ))
            case let .postMetadata(symbol):
                guard let activation = activations.last, activation.symbol == symbol else {
                    preconditionFailure("Invalid Lean KClass metadata completion")
                }
                emitKClassAnnotationRegistration(
                    objectSymbol: symbol,
                    typeTokenExpr: activation.tokenExpr,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                emitJavaClassDeclaredMethodsRegistration(
                    for: symbol,
                    typeTokenExpr: activation.tokenExpr,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
                emitJavaClassDeclaredFieldsRegistration(
                    for: symbol,
                    typeTokenExpr: activation.tokenExpr,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    instructions: &instructions
                )
            }
        }
        precondition(pendingToken == nil && activations.isEmpty, "Unbalanced Lean KClass activation plan")
    }
}
