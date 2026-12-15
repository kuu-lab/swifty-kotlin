
extension ExprTypeChecker {
    func inferSuperRefExpr(
        _ id: ExprID,
        interfaceQualifier: InternedString?,
        label: InternedString?,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> TypeID {
        let sema = ctx.sema
        guard let receiverType = ctx.implicitReceiverType else {
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0050",
                "'super' is not allowed outside of a class body.",
                range: range
            )
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        guard driver.isSuperReceiverExpression(id) else {
            sema.diagnostics.error(
                "KSWIFTK-SEMA-0057",
                "'super' cannot be a callee.",
                range: range
            )
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        let superReceiverType: TypeID
        if let label {
            guard let labeledReceiverType = ctx.resolveQualifiedThis(label: label),
                  let ownerSymbol = driver.helpers.nominalSymbol(of: labeledReceiverType, types: sema.types)
            else {
                let labelStr = ctx.interner.resolve(label)
                sema.diagnostics.error(
                    "KSWIFTK-SEMA-0053",
                    "Unresolved label '\(labelStr)' for qualified 'super'.",
                    range: range
                )
                sema.bindings.bindExprType(id, type: sema.types.errorType)
                return sema.types.errorType
            }
            sema.bindings.bindIdentifier(
                id,
                symbol: ctx.resolveQualifiedThisReceiverSymbol(label: label) ?? ownerSymbol
            )
            superReceiverType = labeledReceiverType
        } else {
            superReceiverType = memberExtensionDispatchReceiverType(ctx) ?? receiverType
        }
        let classSymbol = driver.helpers.nominalSymbol(of: superReceiverType, types: sema.types)
        let resolution = LeanSuperReferencePlanner.resolve(
            receiver: classSymbol, qualifier: interfaceQualifier, isLabeled: label != nil, ctx: ctx
        )
        let result: TypeID
        switch resolution {
        case .noSuperclass:
            sema.diagnostics.error(
                "KSWIFTK-SEMA-0052",
                "Class has no superclass.",
                range: range
            )
            result = sema.types.errorType
        case let .noQualifiedSupertype(qualifier):
            let name = ctx.interner.resolve(qualifier)
            sema.diagnostics.error(
                "KSWIFTK-SEMA-0054",
                "No type '\(name)' found in direct supertypes for qualified 'super'.",
                range: range
            )
            result = sema.types.errorType
        case let .enumEntrySuper(type):
            result = type
        case .implicitReceiver:
            result = receiverType
        case .receiver:
            result = superReceiverType
        case let .direct(owner, supertype):
            let args: [TypeArg]
            if case let .classType(receiver) = sema.types.kind(of: superReceiverType) {
                args = sema.types.liftedNominalSupertypeArgs(
                    from: owner, childArgs: receiver.args, to: supertype
                ) ?? []
            } else {
                args = []
            }
            result = sema.types.make(.classType(ClassType(classSymbol: supertype, args: args)))
        }
        sema.bindings.bindExprType(id, type: result)
        return result
    }

    private func memberExtensionDispatchReceiverType(_ ctx: TypeInferenceContext) -> TypeID? {
        guard let owner = ctx.enclosingClassSymbol,
              let declaration = ctx.currentDeclSymbol,
              ctx.sema.symbols.parentSymbol(for: declaration) == owner,
              ctx.sema.symbols.functionSignature(for: declaration)?.receiverType != nil
        else {
            return nil
        }
        return ctx.implicitReceiverMemberLookupTypes().last { receiverType in
            driver.helpers.nominalSymbol(of: receiverType, types: ctx.sema.types) == owner
        }
    }

    func inferThisRefExpr(
        _ id: ExprID,
        label: InternedString?,
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> TypeID {
        let sema = ctx.sema
        // A labeled `this@Outer` addresses a receiver on the enclosing tower,
        // not the current `this`, so it must resolve even in contexts where no
        // implicit receiver is active — e.g. a local class's superclass
        // constructor arguments, which type-check with `implicitReceiverType`
        // nil but keep the enclosing receiver entries (KUU-3226).
        if let label {
            if let qualifiedReceiver = ctx.qualifiedThisReceiver(label: label) {
                let extensionReceiver: SymbolID? = if let currentDeclSymbol = ctx.currentDeclSymbol,
                                                      sema.symbols.symbol(currentDeclSymbol)?.name == label,
                                                      sema.symbols.functionSignature(for: currentDeclSymbol)?.receiverType != nil
                {
                    SyntheticSymbolScheme.receiverParameterSymbol(for: currentDeclSymbol)
                } else {
                    nil
                }
                // Binding the singleton symbol lets KIR load it before the nested class's receiver is initialized.
                let objectSingleton: SymbolID? = if case let .classType(objectType) = sema.types.kind(of: qualifiedReceiver.type),
                                                    sema.symbols.symbol(objectType.classSymbol)?.kind == .object
                {
                    objectType.classSymbol
                } else {
                    nil
                }
                let thisLocal = locals[ctx.interner.intern("this")]
                guard let binding = LeanParser.qualifiedThisBinding(
                    receiverParameter: qualifiedReceiver.symbol,
                    extensionReceiver: extensionReceiver,
                    objectSingleton: objectSingleton,
                    localReceiver: thisLocal?.symbol
                ) else {
                    LeanParser.reportUnavailable(sema.diagnostics, at: range)
                    sema.bindings.bindExprType(id, type: sema.types.errorType)
                    return sema.types.errorType
                }
                if let symbol = binding.symbol {
                    sema.bindings.bindIdentifier(id, symbol: symbol)
                }
                let resultType = (binding.useLocalType ? thisLocal?.type : nil) ?? qualifiedReceiver.type
                sema.bindings.bindExprType(id, type: resultType)
                return resultType
            }
            let labelStr = ctx.interner.resolve(label)
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0053",
                "Unresolved label '\(labelStr)' for qualified 'this'.",
                range: range
            )
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        if ctx.implicitReceiverType == nil,
           let outerObjectReceiver = ctx.singletonObjectOuterReceivers.last,
           case let .classType(objectType) = sema.types.kind(of: outerObjectReceiver.type)
        {
            sema.bindings.bindIdentifier(id, symbol: objectType.classSymbol)
            sema.bindings.bindExprType(id, type: outerObjectReceiver.type)
            return outerObjectReceiver.type
        }
        guard let receiverType = ctx.implicitReceiverType else {
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0051",
                "'this' is not allowed in this context.",
                range: range
            )
            sema.bindings.bindExprType(id, type: sema.types.errorType)
            return sema.types.errorType
        }
        if let thisLocal = locals[ctx.interner.intern("this")] {
            sema.bindings.bindIdentifier(id, symbol: thisLocal.symbol)
            sema.bindings.bindExprType(id, type: thisLocal.type)
            return thisLocal.type
        }
        sema.bindings.bindExprType(id, type: receiverType)
        return receiverType
    }
}
