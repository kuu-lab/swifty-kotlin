import Foundation

extension JVMFunctionBuilder {
    func resultCompanionCall(_ symbolID: SymbolID, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        let symbol = program.sema.symbols.symbol(symbolID)
        let ownerName = program.sema.symbols.parentSymbol(for: symbolID).flatMap {
            try? program.className($0)
        } ?? ""
        let calleeName = symbol.map { context.interner.resolve($0.name) } ?? ""
        let isUserDeclaration = symbol?.declSite.map {
            context.sourceManager.origin(of: $0.start.file) == .user
        } ?? false
        let decision = requireLeanResult(LeanJVMResultCompanionCall.decision(
            ownerName: ownerName,
            calleeName: calleeName,
            isResolved: symbol != nil,
            isUserDeclaration: isUserDeclaration,
            argumentCount: args.count,
            stdlibOnly: context.options.stdlibOnly
        ))
        guard decision.lowering != .passThrough,
              args.count == Int(decision.argumentEvaluationCount),
              let argumentExpr = args.first?.expr
        else { return nil }

        let argument = try requireValue(argumentExpr)
        let carrier: JVMValueType = .reference("java/lang/Object", nullable: true)
        let resultType = try program.expressionType(id)
        switch decision.lowering {
        case .successCarrier:
            return JVMIntrinsicResult(value: try convert(argument, to: resultType))
        case .successBoxed:
            let value = try convert(argument, to: carrier)
            return JVMIntrinsicResult(value: try jdkCall(
                "kotlin/Result",
                "box-impl",
                [carrier],
                resultType,
                arguments: [value]
            ))
        case .failureCarrier:
            let throwable: JVMValueType = .reference("java/lang/Throwable", nullable: false)
            return JVMIntrinsicResult(value: try jdkCall(
                "kotlin/ResultKt",
                "createFailure",
                [throwable],
                carrier,
                arguments: [argument],
                resolved: resultType
            ))
        case .failureBoxed:
            let throwable: JVMValueType = .reference("java/lang/Throwable", nullable: false)
            let failure = try jdkCall(
                "kotlin/ResultKt",
                "createFailure",
                [throwable],
                carrier,
                arguments: [argument]
            )!
            return JVMIntrinsicResult(value: try jdkCall(
                "kotlin/Result",
                "box-impl",
                [carrier],
                resultType,
                arguments: [failure]
            ))
        default:
            throw fail("Lean selected an invalid JVM Result companion lowering.", id)
        }
    }
}
