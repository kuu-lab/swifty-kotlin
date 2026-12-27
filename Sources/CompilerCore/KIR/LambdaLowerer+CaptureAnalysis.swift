
extension LambdaLowerer {
    func canCaptureSymbolForLambda(
        _ symbol: SymbolID,
        lambdaExprID: ExprID,
        lambdaParamCount: Int,
        sema: SemaModule
    ) -> Bool {
        let ownParameters: ClosedRange<Int32>?
        if lambdaParamCount > 0 {
            let first = syntheticLambdaParamSymbol(lambdaExprID: lambdaExprID, paramIndex: 0)
            let last = syntheticLambdaParamSymbol(lambdaExprID: lambdaExprID, paramIndex: lambdaParamCount - 1)
            ownParameters = last.rawValue ... first.rawValue
        } else {
            ownParameters = nil
        }
        let activeReceiver = driver.ctx.activeImplicitReceiver()
        return LeanLambdaCaptureEligibility.canCapture(
            candidate: symbol,
            ownReceiver: SyntheticSymbolScheme.lambdaReceiverSymbol(for: lambdaExprID),
            ownParameters: ownParameters,
            hasLocalValue: driver.ctx.localValue(for: symbol) != nil,
            hasDelegateStorage: driver.ctx.localDelegateStorage(for: symbol) != nil,
            hasOuterReceiver: driver.ctx.capturedOuterReceiverExprID(for: symbol) != nil,
            hasActiveReceiver: activeReceiver?.symbol == symbol,
            sameOwnerReceiver: {
                activeReceiver != nil && activeImplicitReceiverValue(forCapturedReceiver: symbol, sema: sema) != nil
            },
            enclosingInnerInstance: {
                canLoadCapturedLocalFromEnclosingInnerInstance(symbol, sema: sema)
            },
            semanticKind: {
                guard let semanticSymbol = sema.symbols.symbol(symbol) else { return .missing }
                return semanticSymbol.kind == .typeParameter && semanticSymbol.flags.contains(.reifiedTypeParameter)
                    ? .reifiedTypeParameter : .ordinary
            },
            reifiedToken: {
                let tokenSymbol = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: symbol)
                return driver.ctx.localValue(for: tokenSymbol) != nil
            },
            contractInitialization: {
                sema.bindings.isContractCallsInPlaceInitializedSymbol(symbol)
            }
        )
    }

    private func canLoadCapturedLocalFromEnclosingInnerInstance(
        _ symbol: SymbolID,
        sema: SemaModule
    ) -> Bool {
        guard let currentFunction = driver.ctx.currentFunctionSymbol,
              var owner = sema.symbols.parentSymbol(for: currentFunction)
        else {
            return false
        }
        var visited: Set<SymbolID> = []
        while visited.insert(owner).inserted {
            if sema.bindings.objectLiteralCaptureSymbols(for: owner).contains(symbol),
               sema.symbols.nominalLayout(for: owner)?.fieldOffsets[symbol] != nil
            {
                return true
            }
            guard sema.symbols.symbol(owner)?.flags.contains(.innerClass) == true,
                  let outerOwner = sema.symbols.parentSymbol(for: owner)
            else {
                return false
            }
            owner = outerOwner
        }
        return false
    }

    func activeImplicitReceiverValue(
        forCapturedReceiver symbol: SymbolID,
        sema: SemaModule
    ) -> KIRExprID? {
        guard let capturedOwner = SyntheticSymbolScheme.receiverParameterOwner(for: symbol),
              let activeReceiverSymbol = driver.ctx.activeImplicitReceiverSymbol(),
              let activeOwner = SyntheticSymbolScheme.receiverParameterOwner(for: activeReceiverSymbol),
              let capturedDeclarationOwner = sema.symbols.parentSymbol(for: capturedOwner),
              sema.symbols.parentSymbol(for: activeOwner) == capturedDeclarationOwner
        else {
            return nil
        }
        return driver.ctx.activeImplicitReceiverExprID()
    }

    func accessorBodyRootExprs(_ body: FunctionBody) -> [ExprID] {
        switch body {
        case let .block(exprIDs, _): exprIDs
        case let .expr(exprID, _): [exprID]
        case .unit: []
        }
    }

    func objectLiteralAccessorRootExprs(_ objectDecl: ObjectDecl, ast: ASTModule) -> [ExprID] {
        var roots: [ExprID] = []
        for propertyID in objectDecl.memberProperties {
            guard let decl = ast.arena.decl(propertyID),
                  case let .propertyDecl(property) = decl
            else {
                continue
            }
            for accessorBody in [property.getter?.body, property.setter?.body] {
                guard let accessorBody else { continue }
                roots.append(contentsOf: accessorBodyRootExprs(accessorBody))
            }
        }
        return roots
    }

    func objectLiteralInlineInitializerRootExprs(_ objectDecl: ObjectDecl, ast: ASTModule) -> [ExprID] {
        var roots: [ExprID] = []
        for propertyID in objectDecl.memberProperties {
            guard let decl = ast.arena.decl(propertyID),
                  case let .propertyDecl(property) = decl
            else {
                continue
            }
            roots.append(contentsOf: [property.initializer, property.delegateExpression].compactMap { $0 })
        }
        for initBlock in objectDecl.initBlocks {
            roots.append(contentsOf: accessorBodyRootExprs(initBlock))
        }
        return roots
    }

    func captureValueExpr(
        for symbol: SymbolID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID? {
        captureValueExpr(
            for: symbol,
            sema: sema,
            arena: arena,
            interner: interner,
            instructions: &instructions.instructions
        )
    }

    func uniqueSymbolsPreservingOrder(_ symbols: [SymbolID]) -> [SymbolID] {
        var seen: Set<SymbolID> = []
        var ordered: [SymbolID] = []
        ordered.reserveCapacity(symbols.count)
        for symbol in symbols where seen.insert(symbol).inserted {
            ordered.append(symbol)
        }
        return ordered
    }

    func backingFieldOwnerCaptureSymbols(
        from referencedSymbols: [SymbolID],
        sema: SemaModule
    ) -> [SymbolID] {
        referencedSymbols.compactMap { symbol in
            guard sema.symbols.symbol(symbol)?.kind == .backingField,
                  let owner = sema.symbols.parentSymbol(for: symbol),
                  let ownerKind = sema.symbols.symbol(owner)?.kind,
                  [.class, .object, .enumClass].contains(ownerKind)
            else {
                return nil
            }
            return owner
        }
    }

    private func collectReifiedTypeParameterSymbols(
        in types: [TypeID],
        sema: SemaModule,
        referenced: inout [SymbolID],
        seen: inout Set<SymbolID>
    ) {
        for symbol in LeanReifiedTypeTokenCapture.symbols(in: types, sema: sema) {
            guard seen.insert(symbol).inserted else { continue }
            referenced.append(symbol)
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    func collectBoundIdentifierSymbols(
        in exprID: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        referenced: inout [SymbolID],
        seen: inout Set<SymbolID>
    ) {
        if let symbol = sema.bindings.identifierSymbols[exprID], seen.insert(symbol).inserted {
            referenced.append(symbol)
            var conventions = [
                sema.symbols.delegateGetValueSymbol(for: symbol),
                sema.symbols.delegateSetValueSymbol(for: symbol),
            ]
            if case .localDecl(_, _, _, _, true, _, _) = ast.arena.expr(exprID) {
                conventions.append(sema.symbols.delegateProvideDelegateSymbol(for: symbol))
            }
            for convention in conventions.compactMap({ $0 }) where
                sema.symbols.symbol(convention)?.flags.contains(.localFunction) == true
                    && seen.insert(convention).inserted
            {
                referenced.append(convention)
            }
        }
        if let symbol = sema.bindings.callBinding(for: exprID)?.chosenCallee,
           sema.symbols.symbol(symbol)?.flags.contains(.localFunction) == true,
           seen.insert(symbol).inserted
        {
            referenced.append(symbol)
        }
        if let receiverSymbol = sema.bindings.implicitReceiverOuterReceiver(for: exprID),
           seen.insert(receiverSymbol).inserted
        {
            referenced.append(receiverSymbol)
        }
        // KUU-4209: an unqualified `invoke(...)` resolved against an outer
        // function-typed receiver stores a synthesized `this@label` in
        // `implicitInvokeReceiverExpr`. That expression is not an AST child,
        // so the receiver parameter it binds must be collected here or the
        // lambda never captures it and lowering reads the innermost `this`.
        if let implicitInvokeReceiver = sema.bindings.callableValueCalls[exprID]?.implicitInvokeReceiverExpr,
           case .thisRef(.some, _) = ast.arena.expr(implicitInvokeReceiver)
        {
            collectBoundIdentifierSymbols(
                in: implicitInvokeReceiver, ast: ast, sema: sema,
                referenced: &referenced, seen: &seen
            )
        }
        for binding in [sema.bindings.callBindings[exprID], sema.bindings.extensionPropertyGetterCalls[exprID], sema.bindings.callableReferenceBinding(for: exprID)].compactMap({ $0 }) {
            guard let signature = sema.symbols.functionSignature(for: binding.chosenCallee) else { continue }
            let reifiedArgumentTypes = signature.reifiedTypeParameterIndices.sorted().compactMap { index in
                binding.substitutedTypeArguments.indices.contains(index)
                    ? binding.substitutedTypeArguments[index] : nil
            }
            collectReifiedTypeParameterSymbols(
                in: reifiedArgumentTypes,
                sema: sema,
                referenced: &referenced,
                seen: &seen
            )
            // Implicit context arguments resolved during overload resolution
            // are used by the call even though nothing in the expression
            // names them — enclosing receivers recorded on the binding must
            // be captured for the callee's context slots to stay filled
            // inside this lambda (KUU-3170).
            for receiverSymbol in binding.contextParameterReceiverSymbols.compactMap({ $0 })
                where seen.insert(receiverSymbol).inserted
            {
                referenced.append(receiverSymbol)
            }
            if let dispatchReceiver = binding.dispatchReceiverSymbol,
               seen.insert(dispatchReceiver).inserted
            {
                referenced.append(dispatchReceiver)
            }
        }
        var memberSymbols = [
            sema.bindings.callBinding(for: exprID)?.chosenCallee ?? sema.bindings.identifierSymbols[exprID],
            sema.bindings.extensionPropertyGetterCalls[exprID]?.chosenCallee,
        ].compactMap { $0 }
        if let components = sema.bindings.destructuringComponentCallees[exprID] {
            for index in components.keys.sorted() {
                guard let symbol = components[index],
                      sema.symbols.memberExtensionOwnerSymbol(for: symbol) != nil
                else {
                    continue
                }
                memberSymbols.append(symbol)
            }
        }
        // An inherited member's declared owner (e.g. `Base`) has no captured
        // receiver of its own inside a member extension; the dispatch receiver
        // is registered under the enclosing class (`Derived`), so record the
        // owner that actually reaches it or the lambda loses the receiver.
        for memberSymbol in memberSymbols {
            if let owner = sema.symbols.memberExtensionOwnerSymbol(for: memberSymbol)
               ?? sema.symbols.parentSymbol(for: memberSymbol),
               let receiverOwner = driver.ctx.capturedOuterReceiverOwner(reaching: owner, sema: sema),
               seen.insert(receiverOwner).inserted
            {
                referenced.append(receiverOwner)
            }
        }
        if case let .localValue(symbol)? = sema.bindings.callableValueCalls[exprID]?.target,
           seen.insert(symbol).inserted
        {
            referenced.append(symbol)
        }
        // Same contract as `contextParameterReceiverSymbols` above, but for
        // `f()` invokes on `context(A, B) () -> T` values: each implicit
        // context slot is bound to a receiver-tower symbol that may live in
        // an outer lambda. Without forwarding it, middle lambdas drop the
        // capture and the invoke reaches codegen without the value
        // (KUU-3897).
        for receiverSymbol in sema.bindings.callableValueCalls[exprID]?.contextReceiverSymbols.compactMap({ $0 }) ?? []
            where seen.insert(receiverSymbol).inserted
        {
            referenced.append(receiverSymbol)
        }
        guard let expr = ast.arena.expr(exprID) else {
            return
        }

        if case .call = expr,
           let resultType = sema.bindings.exprTypes[exprID],
           let interner = sema.interner,
           referenceArrayElementType(
               sema.types.makeNonNullable(resultType), sema: sema, interner: interner
           ) != nil
        {
            collectReifiedTypeParameterSymbols(
                in: [resultType],
                sema: sema,
                referenced: &referenced,
                seen: &seen
            )
        }

        switch expr {
        case .nullLiteral, .intLiteral,
             .longLiteral,
             .uintLiteral,
             .ulongLiteral,
             .floatLiteral,
             .doubleLiteral,
             .charLiteral,
             .boolLiteral,
             .stringLiteral,
             .nameRef,
             .breakExpr,
             .continueExpr,
             .superRef,
             .thisRef:
            return

        // KSP-CAP-018: the object literal's own member bodies are lowered
        // independently (KSP-CAP-001), but `superTypeConstructorArgs`
        // (`object : Base(x) { ... }`) is lowered inline in whatever context
        // contains the literal — including a lambda's body — so a symbol
        // referenced only there must still be visible to this collector or
        // the lambda closure it appears in won't capture it.
        case let .objectLiteral(_, declID, _):
            guard let declID,
                  let decl = ast.arena.decl(declID),
                  case let .objectDecl(objectDecl) = decl
            else {
                return
            }
            if let owner = sema.bindings.declSymbol(for: declID) {
                for symbol in sema.bindings.objectLiteralCaptureSymbols(for: owner) where seen.insert(symbol).inserted {
                    referenced.append(symbol)
                }
            }
            for arg in objectDecl.superTypeConstructorArgs {
                collectBoundIdentifierSymbols(in: arg.expr, ast: ast, sema: sema, referenced: &referenced, seen: &seen)
            }
            for delegateExpr in objectDecl.superTypeEntries.compactMap(\.delegateExpression) {
                collectBoundIdentifierSymbols(in: delegateExpr, ast: ast, sema: sema, referenced: &referenced, seen: &seen)
            }
            for rootExprID in objectLiteralInlineInitializerRootExprs(objectDecl, ast: ast) {
                collectBoundIdentifierSymbols(
                    in: rootExprID, ast: ast, sema: sema, referenced: &referenced, seen: &seen
                )
            }
            for propertyID in objectDecl.memberProperties {
                guard let propertyDecl = ast.arena.decl(propertyID),
                      case let .propertyDecl(property) = propertyDecl
                else {
                    continue
                }
                for accessorBody in [property.getter?.body, property.setter?.body] {
                    guard let accessorBody else { continue }
                    for rootExprID in accessorBodyRootExprs(accessorBody) {
                        collectBoundIdentifierSymbols(
                            in: rootExprID, ast: ast, sema: sema, referenced: &referenced, seen: &seen
                        )
                    }
                }
            }

        case let .localNominalDecl(declID, _):
            guard let decl = ast.arena.decl(declID) else {
                return
            }
            if let owner = sema.bindings.declSymbol(for: declID) {
                for symbol in sema.bindings.objectLiteralCaptureSymbols(for: owner) where seen.insert(symbol).inserted {
                    referenced.append(symbol)
                }
            }
            let constructorArgExprs: [ExprID]
            let memberFunctionDecls: [DeclID]
            let memberPropertyDecls: [DeclID]
            let initBlocks: [FunctionBody]
            switch decl {
            case let .objectDecl(objectDecl):
                constructorArgExprs = objectDecl.superTypeConstructorArgs.map(\.expr)
                memberFunctionDecls = objectDecl.memberFunctions
                memberPropertyDecls = objectDecl.memberProperties
                initBlocks = []
            case let .classDecl(classDecl):
                constructorArgExprs = classDecl.superTypeEntries
                    .flatMap(\.constructorArgs).map(\.expr)
                memberFunctionDecls = classDecl.memberFunctions
                memberPropertyDecls = classDecl.memberProperties
                initBlocks = classDecl.initBlocks + classDecl.enumEntries.flatMap(\.initBlocks)
            default:
                constructorArgExprs = []
                memberFunctionDecls = []
                memberPropertyDecls = []
                initBlocks = []
            }
            for argExpr in constructorArgExprs {
                collectBoundIdentifierSymbols(
                    in: argExpr, ast: ast, sema: sema, referenced: &referenced, seen: &seen
                )
            }
            for memberFunctionID in memberFunctionDecls {
                guard let memberDecl = ast.arena.decl(memberFunctionID),
                      case let .funDecl(memberFunction) = memberDecl
                else {
                    continue
                }
                for rootExprID in accessorBodyRootExprs(memberFunction.body) {
                    collectBoundIdentifierSymbols(
                        in: rootExprID, ast: ast, sema: sema, referenced: &referenced, seen: &seen
                    )
                }
            }
            for propertyID in memberPropertyDecls {
                guard let propertyDecl = ast.arena.decl(propertyID),
                      case let .propertyDecl(property) = propertyDecl
                else {
                    continue
                }
                if let initializer = property.initializer {
                    collectBoundIdentifierSymbols(
                        in: initializer, ast: ast, sema: sema, referenced: &referenced, seen: &seen
                    )
                }
                for accessorBody in [property.getter?.body, property.setter?.body] {
                    guard let accessorBody else { continue }
                    for rootExprID in accessorBodyRootExprs(accessorBody) {
                        collectBoundIdentifierSymbols(
                            in: rootExprID, ast: ast, sema: sema, referenced: &referenced, seen: &seen
                        )
                    }
                }
            }
            for initBlock in initBlocks {
                for rootExprID in accessorBodyRootExprs(initBlock) {
                    collectBoundIdentifierSymbols(
                        in: rootExprID, ast: ast, sema: sema, referenced: &referenced, seen: &seen
                    )
                }
            }

        case let .call(calleeExpr, _, args, _):
            if let symbol = sema.bindings.implicitReceiverOuterReceiver(for: exprID),
               seen.insert(symbol).inserted
            {
                referenced.append(symbol)
            }
            if let symbol = sema.bindings.implicitExtensionReceiver(for: exprID),
               seen.insert(symbol).inserted
            {
                referenced.append(symbol)
            }
            if let constructor = sema.bindings.callBinding(for: exprID)?.chosenCallee,
               sema.symbols.symbol(constructor)?.kind == .constructor,
               let owner = sema.symbols.parentSymbol(for: constructor)
            {
                for symbol in sema.bindings.objectLiteralCaptureSymbols(for: owner)
                    where seen.insert(symbol).inserted
                {
                    referenced.append(symbol)
                }
            }
            collectBoundIdentifierSymbols(in: calleeExpr, ast: ast, sema: sema, referenced: &referenced, seen: &seen)
            for argument in args {
                collectBoundIdentifierSymbols(in: argument.expr, ast: ast, sema: sema, referenced: &referenced, seen: &seen)
            }

        case let .memberCall(receiverExpr, _, _, args, _),
             let .safeMemberCall(receiverExpr, _, _, args, _):
            if case let .localValue(symbol)? = sema.bindings.callableValueCalls[exprID]?.target,
               seen.insert(symbol).inserted
            {
                referenced.append(symbol)
            }
            collectBoundIdentifierSymbols(in: receiverExpr, ast: ast, sema: sema, referenced: &referenced, seen: &seen)
            for argument in args {
                collectBoundIdentifierSymbols(in: argument.expr, ast: ast, sema: sema, referenced: &referenced, seen: &seen)
            }

        case let .isCheck(operandExpr, _, _, _):
            collectBoundIdentifierSymbols(in: operandExpr, ast: ast, sema: sema, referenced: &referenced, seen: &seen)
            if let targetType = sema.bindings.isCheckTargetType(for: exprID),
               case let .typeParam(typeParam) = sema.types.kind(of: targetType),
               let symbol = sema.symbols.symbol(typeParam.symbol),
               symbol.flags.contains(.reifiedTypeParameter),
               seen.insert(typeParam.symbol).inserted
            {
                referenced.append(typeParam.symbol)
            }

        case let .asCast(operandExpr, _, _, _):
            collectBoundIdentifierSymbols(in: operandExpr, ast: ast, sema: sema, referenced: &referenced, seen: &seen)
            if let targetType = sema.bindings.castTargetType(for: exprID),
               case let .typeParam(typeParam) = sema.types.kind(of: targetType),
               let symbol = sema.symbols.symbol(typeParam.symbol),
               symbol.flags.contains(.reifiedTypeParameter),
               seen.insert(typeParam.symbol).inserted
            {
                referenced.append(typeParam.symbol)
            }

        case let .callableRef(receiverExpr, _, _):
            if let symbol = sema.bindings.implicitReceiverOuterReceiver(for: exprID),
               seen.insert(symbol).inserted
            {
                referenced.append(symbol)
            }
            if let symbol = sema.bindings.implicitExtensionReceiver(for: exprID),
               seen.insert(symbol).inserted
            {
                referenced.append(symbol)
            }
            if let receiverExpr {
                collectBoundIdentifierSymbols(in: receiverExpr, ast: ast, sema: sema, referenced: &referenced, seen: &seen)
            }

        case let .destructuringDecl(_, _, initializer, _):
            if let components = sema.bindings.destructuringComponentCallees[exprID] {
                for index in components.keys.sorted() {
                    guard let symbol = components[index], seen.insert(symbol).inserted else { continue }
                    referenced.append(symbol)
                }
            }
            collectBoundIdentifierSymbols(in: initializer, ast: ast, sema: sema, referenced: &referenced, seen: &seen)

        default:
            _ = visitCaptureChildren(of: expr) { child in
                collectBoundIdentifierSymbols(in: child, ast: ast, sema: sema, referenced: &referenced, seen: &seen)
                return false
            }
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    func containsImplicitReceiverReference(in exprID: ExprID, ast: ASTModule) -> Bool {
        guard let expr = ast.arena.expr(exprID) else {
            return false
        }
        switch expr {
        case .thisRef, .superRef:
            return true

        case .nullLiteral, .intLiteral,
             .longLiteral,
             .uintLiteral,
             .ulongLiteral,
             .floatLiteral,
             .doubleLiteral,
             .charLiteral,
             .boolLiteral,
             .stringLiteral,
             .nameRef,
             .breakExpr,
             .continueExpr:
            return false

        // KSP-CAP-018: see the matching case in `collectBoundIdentifierSymbols`
        // — `superTypeConstructorArgs` is lowered wherever the object literal
        // itself sits, so an implicit-`this`/`super` reference there must
        // still be seen by whatever lambda contains the literal.
        case let .objectLiteral(_, declID, _):
            guard let declID,
                  let decl = ast.arena.decl(declID),
                  case let .objectDecl(objectDecl) = decl
            else {
                return false
            }
            if objectDecl.superTypeConstructorArgs.contains(where: {
                containsImplicitReceiverReference(in: $0.expr, ast: ast)
            }) {
                return true
            }
            if objectDecl.superTypeEntries.compactMap(\.delegateExpression).contains(where: {
                containsImplicitReceiverReference(in: $0, ast: ast)
            }) {
                return true
            }
            if objectLiteralInlineInitializerRootExprs(objectDecl, ast: ast).contains(where: {
                containsImplicitReceiverReference(in: $0, ast: ast)
            }) {
                return true
            }
            return objectLiteralAccessorRootExprs(objectDecl, ast: ast).contains {
                containsImplicitReceiverReference(in: $0, ast: ast)
            }

        case let .localNominalDecl(declID, _):
            guard let decl = ast.arena.decl(declID) else {
                return false
            }
            let constructorArgExprs: [ExprID]
            let memberFunctionDecls: [DeclID]
            let memberPropertyDecls: [DeclID]
            let initBlocks: [FunctionBody]
            switch decl {
            case let .objectDecl(objectDecl):
                constructorArgExprs = objectDecl.superTypeConstructorArgs.map(\.expr)
                memberFunctionDecls = objectDecl.memberFunctions
                memberPropertyDecls = objectDecl.memberProperties
                initBlocks = []
            case let .classDecl(classDecl):
                constructorArgExprs = classDecl.superTypeEntries
                    .flatMap(\.constructorArgs).map(\.expr)
                memberFunctionDecls = classDecl.memberFunctions
                memberPropertyDecls = classDecl.memberProperties
                initBlocks = classDecl.initBlocks + classDecl.enumEntries.flatMap(\.initBlocks)
            default:
                constructorArgExprs = []
                memberFunctionDecls = []
                memberPropertyDecls = []
                initBlocks = []
            }
            if constructorArgExprs.contains(where: {
                containsImplicitReceiverReference(in: $0, ast: ast)
            }) {
                return true
            }
            for memberFunctionID in memberFunctionDecls {
                guard let memberDecl = ast.arena.decl(memberFunctionID),
                      case let .funDecl(memberFunction) = memberDecl
                else {
                    continue
                }
                if accessorBodyRootExprs(memberFunction.body).contains(where: {
                    containsImplicitReceiverReference(in: $0, ast: ast)
                }) {
                    return true
                }
            }
            for propertyID in memberPropertyDecls {
                guard let propertyDecl = ast.arena.decl(propertyID),
                      case let .propertyDecl(property) = propertyDecl
                else {
                    continue
                }
                if let initializer = property.initializer,
                   containsImplicitReceiverReference(in: initializer, ast: ast)
                {
                    return true
                }
                for accessorBody in [property.getter?.body, property.setter?.body] {
                    guard let accessorBody else { continue }
                    if accessorBodyRootExprs(accessorBody).contains(where: {
                        containsImplicitReceiverReference(in: $0, ast: ast)
                    }) {
                        return true
                    }
                }
            }
            return initBlocks.contains { initBlock in
                accessorBodyRootExprs(initBlock).contains {
                    containsImplicitReceiverReference(in: $0, ast: ast)
                }
            }

        case let .call(calleeExpr, _, args, _):
            if containsImplicitReceiverReference(in: calleeExpr, ast: ast) {
                return true
            }
            return args.contains { containsImplicitReceiverReference(in: $0.expr, ast: ast) }

        case let .memberCall(receiverExpr, _, _, args, _),
             let .safeMemberCall(receiverExpr, _, _, args, _):
            if containsImplicitReceiverReference(in: receiverExpr, ast: ast) {
                return true
            }
            return args.contains { containsImplicitReceiverReference(in: $0.expr, ast: ast) }

        case let .isCheck(operandExpr, _, _, _),
             let .asCast(operandExpr, _, _, _):
            return containsImplicitReceiverReference(in: operandExpr, ast: ast)

        case let .callableRef(receiverExpr, _, _):
            guard let receiverExpr else {
                return false
            }
            return containsImplicitReceiverReference(in: receiverExpr, ast: ast)

        case let .destructuringDecl(_, _, initializer, _):
            return containsImplicitReceiverReference(in: initializer, ast: ast)

        default:
            return visitCaptureChildren(of: expr) { child in
                containsImplicitReceiverReference(in: child, ast: ast)
            }
        }
    }

    /// Visits ordinary expression children in capture order. A true visitor
    /// result stops traversal; the collector returns false to visit every child.
    // swiftlint:disable:next cyclomatic_complexity
    private func visitCaptureChildren(of expr: Expr, visit: (ExprID) -> Bool) -> Bool {
        switch expr {
        // These routes have caller-specific capture or receiver semantics.
        // Both callers handle them before invoking this visitor.
        case .thisRef, .superRef, .nullLiteral, .intLiteral, .longLiteral,
             .uintLiteral, .ulongLiteral, .floatLiteral, .doubleLiteral,
             .charLiteral, .boolLiteral, .stringLiteral, .nameRef, .breakExpr,
             .continueExpr, .objectLiteral, .localNominalDecl, .call,
             .memberCall, .safeMemberCall, .isCheck, .asCast, .callableRef,
             .destructuringDecl:
            return false

        case let .stringTemplate(parts, _):
            for part in parts {
                guard case let .expression(nestedExprID) = part else {
                    continue
                }
                if visit(nestedExprID) {
                    return true
                }
            }
            return false

        case let .forExpr(_, iterableExpr, bodyExpr, _, _):
            return visit(iterableExpr)
                || visit(bodyExpr)

        case let .whileExpr(conditionExpr, bodyExpr, _, _):
            return visit(conditionExpr)
                || visit(bodyExpr)

        case let .doWhileExpr(bodyExpr, conditionExpr, _, _):
            return visit(bodyExpr)
                || visit(conditionExpr)

        case let .localDecl(_, _, _, initializer, _, _, _):
            guard let initializer else {
                return false
            }
            return visit(initializer)

        case let .localAssign(_, valueExpr, _):
            return visit(valueExpr)

        case let .indexedAssign(receiverExpr, indices, valueExpr, _):
            if visit(receiverExpr) { return true }
            for idx in indices where visit(idx) {
                return true
            }
            return visit(valueExpr)

        case let .indexedAccess(receiverExpr, indices, _):
            if visit(receiverExpr) { return true }
            return indices.contains { visit($0) }

        case let .binary(_, lhsExpr, rhsExpr, _):
            return visit(lhsExpr)
                || visit(rhsExpr)

        case let .whenExpr(subjectExpr, branches, elseExpr, _):
            if let subjectExpr,
               visit(subjectExpr)
            {
                return true
            }
            for branch in branches {
                for condition in branch.conditions where visit(condition) {
                    return true
                }
                if let guardExpr = branch.guard_,
                   visit(guardExpr)
                {
                    return true
                }
                if visit(branch.body) {
                    return true
                }
            }
            if let elseExpr,
               visit(elseExpr)
            {
                return true
            }
            return false

        case let .returnExpr(value, _, _):
            guard let value else {
                return false
            }
            return visit(value)

        case let .ifExpr(conditionExpr, thenExpr, elseExpr, _):
            if visit(conditionExpr)
                || visit(thenExpr)
            {
                return true
            }
            if let elseExpr {
                return visit(elseExpr)
            }
            return false

        case let .tryExpr(bodyExpr, catchClauses, finallyExpr, _):
            if visit(bodyExpr) {
                return true
            }
            for catchClause in catchClauses where visit(catchClause.body) {
                return true
            }
            if let finallyExpr {
                return visit(finallyExpr)
            }
            return false

        case let .unaryExpr(_, operandExpr, _),
             let .nullAssert(operandExpr, _),
             let .compoundAssign(_, _, operandExpr, _),
             let .throwExpr(operandExpr, _):
            return visit(operandExpr)

        case let .indexedCompoundAssign(_, receiverExpr, indices, valueExpr, _):
            if visit(receiverExpr) { return true }
            for idx in indices where visit(idx) {
                return true
            }
            return visit(valueExpr)

        case let .lambdaLiteral(_, bodyExpr, _, _):
            return visit(bodyExpr)

        case let .localFunDecl(_, _, valueParams, _, functionBody, _, _, _, _):
            if valueParams.contains(where: {
                $0.defaultValue.map { visit($0) } ?? false
            }) {
                return true
            }
            switch functionBody {
            case let .block(exprIDs, _):
                return exprIDs.contains { visit($0) }
            case let .expr(nestedExprID, _):
                return visit(nestedExprID)
            case .unit:
                return false
            }

        case let .blockExpr(statements, trailingExpr, _):
            if statements.contains(where: { visit($0) }) {
                return true
            }
            if let trailingExpr {
                return visit(trailingExpr)
            }
            return false

        case let .inExpr(lhsExpr, rhsExpr, _),
             let .notInExpr(lhsExpr, rhsExpr, _):
            return visit(lhsExpr)
                || visit(rhsExpr)

        case let .forDestructuringExpr(_, iterable, body, _, _):
            return visit(iterable)
                || visit(body)

        case let .memberAssign(receiverExpr, _, valueExpr, _),
             let .safeMemberAssign(receiverExpr, _, valueExpr, _):
            return visit(receiverExpr)
                || visit(valueExpr)

        case let .memberCompoundAssign(_, receiverExpr, _, valueExpr, _):
            return visit(receiverExpr)
                || visit(valueExpr)
        }
    }
}
