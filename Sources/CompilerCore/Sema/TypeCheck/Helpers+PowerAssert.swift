extension CallTypeChecker {
    func maybeRecordPowerAssertCall(
        callExprID: ExprID,
        chosenCallee: SymbolID,
        sema: SemaModule
    ) {
        guard !sema.powerAssertFunctions.isEmpty,
              let calleeSym = sema.symbols.symbol(chosenCallee)
        else { return }

        let interner = driver.interner
        let fqName = calleeSym.fqName.map(interner.resolve).joined(separator: ".")
        guard sema.powerAssertFunctions.contains(fqName) else { return }

        guard let expr = driver.ast.arena.expr(callExprID) else { return }
        let args: [CallArgument]
        let callRange: SourceRange
        switch expr {
        case let .call(_, _, callArgs, range):
            args = callArgs
            callRange = range
        case let .memberCall(_, _, _, callArgs, range):
            args = callArgs
            callRange = range
        default:
            return
        }

        guard args.count == 1 else { return }

        if let origin = driver.sourceManager?.origin(of: callRange.start.file), origin != .user {
            return
        }

        guard let messageOverload = findPowerAssertMessageOverload(
            for: chosenCallee,
            fqNameParts: calleeSym.fqName,
            sema: sema
        ) else { return }

        let callText: String
        let baseOffset: Int
        if let sourceManager = driver.sourceManager {
            let sliced = String(sourceManager.slice(callRange))
            callText = sliced.components(separatedBy: .newlines).first ?? sliced
            baseOffset = callRange.start.offset
        } else {
            callText = interner.resolve(calleeSym.name) + "(...)"
            baseOffset = callRange.start.offset
        }

        let captures = LeanPowerAssertCapturePlanner.authoritativeCaptures(
            rootExprID: args[0].expr,
            baseOffset: baseOffset,
            callText: callText,
            expression: { driver.ast.arena.expr($0) },
            range: { driver.ast.arena.exprRange($0) }
        ).map { PowerAssertCaptureExpr(exprID: $0.exprID, columnOffset: $0.columnOffset) }

        sema.powerAssertCalls[callExprID] = PowerAssertCallInfo(
            messageOverloadCallee: messageOverload,
            callLineText: callText,
            captureExprs: captures
        )
    }

    private func findPowerAssertMessageOverload(
        for originalCallee: SymbolID,
        fqNameParts: [InternedString],
        sema: SemaModule
    ) -> SymbolID? {
        guard let origSig = sema.symbols.functionSignature(for: originalCallee) else {
            return nil
        }
        let candidates = sema.symbols.lookupAll(fqName: fqNameParts).filter { $0 != originalCallee }
        for candidate in candidates {
            guard let sig = sema.symbols.functionSignature(for: candidate),
                  sig.parameterTypes.count == origSig.parameterTypes.count + 1,
                  sig.parameterTypes.first == origSig.parameterTypes.first,
                  let lastParamType = sig.parameterTypes.last,
                  case let .functionType(fnType) = sema.types.kind(of: lastParamType),
                  fnType.params.isEmpty
            else { continue }
            return candidate
        }
        return nil
    }

}
