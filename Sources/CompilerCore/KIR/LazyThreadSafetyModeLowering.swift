enum LazyThreadSafetyModeLowering {
    static func lockExpression(
        from delegateExpression: ExprID?,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> ExprID? {
        guard let delegateExpression,
              case let .call(_, _, arguments, _) = ast.arena.expr(delegateExpression)
        else {
            return nil
        }
        let modeFlags: [UInt8] = arguments.map { argument in
            guard let type = sema.bindings.exprTypes[argument.expr] else {
                return 0
            }
            return isModeType(type, sema: sema, interner: interner) ? 1 : 0
        }
        let plan = requireLeanResult(LeanParser.runScan(LazyDelegateArgumentsInput(modeFlags: modeFlags)))
        guard plan.lockSlot != 0 else { return nil }
        return arguments[Int(plan.lockSlot - 1)].expr
    }

    static func isModeType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard case let .classType(classType) = sema.types.kind(of: type),
              let modeType = sema.symbols.symbol(classType.classSymbol)
        else {
            return false
        }
        return modeType.fqName == [interner.intern("kotlin"), interner.intern("LazyThreadSafetyMode")]
    }
}
