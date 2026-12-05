
extension DataFlowSemaPhase {
    func validateConstPropertyDeclaration(
        _ propertyDecl: PropertyDecl,
        propertySymbol: SymbolID,
        resolvedType: TypeID,
        ast: ASTModule,
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine,
        interner: StringInterner
    ) {
        guard propertyDecl.modifiers.contains(.const) else {
            return
        }

        let plan = LeanParser.constPropertyHeader(
            isVar: propertyDecl.isVar,
            hasGetter: propertyDecl.getter != nil,
            hasInitializer: propertyDecl.initializer != nil,
            annotatedType: propertyDecl.type.map { _ in types.kind(of: resolvedType) }
        )
        if plan.mutableProperty != 0 {
            diagnostics.error(
                "KSWIFTK-SEMA-0080",
                "'const' modifier is not applicable to 'var'.",
                range: propertyDecl.range
            )
        }
        if plan.customGetter != 0, let getter = propertyDecl.getter {
            diagnostics.error(
                "KSWIFTK-SEMA-0081",
                "const 'val' cannot have a getter.",
                range: getter.range
            )
        }
        if plan.missingInitializer != 0 {
            diagnostics.error(
                "KSWIFTK-SEMA-0081",
                "'const val' must have an initializer.",
                range: propertyDecl.range
            )
        }
        if plan.invalidType != 0 {
            diagnostics.error(
                "KSWIFTK-SEMA-0082",
                "'const val' type must be a primitive type or String.",
                range: propertyDecl.range
            )
        }
        // References are evaluated after type checking has bound all
        // initializers to their symbols.
        if let initExpr = propertyDecl.initializer {
            let constCollector = ConstantCollector()
            if let constKind = constCollector.literalConstantExpr(initExpr, ast: ast, interner: interner) {
                symbols.setConstValueExprKind(
                    constCollector.convertConstant(constKind, to: resolvedType, types: types),
                    for: propertySymbol
                )
            }
        }
    }
}
