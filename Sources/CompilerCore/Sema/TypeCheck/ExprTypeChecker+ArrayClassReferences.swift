extension ExprTypeChecker {
    func inferExplicitArrayClassRef(
        _ id: ExprID,
        receiverTypeRef: TypeRefID,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> TypeID {
        let sema = ctx.sema
        let target = driver.helpers.resolveTypeRef(
            receiverTypeRef, ast: ctx.ast, sema: sema, interner: ctx.interner,
            scope: ctx.scope, diagnostics: ctx.sema.diagnostics,
            inferenceContext: ctx, usageRange: range
        )
        if target == sema.types.errorType {
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }
        guard LeanParser.isArrayClassLiteral(arrayClassLiteralWords(target, ctx: ctx)) else {
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0022",
                "Only concrete Array types may have type arguments on the left-hand side of '::class'.",
                range: range
            )
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }
        sema.bindings.bindClassRefTargetType(id, type: target)
        let result = sema.types.makeKClassType(argument: target)
        sema.bindings.bindExprType(id, type: result)
        return result
    }

    private enum ClassLiteralWord: UInt64 {
        case array = 0
        case otherClass = 1
        case typeParameter = 2
        case builtin = 3
        case star = 4
        case unsupported = 5
    }

    private func arrayClassLiteralWords(_ target: TypeID, ctx: TypeInferenceContext) -> [UInt64] {
        let sema = ctx.sema
        let arraySymbol: SymbolID?
        if case let .classType(owner) = sema.types.kind(of: target),
           sema.symbols.symbol(owner.classSymbol)?.fqName == [ctx.interner.intern("kotlin"), ctx.interner.intern("Array")]
        {
            arraySymbol = owner.classSymbol
        } else {
            arraySymbol = nil
        }

        var words: [UInt64] = [sema.types.nullability(of: target) == .nonNull ? 1 : 0]
        var current = target
        while true {
            switch sema.types.kind(of: current) {
            case let .classType(owner):
                let kind: ClassLiteralWord = owner.classSymbol == arraySymbol ? .array : .otherClass
                words.append(kind.rawValue)
                words.append(UInt64(owner.args.count))
                guard kind == .array, let argument = owner.args.first else { return words }
                switch argument {
                case .star:
                    words.append(ClassLiteralWord.star.rawValue)
                    return words
                case let .invariant(inner), let .out(inner), let .in(inner):
                    current = inner
                }
            case let .typeParam(parameter):
                let reified = sema.symbols.symbol(parameter.symbol)?.flags.contains(.reifiedTypeParameter) == true
                words.append(ClassLiteralWord.typeParameter.rawValue)
                words.append(reified ? 1 : 0)
                return words
            case .primitive, .stringStruct, .any, .unit:
                words.append(ClassLiteralWord.builtin.rawValue)
                return words
            default:
                words.append(ClassLiteralWord.unsupported.rawValue)
                return words
            }
        }
    }
}
