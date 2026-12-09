enum StdlibDelegateKind: UInt8 {
    case custom = 0
    case lazy = 1
    case observable = 2
    case vetoable = 3
    case notNull = 4

    private enum Shape: UInt8 {
        case other = 0
        case bareName = 1
        case bareCall = 2
        case memberCall = 3
        case callOfMember = 4
    }

    static func detect(
        delegateExpr: ExprID?,
        ast: ASTModule,
        interner: StringInterner
    ) -> StdlibDelegateKind {
        guard let delegateExpr, let expr = ast.arena.expr(delegateExpr) else { return .custom }

        let (shape, name) = factorySyntax(expr, in: ast.arena)
        let input = StdlibDelegateFactoryInput(
            shape: shape.rawValue,
            name: UInt32(bitPattern: name.rawValue),
            lazyName: UInt32(bitPattern: interner.intern("lazy").rawValue),
            observableName: UInt32(bitPattern: interner.intern("observable").rawValue),
            vetoableName: UInt32(bitPattern: interner.intern("vetoable").rawValue),
            notNullName: UInt32(bitPattern: interner.intern("notNull").rawValue)
        )
        let result = LeanParser.bindings?.scalars.stdlibDelegateFactory.call(input)
        return requireLeanResult(result.flatMap { StdlibDelegateKind(rawValue: $0.kind) })
    }

    private static func factorySyntax(_ expr: Expr, in arena: ASTArena) -> (Shape, InternedString) {
        switch expr {
        case let .nameRef(name, _):
            return (.bareName, name)
        case let .call(callee, _, _, _):
            switch arena.expr(callee) {
            case let .nameRef(name, _):
                return (.bareCall, name)
            case let .memberCall(_, name, _, _, _):
                return (.callOfMember, name)
            default:
                return (.other, .invalid)
            }
        case let .memberCall(_, name, _, _, _):
            return (.memberCall, name)
        default:
            return (.other, .invalid)
        }
    }
}
