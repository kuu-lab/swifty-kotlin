extension CoroutineLoweringPass {
    /// KUU-3802 — reserved itable method slot under which a nominal
    /// `SuspendFunctionN` implementor's invoke launcher thunk is registered,
    /// alongside the ordinary `invoke` bridge at slot 0. The value sits far
    /// outside the method-slot range any declared interface member occupies;
    /// Runtime reads it back as `runtimeSuspendInvokeEntryMethodSlot`.
    static let suspendInvokeEntryMethodSlot = Int64(UInt32.max)

    func suspendObjectEntryRegistrations(
        in function: KIRFunction,
        symbolByExprRaw: [Int32: SymbolID],
        using rewrite: SuspendRewriteContext
    ) -> [Int: (objectExpr: KIRExprID, slotExpr: KIRExprID, thunkSymbol: SymbolID)] {
        guard let sema = rewrite.ctx.sema, !sema.types.suspendFunctionNInterfaceSymbols.isEmpty else {
            return [:]
        }
        let interner = rewrite.ctx.interner
        let ifaceRegisterCallee = interner.intern("kk_object_register_itable_iface")
        let methodRegisterCallee = interner.intern("kk_object_register_itable_method")
        guard function.body.contains(where: { instruction in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction else { return false }
            return callee == ifaceRegisterCallee && arguments.count == 3
        }) else {
            return [:]
        }

        let suspendInterfaces = sema.types.suspendFunctionNInterfaceSymbols
        var words = [UInt64(suspendInterfaces.count)]
        words.append(contentsOf: suspendInterfaces.values.map { symbol in
            UInt64(bitPattern: RuntimeTypeCheckToken.stableNominalTypeID(
                symbol: symbol, sema: sema, interner: interner
            ))
        })

        func exprWord(_ expr: KIRExprID) -> UInt64 {
            UInt64(UInt32(bitPattern: expr.rawValue))
        }

        var hasMethod = false
        for (index, instruction) in function.body.enumerated() {
            switch instruction {
            case let .constValue(result, .intLiteral(value)):
                words.append(contentsOf: [0, exprWord(result), UInt64(bitPattern: value)])
            case let .copy(from, to):
                words.append(contentsOf: [1, exprWord(from), exprWord(to)])
            case let .call(_, callee, arguments, _, _, _, _, _)
                where callee == ifaceRegisterCallee && arguments.count == 3:
                words.append(contentsOf: [2, exprWord(arguments[1]), exprWord(arguments[2])])
            case let .call(_, callee, arguments, _, _, _, _, _)
                where callee == methodRegisterCallee && arguments.count == 4:
                words.append(contentsOf: [3, exprWord(arguments[1]), UInt64(index)])
                hasMethod = true
            default:
                break
            }
        }
        guard hasMethod else { return [:] }
        let request = SuspendObjectEntryScanInput(words: words)
        let result = requireLeanResult(LeanParser.runScan(request))
        precondition(result.valid == 1)

        var registrations: [Int: (objectExpr: KIRExprID, slotExpr: KIRExprID, thunkSymbol: SymbolID)] = [:]
        var previousIndex = -1
        for word in result.registrations {
            guard let index = Int(exactly: word), index > previousIndex, index < function.body.count,
                  case let .call(_, callee, arguments, _, _, _, _, _) = function.body[index],
                  callee == methodRegisterCallee, arguments.count == 4
            else {
                preconditionFailure("Invalid suspend object entry registration")
            }
            previousIndex = index
            guard let functionSymbol = symbolByExprRaw[arguments[3].rawValue],
                  let thunkSymbol = suspendInvokeThunkSymbol(
                      forRegisteredSymbol: functionSymbol,
                      using: rewrite
                  )
            else {
                continue
            }
            registrations[index] = (
                objectExpr: arguments[0],
                slotExpr: arguments[1],
                thunkSymbol: thunkSymbol
            )
        }
        return registrations
    }

    private func suspendInvokeThunkSymbol(
        forRegisteredSymbol functionSymbol: SymbolID,
        using rewrite: SuspendRewriteContext
    ) -> SymbolID? {
        if let thunk = rewrite.launcherThunkByOriginalSymbol[functionSymbol] {
            return thunk.symbol
        }
        guard let bridgeName = rewrite.module.arena.function(for: functionSymbol)?.name else {
            return nil
        }
        let resolvedName = rewrite.ctx.interner.resolve(bridgeName)
        guard resolvedName.hasPrefix("kk_itable_bridge_") else {
            return nil
        }
        let components = resolvedName.split(separator: "_")
        guard components.count == 6,
              let implementationRaw = Int32(components[4])
        else {
            return nil
        }
        return rewrite.launcherThunkByOriginalSymbol[SymbolID(rawValue: implementationRaw)]?.symbol
    }

    func appendSuspendObjectEntryRegistration(
        objectExpr: KIRExprID,
        slotExpr: KIRExprID,
        thunkSymbol: SymbolID,
        into loweredBody: inout KIRLoweringEmitContext,
        using rewrite: SuspendRewriteContext
    ) {
        let sentinelExpr = rewrite.module.arena.appendExpr(
            .intLiteral(Self.suspendInvokeEntryMethodSlot),
            type: rewrite.intType
        )
        loweredBody.append(.constValue(
            result: sentinelExpr,
            value: .intLiteral(Self.suspendInvokeEntryMethodSlot)
        ))
        let thunkExpr = rewrite.module.arena.appendExpr(
            .symbolRef(thunkSymbol),
            type: rewrite.intType
        )
        loweredBody.append(.constValue(
            result: thunkExpr,
            value: .symbolRef(thunkSymbol)
        ))
        let registerResult = rewrite.module.arena.appendTemporary(type: rewrite.intType)
        loweredBody.append(.call(
            callee: rewrite.ctx.interner.intern("kk_object_register_itable_method"),
            arguments: [objectExpr, slotExpr, sentinelExpr, thunkExpr],
            result: registerResult,
            canThrow: false
        ))
    }
}
