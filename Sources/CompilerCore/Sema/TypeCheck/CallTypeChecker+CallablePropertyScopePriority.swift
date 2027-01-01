extension CallTypeChecker {
    func callableInvocationScopePriority(_ candidate: SymbolID, named name: InternedString, ctx: TypeInferenceContext) -> Int {
        let symbols = ctx.sema.symbols
        guard let symbol = symbols.symbol(candidate) else { return 0 }
        let container = symbol.fqName.dropLast()
        var file: ASTFile?
        return requireLeanResult(LeanParser.callableInvocationScopePriority(isLocal: symbol.flags.contains(.localFunction)) { query, index in
            switch query {
            case .hasNominalOwner:
                guard let owner = symbols.parentSymbol(for: candidate),
                      let ownerSymbol = symbols.symbol(owner),
                      ownerSymbol.kind == .class || ownerSymbol.kind == .interface || ownerSymbol.kind == .object
                else { return 0 }
                return container.elementsEqual(ownerSymbol.fqName) ? 1 : 0
            case .isMemberExtension:
                return symbols.extensionPropertyReceiverType(for: candidate) != nil
                    || symbols.memberExtensionOwnerSymbol(for: candidate) != nil ? 1 : 0
            case .importCount:
                file = ctx.currentASTFile
                return file.map { UInt($0.imports.count) + 1 } ?? 0
            case .namedImport:
                guard let declaration = file?.imports[index], !declaration.isWildcard, declaration.path == symbol.fqName else {
                    return LeanParser.NamedCallableImport.unrelated.rawValue
                }
                guard let alias = declaration.alias else { return LeanParser.NamedCallableImport.unaliased.rawValue }
                return (alias == name ? LeanParser.NamedCallableImport.matchingAlias : .differentAlias).rawValue
            case .isSamePackage:
                return file.map { container.elementsEqual($0.packageFQName) } == true ? 1 : 0
            case .hasWildcardImport:
                return file?.imports.contains { $0.isWildcard && container.elementsEqual($0.path) } == true ? 1 : 0
            }
        })
    }

    func callablePropertyAcceptsArgumentShape(
        _ property: SymbolID,
        request: MemberCallInferenceRequest,
        argTypes: [TypeID],
        receiverType: TypeID,
        typeOverride: TypeID? = nil,
        locals: LocalBindings
    ) -> Bool {
        guard var type = typeOverride ?? request.sema.symbols.propertyType(for: property) else { return false }
        if typeOverride == nil,
           let owner = request.sema.symbols.parentSymbol(for: property),
           let info = request.sema.symbols.symbol(owner),
           info.kind == .class || info.kind == .interface || info.kind == .object {
            let ownerType = request.sema.types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
            if let dispatch = request.ctx.implicitReceiverMemberLookupEntries().map(\.type).first(where: {
                if request.sema.types.isSubtype($0, ownerType) { return true }
                guard case let .classType(receiver) = request.sema.types.kind(of: request.sema.types.makeNonNullable($0)) else { return false }
                return request.sema.types.isNominalSubtypeSymbol(receiver.classSymbol, of: owner)
            }) {
                type = driver.helpers.resolveMemberPropertyType(type, receiverType: dispatch, ownerSymbol: owner, sema: request.sema)
            }
        }
        if typeOverride == nil,
           let getter = request.sema.symbols.extensionPropertyGetterAccessor(for: property),
           let signature = request.sema.symbols.functionSignature(for: getter),
           !signature.typeParameterSymbols.isEmpty {
            let resolution = request.ctx.resolver.resolveCall(
                candidates: [getter],
                call: CallExpr(range: request.range, calleeName: request.calleeName, args: [],
                               dispatchReceiverTypes: request.ctx.implicitReceiverMemberLookupEntries().map(\.type)),
                expectedType: nil, implicitReceiverType: receiverType,
                ctx: request.ctx.sema
            )
            guard resolution.chosenCallee != nil else { return false }
            type = request.sema.types.substituteTypeParameters(
                in: type, substitution: resolution.substitutedTypeArguments,
                typeVarBySymbol: request.sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            )
        }
        guard case let .functionType(function) = request.sema.types.kind(of: type) else {
            return nominalCallablePropertyAcceptsArgumentShape(type, request: request, argTypes: argTypes, locals: locals)
        }
        let isExtension = request.sema.symbols.extensionPropertyReceiverType(for: property) != nil
        return callableValueAcceptsArgumentShape(
            function, site: isExtension ? .extensionProperty : .memberProperty,
            request: request, argTypes: argTypes, locals: locals
        ) {
            guard let functionReceiver = function.receiver else { return false }
            return request.sema.types.isSubtype(request.sema.types.makeNonNullable(receiverType), functionReceiver)
        }
    }

    func callableValueAcceptsArgumentShape(
        _ function: FunctionType,
        site: LeanParser.FunctionCallableSite,
        request: MemberCallInferenceRequest,
        argTypes: [TypeID],
        locals: LocalBindings,
        dispatchMatches: () -> Bool = { false }
    ) -> Bool {
        callableValueAcceptsArgumentShape(
            function, site: site, args: request.args, hasTypeArguments: !request.explicitTypeArgs.isEmpty,
            argTypes: argTypes, locals: locals, ctx: request.ctx, dispatchMatches: dispatchMatches
        )
    }

    func callableValueAcceptsArgumentShape(
        _ function: FunctionType,
        site: LeanParser.FunctionCallableSite,
        args: [CallArgument],
        hasTypeArguments: Bool,
        argTypes: [TypeID],
        locals: LocalBindings,
        ctx: TypeInferenceContext,
        dispatchMatches: () -> Bool = { false }
    ) -> Bool {
        LeanParser.functionCallableAcceptsArgumentShape(
            site: site, hasReceiver: function.receiver != nil, isNonNull: function.nullability == .nonNull,
            hasTypeArguments: hasTypeArguments, hasLabels: args.contains { $0.label != nil },
            hasSpread: args.contains { $0.isSpread }, parameterCount: function.params.count,
            inferredCount: argTypes.count, argumentCount: args.count,
            dispatchMatches: dispatchMatches
        ) { index, receiverIsExplicit in
            let parameter: TypeID
            if receiverIsExplicit, index == 0 {
                parameter = requireLeanResult(function.receiver)
            } else {
                parameter = function.params[index - (receiverIsExplicit ? 1 : 0)]
            }
            let expression = args[index].expr
            let types = ctx.sema.types
            switch ctx.ast.arena.expr(expression) {
            case let .lambdaLiteral(params, _, _, _):
                if let callback = callableArgumentFunctionType(parameter, ctx: ctx) {
                    return .lambdaArity(actual: params.count, expected: callback.params.count)
                }
                if case .typeParam = types.kind(of: parameter) { return .typeParameter }
                return callableArgumentAcceptsUnknownArity(parameter, isReference: false, ctx: ctx)
                    ? .acceptsUnknownLambdaArity : .incompatible
            case .callableRef:
                return callableReferenceAcceptsArgumentType(expression, parameter: parameter, ctx: ctx, locals: locals)
                    ? .compatibleCallableReference : .incompatible
            default:
                if case .typeParam = types.kind(of: parameter) { return .typeParameter }
                if types.isSubtype(argTypes[index], parameter) { return .subtype }
                guard let primitive = types.primitiveTypeForIntegerLiteralContext(parameter) else { return .incompatible }
                let literal = integerLiteralValues(expression, ast: ctx.ast)
                if let value = literal.signed { return .signedIntegerLiteral(value, parameter: primitive) }
                if let value = literal.unsigned { return .unsignedIntegerLiteral(value, parameter: primitive) }
                return .incompatible
            }
        }
    }

    func callableArgumentFunctionType(_ type: TypeID, ctx: TypeInferenceContext) -> FunctionType? {
        if case let .functionType(function) = ctx.sema.types.kind(of: type) { return function }
        return ctx.sema.types.nominalFunctionType(for: type)
            ?? driver.helpers.samFunctionType(for: type, sema: ctx.sema)
    }

    func callableArgumentAcceptsUnknownArity(_ type: TypeID, isReference: Bool, ctx: TypeInferenceContext) -> Bool {
        let placeholder = ctx.sema.types.make(.functionType(FunctionType(
            params: [], returnType: ctx.sema.types.nothingType,
            isSuspend: false, isCallableReference: isReference, nullability: .nonNull
        )))
        return ctx.sema.types.isSubtype(placeholder, type)
    }

    func callableReferenceAcceptsArgumentType(
        _ expression: ExprID, parameter: TypeID, ctx: TypeInferenceContext, locals: LocalBindings,
        requireConcreteFunctionTargetProof: Bool = false
    ) -> Bool {
        let sema = ctx.sema
        if parameter == sema.types.anyType || parameter == sema.types.nullableAnyType { return true }
        if case .typeParam = sema.types.kind(of: parameter) { return true }
        let expected = callableArgumentFunctionType(parameter, ctx: ctx)
        guard expected != nil || callableArgumentAcceptsUnknownArity(parameter, isReference: true, ctx: ctx) else { return false }
        guard case let .callableRef(receiver, member, _) = ctx.ast.arena.expr(expression) else { return true }
        if requireConcreteFunctionTargetProof {
            // A failed function probe is not evidence against a property,
            // constructor or implicit-receiver alternative. Only reject a
            // scope tier when the reference's concrete function targets are
            // available without contextual inference.
            guard let expected, !expected.isSuspend, expected.contextReceivers.isEmpty,
                  expected.receiver == nil, expected.returnType != sema.types.unitType,
                  ctx.implicitReceiverMemberLookupEntries().isEmpty,
                  ctx.scope.lookupMergingChain(member).allSatisfy({
                      sema.symbols.symbol($0)?.kind == .function
                  })
            else { return true }
            if let receiver {
                guard case let .nameRef(name, _) = ctx.ast.arena.expr(receiver),
                      let local = locals[name], local.isInitialized, !local.isMutable,
                      !locals.delegatedLocalSymbols.contains(local.symbol),
                      case .classType = sema.types.kind(of: local.type),
                      sema.types.nullability(of: local.type) == .nonNull,
                      !sema.types.typeContainsAnyTypeParam(local.type),
                      driver.helpers.lookupMemberProperty(
                          named: member, receiverType: local.type, sema: sema, lexicalContext: ctx
                      ) == nil,
                      driver.helpers.collectInnerClassConstructorCandidates(
                          named: member, receiverType: local.type, sema: sema, interner: ctx.interner
                      ).isEmpty
                else { return true }
            }
        }
        var receiverType: TypeID?
        var bindReceiver = false
        var classNameReceiverSymbol: SymbolID?
        var candidates: [SymbolID]
        if let receiver {
            receiverType = sema.bindings.exprType(for: receiver)
            if case let .nameRef(name, _) = ctx.ast.arena.expr(receiver) {
                if let local = locals[name] {
                    receiverType = local.type
                    bindReceiver = true
                } else if let owner = ctx.scope.lookup(name).compactMap({ sema.symbols.symbol($0) }).first(where: {
                    $0.kind == .class || $0.kind == .interface || $0.kind == .enumClass
                }), sema.types.nominalTypeParameterSymbols(for: owner.id).isEmpty {
                    receiverType = sema.types.make(.classType(ClassType(classSymbol: owner.id, args: [], nullability: .nonNull)))
                    classNameReceiverSymbol = owner.id
                } else { return true }
            } else { bindReceiver = true }
            guard let receiverType else { return true }
            candidates = driver.helpers.collectMemberFunctionCandidates(
                named: member, receiverType: sema.types.makeNonNullable(receiverType), sema: sema,
                includeUnattachedPackageExtensions: true, interner: ctx.interner
            )
        } else {
            candidates = ctx.scope.lookupMergingChain(member).filter { sema.symbols.symbol($0)?.kind == .function }
            if candidates.isEmpty, let implicit = ctx.implicitReceiverType {
                receiverType = implicit
                bindReceiver = true
                candidates = driver.helpers.collectMemberFunctionCandidates(
                    named: member, receiverType: implicit, sema: sema, interner: ctx.interner
                )
            }
        }
        candidates = ctx.filterByVisibility(candidates).visible
        if candidates.isEmpty { return true }
        if requireConcreteFunctionTargetProof,
           candidates.contains(where: { candidate in
               guard let signature = sema.symbols.functionSignature(for: candidate),
                     signature.typeParameterSymbols.isEmpty,
                     signature.contextReceiverTypes.isEmpty, signature.contextParameterTypes.isEmpty,
                     !signature.isSuspend, !signature.canThrow,
                     !signature.valueParameterHasDefaultValues.contains(true),
                     !signature.valueParameterIsVararg.contains(true)
               else { return true }
               let types = signature.parameterTypes + [signature.returnType]
                   + (signature.receiverType.map { [$0] } ?? [])
               return types.contains {
                   sema.types.typeContainsAnyTypeParam($0) || typeContainsErrorType($0, sema: sema)
               }
           }) {
            return true
        }
        var boundCompanionCandidates: [(symbol: SymbolID, boundReceiverType: TypeID)] = []
        if let classNameReceiverSymbol, let classReceiverType = receiverType {
            let nonNullClassReceiver = sema.types.makeNonNullable(classReceiverType)
            if let companionType = driver.helpers.companionScopeType(
                for: classNameReceiverSymbol, ctx: ctx
            ) {
                for candidate in driver.helpers.collectMemberFunctionCandidates(
                    named: member, receiverType: companionType, sema: sema, interner: ctx.interner
                ) where !driver.helpers.declaresExtensionReceiver(
                    candidate, sema: sema, interner: ctx.interner
                ) {
                    boundCompanionCandidates.append((candidate, companionType))
                }
                for candidate in ctx.scope.lookup(member, matching: { symbolID in
                    guard let symbol = ctx.cachedSymbol(symbolID),
                          symbol.kind == .function,
                          sema.symbols.memberExtensionOwnerSymbol(for: symbolID) == nil,
                          driver.helpers.declaresExtensionReceiver(
                              symbolID, sema: sema, interner: ctx.interner
                          ),
                          let declaredReceiver = sema.symbols.functionSignature(
                              for: symbolID
                          )?.receiverType
                    else {
                        return false
                    }
                    return extensionSyntheticFallbackReceiverMatches(
                        callSiteReceiver: companionType,
                        declaredReceiver: declaredReceiver,
                        sema: sema
                    )
                }) {
                    boundCompanionCandidates.append((candidate, companionType))
                }
            }
            for candidate in companionExtensionFunctionCandidates(
                named: member, ownerReceiverType: nonNullClassReceiver, ctx: ctx
            ) {
                boundCompanionCandidates.append((candidate, nonNullClassReceiver))
            }
        }
        let memberCandidateMatches = candidates.contains { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate) else { return false }
            let receiverIsBound = bindReceiver || (receiver == nil && signature.receiverType.map { receiver in
                ctx.implicitReceiverType.map { sema.types.isSubtype($0, receiver) } ?? false
            } == true)
            let boundReceiver = receiverType.map { (candidate, $0) }
            if let expected {
                return driver.helpers.contextualCallableFunctionType(
                    for: signature, bindReceiver: receiverIsBound, boundReceiver: boundReceiver,
                    expectedFunctionType: sema.types.make(.functionType(expected)), sema: sema
                ) != nil
            }
            let inferred = driver.helpers.callableFunctionType(
                for: signature, bindReceiver: receiverIsBound, boundReceiver: boundReceiver, sema: sema
            )
            return sema.types.isSubtype(inferred, parameter)
        }
        if memberCandidateMatches { return true }
        return boundCompanionCandidates.contains { candidate, boundReceiverType in
            guard let signature = sema.symbols.functionSignature(for: candidate) else { return false }
            if let expected {
                return driver.helpers.contextualCallableFunctionType(
                    for: signature, targetSymbol: candidate, bindReceiver: true,
                    boundReceiver: (candidate, boundReceiverType),
                    expectedFunctionType: sema.types.make(.functionType(expected)), sema: sema
                ) != nil
            }
            let inferred = driver.helpers.callableFunctionType(
                for: signature, bindReceiver: true, boundReceiver: (candidate, boundReceiverType),
                targetSymbol: candidate, interner: ctx.interner, sema: sema
            )
            return sema.types.isSubtype(inferred, parameter)
        }
    }
}
