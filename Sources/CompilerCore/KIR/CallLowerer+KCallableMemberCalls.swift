
extension CallLowerer {

    private func isKFunctionFamilyInterfaceName(_ resolvedName: String) -> Bool {
        if resolvedName == "KFunction" {
            return true
        }
        for prefix in ["KFunction", "KSuspendFunction"] where resolvedName.hasPrefix(prefix) {
            return Int(resolvedName.dropFirst(prefix.count)) != nil
        }
        return false
    }

    private func isKCallableReceiverType(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        let nonNullType = sema.types.makeNonNullable(receiverType)
        if case let .functionType(functionType) = sema.types.kind(of: nonNullType) {
            return functionType.isCallableReference
        }
        guard let (_, symbol) = resolveClassTypeSymbol(nonNullType, sema: sema),
              symbol.fqName.count == 3,
              symbol.fqName[0] == interner.intern("kotlin"),
              symbol.fqName[1] == interner.intern("reflect") else {
            return false
        }
        let resolvedName = interner.resolve(symbol.name)
        return resolvedName == "KCallable"
            || isKFunctionFamilyInterfaceName(resolvedName)
            || resolvedName == "KProperty"
            || resolvedName == "KProperty0"
            || resolvedName == "KProperty1"
            || resolvedName == "KProperty2"
            || resolvedName == "KMutableProperty"
            || resolvedName == "KMutableProperty0"
            || resolvedName == "KMutableProperty1"
            || resolvedName == "KMutableProperty2"
    }

    private func lowerReflectiveMemberRead(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        runtimeCallee: @autoclosure () -> String,
        fallbackType: @autoclosure () -> TypeID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let receiverID = driver.exprLowerer.lowerExpr(
            receiverExpr, ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )

        let resultType = sema.bindings.exprTypes[exprID] ?? fallbackType()
        let result = arena.appendTemporary(type: resultType)
        emitNonThrowingCall(
            callee: interner.intern(runtimeCallee()),
            arg: receiverID,
            result: result,
            into: &instructions
        )
        return result
    }

