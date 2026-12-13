extension ExprLowerer {
    func lowerImplicitPropertyCompoundRead(
        propertySymbol: SymbolID,
        receiver: KIRExprID,
        callExprID: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> (value: KIRExprID, receiver: KIRExprID)? {
        guard let owner = sema.symbols.parentSymbol(for: propertySymbol) else { return nil }
        let usesGetter = driver.callLowerer.memberPropertyUsesAccessor(propertySymbol, ast: ast, sema: sema)
        let offset = sema.symbols.nominalLayout(for: owner)?.fieldOffsets[
            sema.symbols.backingFieldSymbol(for: propertySymbol) ?? propertySymbol
        ]
        guard usesGetter || offset != nil else { return nil }
        let receiver = resolveOuterChainValue(
            from: receiver, to: owner, sema: sema, arena: arena,
            interner: interner, instructions: &instructions
        ) ?? receiver
        let type = sema.symbols.propertyType(for: propertySymbol) ?? sema.types.anyType
        let value = arena.appendTemporary(type: type)
        if usesGetter {
            let getter = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
                ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
            let arguments = driver.callLowerer.propertyAccessorArguments(
                for: getter, arguments: [receiver], callExprID: callExprID,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
            instructions.append(.call(symbol: getter, callee: interner.intern("get"), arguments: arguments, result: value, canThrow: false))
        } else {
            guard let offset else { return nil }
            let slot = arena.appendExpr(.intLiteral(Int64(offset)), type: sema.types.intType)
            instructions.append(.constValue(result: slot, value: .intLiteral(Int64(offset))))
            instructions.append(.call(callee: interner.intern("kk_array_get_inbounds"), arguments: [receiver, slot], result: value, canThrow: false))
        }
        return (value, receiver)
    }
}

extension ExprLowerer {
    func lowerExpr(
        _ exprID: ExprID,
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        let beforeCount = instructions.instructions.count

        let exprRange = shared.ast.arena.exprRange(exprID)

        let result = lowerExpr(
            exprID,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &instructions.instructions
        )

        let afterCount = instructions.instructions.count
        while instructions.instructionLocations.count < beforeCount {
            instructions.instructionLocations.append(nil)
        }
        for _ in beforeCount ..< afterCount {
            instructions.instructionLocations.append(exprRange)
        }

        return result
    }
}

extension ExprLowerer {
    func lowerLocalProvideDelegateIfNeeded(
        symbol: SymbolID,
        rawDelegateID: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        guard sema.symbols.hasProvideDelegate(for: symbol),
              let provideDelegateSymbol = sema.symbols.delegateProvideDelegateSymbol(for: symbol)
        else {
            return rawDelegateID
        }
        let provideArgs = driver.memberLowerer.buildLocalDelegateAccessorArgs(
            localSymbol: symbol,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        // The provided delegate register must carry the provideDelegate
        // return type: a primitive-returning overload (e.g. `Long` from
        // `Double.provideDelegate`) leaves a raw scalar that inlined
        // getValue/setValue receiver code reads verbatim, not a boxed
        // `Any` handle (see KIRLoweringDriver+ProvideDelegate.swift).
        let providedExprID = arena.appendTemporary(
            type: sema.symbols.functionSignature(for: provideDelegateSymbol)?.returnType
                ?? sema.types.anyType
        )
        instructions.append(driver.memberLowerer.dispatchedDelegateMemberCall(
            symbol: provideDelegateSymbol,
            callee: interner.intern("provideDelegate"),
            receiver: rawDelegateID,
            extraArguments: provideArgs,
            result: providedExprID,
            sema: sema,
            interner: interner
        ))
        return providedExprID
    }

    /// Reads a delegated local's current value by calling its resolved
    /// `getValue` operator fresh, rather than reusing whatever was computed
    /// at the declaration (which doesn't exist for delegates -- see the
    /// `.localDecl` case above). Real Kotlin delegated properties call
    /// getValue at every read site, and for `var` delegates observing writes
    /// (`Delegates.observable`, or a custom delegate a write may veto)
    /// depends on that: reusing a cached read would silently miss any
    /// change the delegate itself made to the stored value.
    /// Returns `nil` when `symbol` is not a delegated local.
    func readLocalDelegateValue(
        symbol: SymbolID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard let delegateStorageID = driver.ctx.localDelegateStorage(for: symbol),
              let getValueSymbol = sema.symbols.delegateGetValueSymbol(for: symbol)
        else {
            return nil
        }
        let getterArgs = driver.memberLowerer.buildLocalDelegateAccessorArgs(
            localSymbol: symbol, sema: sema, arena: arena, interner: interner,
            instructions: &instructions
        )
        let propertyType = driver.ctx.localDeclaredType(for: symbol)
            ?? sema.symbols.propertyType(for: symbol)
            ?? sema.types.anyType
        let resultExprID = arena.appendTemporary(type: propertyType)
        instructions.append(driver.memberLowerer.dispatchedDelegateMemberCall(
            symbol: getValueSymbol,
            callee: interner.intern("getValue"),
            receiver: delegateStorageID,
            extraArguments: getterArgs,
            result: resultExprID,
            sema: sema,
            interner: interner
        ))
        return resultExprID
    }

    func isBareVariableRead(_ exprID: ExprID, ast: ASTModule) -> Bool {
        if case .nameRef = ast.arena.expr(exprID) {
            return true
        }
        return false
    }

}

extension ExprLowerer {
    func lowerStringTemplateExpr(
        parts: [StringTemplatePart],
        exprID: ExprID,
        stringType: TypeID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        // A template whose interpolated parts are all compile-time constants
        // is itself a compile-time constant on the JVM — folded into one
        // interned literal, so identical non-const initializers such as
        // `object A { val s = "1234$constA" }` / `object B { ... }` share the
        // same string instance (`A.s === B.s`). Mirror the `+` fold in
        // CallLowerer+Operators: `compileTimeConstantRef` resolves `const
        // val` reads only, so a plain `val`/`var` or any effectful part keeps
        // the runtime `__kk_string_concat_flat` path below (KUU-3180).
        var collector = driver.constantCollector
        collector.resolvedConstant = { constExprID in
            ConstantCollector.compileTimeConstantRef(constExprID, ast: ast, sema: sema)
        }
        if let foldedText = collector.constantStringConcatOperandText(
            exprID, ast: ast, sema: sema, interner: interner
        ) {
            let foldedSymbol = interner.intern(foldedText)
            let literalID = arena.appendExpr(.stringLiteral(foldedSymbol), type: stringType)
            instructions.append(.constValue(result: literalID, value: .stringLiteral(foldedSymbol)))
            return literalID
        }
        var partIDs: [KIRExprID] = []
        for part in parts {
            switch part {
            case let .literal(interned):
                let partID = arena.appendExpr(.stringLiteral(interned), type: stringType)
                instructions.append(.constValue(result: partID, value: .stringLiteral(interned)))
                partIDs.append(partID)
            case let .expression(exprID):
                let lowered = lowerExpr(
                    exprID,
                    ast: ast,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers,
                    instructions: &instructions
                )
                let exprType = sema.bindings.exprTypes[exprID] ?? arena.exprType(lowered)
                if let exprType, exprType != stringType {
                    let converted = driver.callLowerer.emitAnyToStringWithNullGuard(
                        valueID: lowered,
                        valueType: exprType,
                        sema: sema,
                        arena: arena,
                        interner: interner,
                        instructions: &instructions
                    )
                    partIDs.append(converted)
                } else {
                    partIDs.append(lowered)
                }
            }
        }
        if partIDs.isEmpty {
            let emptyStr = interner.intern("")
            let id = arena.appendExpr(.stringLiteral(emptyStr), type: stringType)
            instructions.append(.constValue(result: id, value: .stringLiteral(emptyStr)))
            return id
        }
        var accumulated = partIDs[0]
        for i in 1 ..< partIDs.count {
            let concatResult = arena.appendTemporary(type: stringType)
            instructions.append(.call(
                callee: interner.intern("__kk_string_concat_flat"),
                arguments: [accumulated, partIDs[i]],
                result: concatResult,
                canThrow: false
            ))
            accumulated = concatResult
        }
        return accumulated
    }
}

final class ExprLowerer {
    unowned let driver: KIRLoweringDriver
    private var lambdaCapturedSymbols: Set<SymbolID>?

    init(driver: KIRLoweringDriver) {
        self.driver = driver
    }

    func isCapturedByLambda(_ symbol: SymbolID, sema: SemaModule) -> Bool {
        // Sema has completed before this lowering session starts. Cache its
        // capture union once instead of rescanning every lambda for each local.
        // `localFunctionCaptureSymbolsBySymbol` must join the union too: a
        // `var` captured only by a local/anonymous function (its captures are
        // keyed by the function *symbol*, not a lambda ExprID) still needs its
        // cell to dominate every use — otherwise a capture created inside a
        // loop body boxes the variable after the loop condition already read
        // the unboxed register, and mutations never reach it (KUU-4120).
        if lambdaCapturedSymbols == nil {
            var captured = Set(sema.bindings.captureSymbolsByExpr.values.joined())
            captured.formUnion(sema.bindings.localFunctionCaptureSymbolsBySymbol.values.joined())
            captured.formUnion(sema.bindings.objectLiteralCaptureSymbolsByOwner.values.joined())
            lambdaCapturedSymbols = captured
        }
        return lambdaCapturedSymbols?.contains(symbol) == true
    }
}
