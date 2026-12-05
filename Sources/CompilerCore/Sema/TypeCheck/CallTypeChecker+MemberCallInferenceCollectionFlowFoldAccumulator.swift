extension CallTypeChecker.MemberCallCollectionFlowContext {
    private enum FoldTypeKind: UInt8 {
        case other = 0
        case nominal = 1
        case nothing = 2
    }

    func inferFoldAccumulatorType(initialType: TypeID, locals: inout LocalBindings) -> TypeID {
        guard let expectedType else {
            return initialType
        }
        let accumulatorType = sema.types.makeNonNullable(expectedType)
        var kinds: [UInt8] = []
        appendFoldTypeKinds(initialType, to: &kinds)
        let expectedStart = kinds.count
        appendFoldTypeKinds(accumulatorType, to: &kinds)
        guard let plan = LeanParser.runScan(FoldAccumulatorInput(
            kinds: kinds,
            expectedStart: UInt64(expectedStart),
            expectedHasTypeParameter: sema.types.typeContainsAnyTypeParam(accumulatorType)
        )) else {
            preconditionFailure("Lean fold accumulator planning is unavailable")
        }
        guard plan.retryWithExpected else {
            return initialType
        }
        let checkpoint = sema.diagnostics.checkpoint()
        let contextualInitialType = driver.inferExpr(
            args[0].expr,
            ctx: ctx,
            locals: &locals,
            expectedType: accumulatorType
        )
        let hasError = sema.diagnostics.diagnostics.dropFirst(checkpoint).contains { $0.severity == .error }
        let isSubtype = !hasError && sema.types.isSubtype(contextualInitialType, accumulatorType)
        let outcome = FoldContextualInitialInput(hasError: hasError, isSubtype: isSubtype)
        guard let result = LeanParser.runWordBatch([outcome])?.first else {
            preconditionFailure("Lean contextual fold inference planning is unavailable")
        }
        if result.acceptContextual {
            if let argumentRange = ast.arena.exprRange(args[0].expr) {
                for diagnostic in sema.diagnostics.removeErrorDiagnostics(containedIn: argumentRange)
                where diagnostic.code != "KSWIFTK-SEMA-INFER" || diagnostic.primaryRange != argumentRange {
                    sema.diagnostics.emit(diagnostic)
                }
            }
            return accumulatorType
        }
        sema.diagnostics.rollback(to: checkpoint)
        _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals)
        return initialType
    }

    private func appendFoldTypeKinds(_ type: TypeID, to kinds: inout [UInt8]) {
        // The bridge receives the root first, followed by the types reachable through class arguments.
        switch sema.types.kind(of: type) {
        case let .classType(classType):
            kinds.append(FoldTypeKind.nominal.rawValue)
            for argument in classType.args {
                switch argument {
                case let .invariant(inner), let .out(inner), let .in(inner):
                    appendFoldTypeKinds(inner, to: &kinds)
                case .star:
                    break
                }
            }
        case .nothing:
            kinds.append(FoldTypeKind.nothing.rawValue)
        default:
            kinds.append(FoldTypeKind.other.rawValue)
        }
    }
}