    func tryLowerKPropertyMemberAccess(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        let calleeStr = interner.resolve(calleeName)
        guard ["name", "returnType", "parameters", "typeParameters", "visibility", "isFinal", "isOpen", "isAbstract", "isSuspend", "annotations"].contains(calleeStr) else { return nil }
        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        if case .functionType = sema.types.kind(of: sema.types.makeNonNullable(receiverType)),
           let property = sema.bindings.identifierSymbol(for: exprID),
           let propertyType = sema.symbols.propertyType(for: property) {
            let receiver = driver.exprLowerer.lowerExpr(
                receiverExpr, ast: ast, sema: sema, arena: arena, interner: interner,
                propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions
            )
            return tryLowerInterfaceItablePropertyGetterRead(
                propertySymbol: property, loweredReceiverID: receiver, resultType: propertyType,
                sema: sema, arena: arena, interner: interner, instructions: &instructions
            )
        }
        // This nominal bootstrap bridge owns only name and returnType.
        // Other reflective metadata belongs to the selected interface getter
        // or the existing KFunction member-specific runtime route below.
        guard calleeStr == "name" || calleeStr == "returnType" else { return nil }
        guard isKCallableReceiverType(receiverType, sema: sema, interner: interner) else { return nil }
        guard let propertySymbol = sema.bindings.identifierSymbol(for: exprID),
              !sema.symbols.isSourceBackedSymbol(propertySymbol)
        else {
            return nil
        }

        return lowerReflectiveMemberRead(
            exprID,
            receiverExpr: receiverExpr,
            runtimeCallee: calleeStr == "name" ? "__kk_kcallable_get_name" : "__kk_kcallable_get_return_type",
            fallbackType: calleeStr == "name" ? sema.types.stringType : sema.types.anyType,
            ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }

    func tryLowerKCallableNameAccess(
        propertySymbol: SymbolID?,
        receiverType: TypeID,
        receiverID: KIRExprID,
        result: KIRExprID,
        calleeName: InternedString,
        sema: SemaModule,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> Bool {
        let memberName = interner.resolve(calleeName)
        guard (memberName == "name" || memberName == "returnType"),
              let propertySymbol,
              !sema.symbols.isSourceBackedSymbol(propertySymbol),
              isKCallableReceiverType(receiverType, sema: sema, interner: interner)
        else {
            return false
        }
        emitNonThrowingCall(
            callee: interner.intern(
                memberName == "name" ? "__kk_kcallable_get_name" : "__kk_kcallable_get_return_type"
            ),
            arg: receiverID,
            result: result,
            into: &instructions
        )
        return true
    }

    private func isKFunctionReceiverType(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        let nonNullType = sema.types.makeNonNullable(receiverType)
        if let (_, symbol) = resolveClassTypeSymbol(nonNullType, sema: sema)
        {
            guard symbol.fqName.count == 3,
                  symbol.fqName[0] == interner.intern("kotlin"),
                  symbol.fqName[1] == interner.intern("reflect") else { return false }
            let resolvedName = interner.resolve(symbol.name)
            return isKFunctionFamilyInterfaceName(resolvedName)
                || resolvedName == "KCallable"
        }
        if case let .functionType(functionType) = sema.types.kind(of: nonNullType) {
            return functionType.isCallableReference
        }
        return false
    }

    private static let kFunctionMemberMap: [String: String] = [
        "name": "__kk_kcallable_get_name",
        "returnType": "__kk_kcallable_get_return_type",
        "parameters": "__kk_kfunction_get_parameters",
        "valueParameters": "__kk_kfunction_get_value_parameters",
        "isSuspend": "__kk_kfunction_is_suspend",
        "isInline": "__kk_kfunction_is_inline",
        "isOperator": "__kk_kfunction_is_operator",
        "isInfix": "__kk_kfunction_is_infix",
        "isExternal": "__kk_kfunction_is_external",
        "type": "__kk_kfunction_get_type",
    ]

    func tryLowerKFunctionMemberAccess(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        let calleeStr = interner.resolve(calleeName)
        guard let runtimeFunc = Self.kFunctionMemberMap[calleeStr] else { return nil }
        // This map describes reflective property access, never a real
        // selected source function sharing the property name.
        if let selected = sema.bindings.callBindings[exprID]?.chosenCallee,
           sema.symbols.symbol(selected)?.kind == .function,
           sema.symbols.isSourceBackedSymbol(selected),
           !sema.symbols.isSyntheticStubSymbol(selected) {
            return nil
        }
        if let propertySymbol = sema.bindings.identifierSymbol(for: exprID),
           sema.symbols.isSourceBackedSymbol(propertySymbol)
        {
            return nil
        }

        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        guard isKFunctionReceiverType(receiverType, sema: sema, interner: interner) else { return nil }

        return lowerReflectiveMemberRead(
            exprID,
            receiverExpr: receiverExpr,
            runtimeCallee: runtimeFunc,
            fallbackType: sema.types.anyType,
            ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }

    private static let kParameterMemberMap: [String: String] = [
        "index": "__kk_kparameter_get_index",
        "type": "__kk_kparameter_get_type",
        "isOptional": "__kk_kparameter_is_optional",
        "isVararg": "__kk_kparameter_is_vararg",
        "kind": "__kk_kparameter_get_kind",
    ]

    func tryLowerKParameterMemberAccess(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        let calleeStr = interner.resolve(calleeName)
        guard let runtimeFunc = Self.kParameterMemberMap[calleeStr] else { return nil }

        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        // Ordinary properties on a user class named KParameter are not
        // reflective parameter metadata. Require the selected declaration
        // to belong to the Kotlin reflection interface.
        let parameterOwner = ["kotlin", "reflect", "KParameter"].map(interner.intern)
        guard let (_, receiverSymbol) = resolveClassTypeSymbol(
                  sema.types.makeNonNullable(receiverType), sema: sema
              ),
              receiverSymbol.fqName == parameterOwner,
              let propertySymbol = sema.bindings.identifierSymbol(for: exprID),
              sema.symbols.symbol(propertySymbol)?.fqName == parameterOwner + [calleeName]
        else { return nil }

        return lowerReflectiveMemberRead(
            exprID,
            receiverExpr: receiverExpr,
            runtimeCallee: runtimeFunc,
            fallbackType: sema.types.anyType,
            ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }

    func tryLowerKFunctionCallInvocation(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        let calleeStr = interner.resolve(calleeName)
        guard calleeStr == "call" || calleeStr == "callBy" else { return nil }

        // Function values can also have ordinary extensions named call or
        // callBy. Lower only the selected reflective declaration here.
        let callBinding = sema.bindings.callBinding(for: exprID)
        guard let selected = callBinding?.chosenCallee ?? sema.bindings.identifierSymbols[exprID],
              sema.symbols.symbol(selected)?.fqName
                == ["kotlin", "reflect", "KCallable"].map(interner.intern) + [calleeName]
        else { return nil }

        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        guard case .functionType = sema.types.kind(of: sema.types.makeNonNullable(receiverType)) else { return nil }

        let receiverID = driver.exprLowerer.lowerExpr(
            receiverExpr, ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )

        if calleeStr == "callBy", let arg = args.first {
            let map = driver.exprLowerer.lowerExpr(arg.expr, ast: ast, sema: sema, arena: arena, interner: interner,
                                                propertyConstantInitializers: propertyConstantInitializers, instructions: &instructions)
            let result = arena.appendTemporary(type: sema.types.anyType)
            instructions.append(.call(callee: interner.intern("__kk_kcallable_call_by"), arguments: [receiverID, map],
                                      result: result, canThrow: true))
            let typed = arena.appendTemporary(type: sema.bindings.exprTypes[exprID])
            instructions.append(.copy(from: result, to: typed))
            return typed
        }

        var argExprs: [KIRExprID] = []
        let spreadFlags = sema.symbols.functionSignature(for: selected).flatMap { signature in
            callBinding?.spreadFlags(for: args, signature: signature)
        } ?? args.map(\.isSpread)
        for (index, arg) in args.enumerated() {
            let argExpr = driver.exprLowerer.lowerExpr(
                arg.expr, ast: ast, sema: sema, arena: arena, interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            let boxedArg = spreadFlags[index] ? argExpr : boxValueForAnySlot(
                argExpr, sourceType: sema.bindings.exprTypes[arg.expr] ?? sema.types.anyType, types: sema.types,
                symbols: sema.symbols, interner: interner, arena: arena, requireNonNull: true, sema: sema, into: &instructions
            )
            // Boxing can leave an ordinary object handle in the original
            // local slot. Packing follows all evaluations, so save that handle
            // before a later argument can reassign the local.
            if calleeStr == "call",
               index + 1 < args.count,
               !sema.symbols.isRecordingOverloadReads,
               boxedArg == argExpr,
               args.allSatisfy({ $0.label == nil && !$0.isSpread }),
               spreadFlags.allSatisfy({ !$0 }),
               case let .functionType(function) = sema.types.kind(of: receiverType),
               function.isCallableReference,
               function.nullability == .nonNull,
               !function.isSuspend,
               function.contextReceivers.isEmpty,
               let callBinding,
               callBinding.chosenCallee == selected,
               callBinding.parameterMapping[index] == 0,
               callBinding.contextParameterArgumentMapping.isEmpty,
               callBinding.contextParameterReceiverSymbols.isEmpty,
               callBinding.boundContextParameterTypes.isEmpty,
               callBinding.dispatchReceiverSymbol == nil,
               sema.symbols.functionSignature(for: selected)?.valueParameterIsVararg == [true],
               needsEvaluationOrderFreeze(arg.expr, ast: ast, sema: sema),
               anyExpressionMayMutateState(args.dropFirst(index + 1).lazy.map(\.expr), ast: ast),
               let localSymbol = sema.bindings.identifierSymbol(for: arg.expr),
               driver.ctx.localValue(for: localSymbol) == argExpr,
               let argumentType = sema.bindings.exprTypes[arg.expr],
               driver.ctx.localDeclaredType(for: localSymbol) == argumentType,
               arena.exprType(argExpr) == argumentType,
               case let .classType(nominal) = sema.types.kind(of: argumentType),
               nominal.nullability == .nonNull,
               nominal.args.isEmpty,
               let declaration = sema.symbols.symbol(nominal.classSymbol),
               declaration.kind == .class,
               !declaration.flags.contains(.valueType),
               driver.ctx.callableValueInfo(for: argExpr) == nil,
               arena.callableValueInfo(for: argExpr) == nil,
               arena.platformNullAssertMessages[argExpr] == nil,
               !driver.ctx.runtimeCoroutineScopeReceiverExprIDs.contains(argExpr)
            {
                argExprs.append(freezeEvaluationOrderOperand(argExpr, arena: arena, instructions: &instructions))
            } else {
                argExprs.append(boxedArg)
            }
        }

        let list = driver.callSupportLowerer.packVarargArguments(
            argIndices: Array(argExprs.indices), providedArguments: argExprs, spreadFlags: spreadFlags,
            boxPrimitiveElements: false, arena: arena, interner: interner,
            intType: sema.types.intType, anyType: sema.types.anyType, types: sema.types, symbols: sema.symbols,
            instructions: &instructions
        )
        let raw = arena.appendTemporary(type: sema.types.anyType)
        instructions.append(.call(callee: interner.intern("__kk_kcallable_call"), arguments: [receiverID, list],
                                  result: raw, canThrow: true))
        let typed = arena.appendTemporary(type: sema.bindings.exprTypes[exprID])
        instructions.append(.copy(from: raw, to: typed))
        return typed

    }

    func tryLowerContextualKProperty1GetInvocation(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard interner.resolve(calleeName) == "get",
              args.count == 1,
              !args[0].isSpread,
              let (_, receiverSymbol) = resolveClassTypeSymbol(
                  sema.types.makeNonNullable(sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType),
                  sema: sema
              ),
              ["KProperty1", "KMutableProperty1"].contains(interner.resolve(receiverSymbol.name)),
              let (propertySymbol, referenceExpr) = staticallyReferencedProperty(
                  from: receiverExpr,
                  ast: ast,
                  sema: sema
              ),
              sema.bindings.callableReferenceBinding(for: referenceExpr)?.boundContextParameterTypes.isEmpty ?? true
        else {
            return nil
        }

        let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
        guard let signature = sema.symbols.functionSignature(for: getterSymbol),
              !signature.contextParameterTypes.isEmpty,
              signature.typeParameterSymbols.isEmpty,
              sema.symbols.memberExtensionOwnerSymbol(for: getterSymbol) == nil,
              sema.symbols.parentSymbol(for: propertySymbol).flatMap({ sema.symbols.symbol($0)?.kind }) != .interface
        else {
            return nil
        }

        let contextArguments = contextArgumentValues(
            for: signature,
            callExprID: exprID,
            callBinding: nil,
            sema: sema,
            arena: arena
        )
        guard contextArguments.count == signature.contextParameterTypes.count else { return nil }

        _ = driver.exprLowerer.lowerExpr(
            receiverExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        let propertyReceiver = driver.exprLowerer.lowerExpr(
            args[0].expr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )

        let resultType = sema.bindings.exprTypes[exprID] ?? sema.types.anyType
        let result = arena.appendTemporary(type: resultType)
        if let (accessorSymbol, dispatch) = resolvePropertyAccessorVirtualDispatch(
            propertySymbol: propertySymbol,
            accessorKind: .getter,
            sema: sema
        ) {
            instructions.append(.virtualCall(
                symbol: accessorSymbol,
                callee: interner.intern("get"),
                receiver: propertyReceiver,
                arguments: contextArguments,
                result: result,
                canThrow: false,
                dispatch: dispatch
            ))
        } else {
            instructions.append(.call(
                symbol: getterSymbol,
                callee: interner.intern("get"),
                arguments: [propertyReceiver] + contextArguments,
                result: result,
                canThrow: false
            ))
        }
        return result
    }

    private func staticallyReferencedProperty(
        from receiverExpr: ExprID,
        ast: ASTModule,
        sema: SemaModule
    ) -> (symbol: SymbolID, referenceExpr: ExprID)? {
        var visited: Set<SymbolID> = []

        func referenceExpression(from expression: ExprID) -> ExprID? {
            if sema.bindings.callableRefKind(for: expression) == .propertyRef,
               sema.bindings.isUnboundCallableRef(expression)
            {
                return expression
            }
            guard case .nameRef = ast.arena.expr(expression),
                  let valueSymbol = sema.bindings.identifierSymbol(for: expression),
                  visited.insert(valueSymbol).inserted,
                  let valueInfo = sema.symbols.symbol(valueSymbol)
            else {
                return nil
            }

            switch valueInfo.kind {
            case .property:
                for (index, declaration) in ast.arena.decls.enumerated() {
                    let declarationID = DeclID(rawValue: Int32(index))
                    guard sema.bindings.declSymbol(for: declarationID) == valueSymbol,
                          case let .propertyDecl(property) = declaration,
                          !property.isVar,
                          property.getter == nil,
                          property.delegateExpression == nil,
                          let initializer = property.initializer
                    else {
                        continue
                    }
                    return referenceExpression(from: initializer)
                }
            case .local:
                for (index, declaration) in ast.arena.exprs.enumerated() {
                    let declarationID = ExprID(rawValue: Int32(index))
                    guard sema.bindings.identifierSymbol(for: declarationID) == valueSymbol,
                          case let .localDecl(_, isMutable, _, initializer, isDelegated, _, _) = declaration,
                          !isMutable,
                          !isDelegated,
                          let initializer
                    else {
                        continue
                    }
                    return referenceExpression(from: initializer)
                }
            default:
                break
            }
            return nil
        }

        guard let referenceExpr = referenceExpression(from: receiverExpr),
              case let .symbol(propertySymbol)? = sema.bindings.callableTarget(for: referenceExpr),
              sema.symbols.symbol(propertySymbol)?.kind == .property
        else {
            return nil
        }
        return (propertySymbol, referenceExpr)
    }

    private func isKotlinReflectionInterface(_ symbol: SemanticSymbol, interner: StringInterner) -> Bool {
        symbol.kind == .interface
            && symbol.fqName == [interner.intern("kotlin"), interner.intern("reflect"), symbol.name]
    }

    private func prepareKPropertyReflectionTarget(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        allowedNames: @autoclosure () -> [String],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> (receiver: KIRExprID, interfaceTypeIDExpr: KIRExprID, methodSlotExpr: KIRExprID)? {
        let receiverType = sema.types.makeNonNullable(
            sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        )
        // The raw ABI performs interface-table dispatch. A user class with
        // the same short name or a differently selected method is ordinary.
        guard let (_, receiverSymbol) = resolveClassTypeSymbol(receiverType, sema: sema),
              isKotlinReflectionInterface(receiverSymbol, interner: interner),
              allowedNames().contains(interner.resolve(receiverSymbol.name)),
              let selectedSymbol = sema.bindings.callBindings[exprID]?.chosenCallee,
              let interfaceSymbol = sema.symbols.parentSymbol(for: selectedSymbol),
              let interfaceDecl = sema.symbols.symbol(interfaceSymbol),
              isKotlinReflectionInterface(interfaceDecl, interner: interner),
              let methodSlot = sema.symbols.nominalLayout(for: interfaceSymbol)?.vtableSlots[selectedSymbol]
        else {
            return nil
        }

        let receiver = driver.exprLowerer.lowerExpr(
            receiverExpr,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
        let interfaceTypeID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: interfaceSymbol,
            sema: sema,
            interner: interner
        )
        let interfaceTypeIDExpr = arena.appendExpr(.intLiteral(interfaceTypeID), type: sema.types.intType)
        instructions.append(.constValue(result: interfaceTypeIDExpr, value: .intLiteral(interfaceTypeID)))
        let methodSlotExpr = arena.appendExpr(.intLiteral(Int64(methodSlot)), type: sema.types.intType)
        instructions.append(.constValue(result: methodSlotExpr, value: .intLiteral(Int64(methodSlot))))
        return (receiver, interfaceTypeIDExpr, methodSlotExpr)
    }

    private func emitKPropertyReflectionCall(
        _ callee: String,
        arguments: @autoclosure () -> [KIRExprID],
        exprID: ExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let rawResult = arena.appendTemporary(type: sema.types.anyType)
        instructions.append(.call(
            callee: interner.intern(callee),
            arguments: arguments(),
            result: rawResult,
            canThrow: true
        ))
        let typedResult = arena.appendTemporary(type: sema.bindings.exprTypes[exprID] ?? sema.types.anyType)
        instructions.append(.copy(from: rawResult, to: typedResult))
        return typedResult
    }

    func tryLowerKProperty0GetInvocation(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard interner.resolve(calleeName) == "get", args.isEmpty else { return nil }
        guard let (receiver, interfaceTypeIDExpr, methodSlotExpr) = prepareKPropertyReflectionTarget(
            exprID, receiverExpr: receiverExpr,
            allowedNames: ["KProperty0", "KMutableProperty0"],
            ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) else { return nil }
        return emitKPropertyReflectionCall(
            "__kk_kproperty0_get",
            arguments: [receiver, interfaceTypeIDExpr, methodSlotExpr],
            exprID: exprID, sema: sema, arena: arena, interner: interner,
            instructions: &instructions
        )
    }

    func tryLowerKPropertyGetDelegateInvocation(
        _ exprID: ExprID,
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard interner.resolve(calleeName) == "getDelegate",
              args.count <= 2,
              args.allSatisfy({ !$0.isSpread })
        else { return nil }
        guard let (receiver, interfaceTypeIDExpr, methodSlotExpr) = prepareKPropertyReflectionTarget(
            exprID, receiverExpr: receiverExpr,
            allowedNames: ["KProperty0", "KMutableProperty0", "KProperty1", "KMutableProperty1",
                           "KProperty2", "KMutableProperty2"],
            ast: ast, sema: sema, arena: arena, interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        ) else { return nil }
        var forwardedArgs: [KIRExprID] = []
        for arg in args {
            let lowered = driver.exprLowerer.lowerExpr(
                arg.expr,
                ast: ast,
                sema: sema,
                arena: arena,
                interner: interner,
                propertyConstantInitializers: propertyConstantInitializers,
                instructions: &instructions
            )
            forwardedArgs.append(boxValueForAnySlot(
                lowered,
                sourceType: sema.bindings.exprTypes[arg.expr] ?? sema.types.anyType,
                types: sema.types,
                symbols: sema.symbols,
                interner: interner,
                arena: arena,
                requireNonNull: false,
                sema: sema,
                into: &instructions
            ))
        }
        while forwardedArgs.count < 2 {
            let placeholder = arena.appendExpr(.intLiteral(0), type: sema.types.intType)
            instructions.append(.constValue(result: placeholder, value: .intLiteral(0)))
            forwardedArgs.append(placeholder)
        }
        let arityExpr = arena.appendExpr(.intLiteral(Int64(args.count)), type: sema.types.intType)
        instructions.append(.constValue(result: arityExpr, value: .intLiteral(Int64(args.count))))
        return emitKPropertyReflectionCall(
            "__kk_kproperty_get_delegate",
            arguments: [receiver, interfaceTypeIDExpr, methodSlotExpr, forwardedArgs[0], forwardedArgs[1], arityExpr],
            exprID: exprID, sema: sema, arena: arena, interner: interner,
            instructions: &instructions
        )
    }
}
