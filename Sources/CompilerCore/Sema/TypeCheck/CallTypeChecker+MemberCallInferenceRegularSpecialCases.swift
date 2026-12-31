// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func tryInferRegularMemberCallPropertyAccess(
        _ request: MemberCallInferenceRequest,
        isClassNameReceiver: Bool,
        isSuperCall: Bool,
        lookupReceiverType: TypeID,
        memberLookupType: TypeID,
        callableReferenceFunctionType: TypeID?,
        locals: LocalBindings
    ) -> TypeID? {
        let extensionPropertyReceiverType = callableReferenceFunctionType ?? memberLookupType
        let potentiallyNullableMemberReceiver = if case .typeParam = request.sema.types.kind(of: lookupReceiverType) {
            request.sema.types.canHoldNull(lookupReceiverType)
        } else {
            request.sema.types.nullability(of: lookupReceiverType) == .nullable
        }
        let allowsBackingFieldRefinement: Bool = {
            guard let enclosingClass = request.ctx.enclosingClassSymbol,
                  case .thisRef = request.ast.arena.expr(request.receiverID),
                  case let .classType(receiverClass) = request.sema.types.kind(of: memberLookupType)
            else {
                return false
            }
            return receiverClass.classSymbol == enclosingClass
        }()
        let entryMemberProperty: (symbol: SymbolID, type: TypeID)? = {
            guard case let .thisRef(label?, _) = request.ast.arena.expr(request.receiverID),
                  let entrySymbol = request.ctx.enumEntryReceiverSymbol(forQualifiedThisLabel: label)
            else {
                return nil
            }
            return driver.helpers.lookupEnumEntryMemberProperty(
                named: request.calleeName,
                entrySymbol: entrySymbol,
                receiverType: memberLookupType,
                sema: request.sema
            )
        }()
        let memberProperty = entryMemberProperty ?? driver.helpers.lookupMemberProperty(
            named: request.calleeName,
            receiverType: memberLookupType,
            receiverDeclaration: request.receiverDeclaration,
            allowBackingFieldRefinement: allowsBackingFieldRefinement,
            sema: request.sema, lexicalContext: isSuperCall ? nil : request.ctx
        )

        // Structural String's flat ABI represents its real length member with
        // an authored extension-property bridge. Resolve that exact declaration
        // before lexical extensions, just as an ordinary nominal member wins.
        // A nullable direct receiver still uses ordinary extension applicability.
        if !isClassNameReceiver, !isSuperCall,
           request.args.isEmpty,
           !request.ast.arena.isExplicitCall(request.id),
           memberProperty == nil,
           request.calleeName == request.knownNames.kotlinLengthGetFQName.dropLast().last,
           lookupReceiverType == request.sema.types.stringType
               || (typeMentionsTypeParameter(lookupReceiverType, sema: request.sema)
                   && !request.sema.types.canHoldNull(lookupReceiverType)
                   && request.sema.types.isSubtype(lookupReceiverType, request.sema.types.stringType))
        {
            let canonicalGetter = request.knownNames.kotlinLengthGetFQName
            let result = resolveExtensionPropertyGetter(
                id: request.id,
                calleeName: request.calleeName,
                range: request.range,
                receiverType: lookupReceiverType,
                expectedType: nil,
                ctx: request.ctx,
                preferredSourcePackage: Array(canonicalGetter.dropLast(2)),
                invocationCandidateFilter: { candidate in
                    guard let symbol = request.sema.symbols.symbol(candidate),
                          symbol.fqName == Array(canonicalGetter.dropLast()),
                          request.sema.symbols.extensionPropertyReceiverType(for: candidate) == request.sema.types.stringType,
                          request.sema.symbols.propertyType(for: candidate) == request.sema.types.intType,
                          let getter = request.sema.symbols.extensionPropertyGetterAccessor(for: candidate),
                          request.sema.symbols.symbol(getter)?.fqName == canonicalGetter
                    else { return false }
                    return self.isDeclaredInBundledStdlib(candidate, symbol: symbol, ctx: request.ctx)
                        || request.sema.symbols.isImportedStdlibSymbol(candidate)
                }
            ) ?? request.sema.types.intType
            // Without the authored bridge, retain the existing bare String
            // length intrinsic at the same member-priority tier.
            let finalType = request.safeCall ? request.sema.types.makeNullable(result) : result
            request.sema.bindings.bindExprType(request.id, type: finalType)
            return finalType
        }

        if !isClassNameReceiver,
           request.args.isEmpty,
           !request.ast.arena.isExplicitCall(request.id),
           memberProperty == nil,
           let sourceFile = request.ctx.currentASTFile,
           let preferredSourcePackage = preferredBundledStdlibPackage(
               sourceFile: sourceFile,
               candidates: request.sema.symbols.lookupByShortName(request.calleeName),
               receiverType: extensionPropertyReceiverType,
               sema: request.sema
           ),
           let extensionPropertyType = resolveExtensionPropertyGetter(
               id: request.id,
               calleeName: request.calleeName,
               range: request.range,
               receiverType: extensionPropertyReceiverType,
               expectedType: request.expectedType,
               ctx: request.ctx,
               preferredSourcePackage: preferredSourcePackage
           )
        {
            let finalType = request.safeCall ? request.sema.types.makeNullable(extensionPropertyType) : extensionPropertyType
            request.sema.bindings.bindExprType(request.id, type: finalType)
            return finalType
        }
        if !isClassNameReceiver,
           request.args.isEmpty,
           !request.ast.arena.isExplicitCall(request.id),
           let boundPropResult = isSuperCall
               ? driver.helpers.lookupMemberProperty(
                   named: request.calleeName,
                   // Property reads are resolved from the receiver's static type.
                   // In particular, `super.p` must select the direct superclass
                   // declaration instead of the most-derived override.
                   receiverType: lookupReceiverType,
                   sema: request.sema
               )
               : memberProperty
        {
            // A direct nullable receiver cannot invoke the non-null member
            // getter. Give a lexically visible nullable extension its normal
            // applicability tier before diagnosing the unsafe member access.
            if !request.safeCall, !isSuperCall,
               potentiallyNullableMemberReceiver,
               let extensionType = resolveExtensionPropertyGetter(
                   id: request.id,
                   calleeName: request.calleeName,
                   range: request.range,
                   receiverType: lookupReceiverType,
                   expectedType: request.expectedType,
                   ctx: request.ctx,
                   requireInScope: true
               )
            {
                request.sema.bindings.bindExprType(request.id, type: extensionType)
                return extensionType
            }
            var propResult = boundPropResult
            if driver.pendingPropertyTypes.contains(propResult.symbol) {
                driver.resolveInferredPropertyType(for: propResult.symbol)
                if !driver.pendingPropertyTypes.contains(propResult.symbol),
                   let refreshed = driver.helpers.lookupMemberProperty(
                       named: request.calleeName,
                       receiverType: isSuperCall ? lookupReceiverType : memberLookupType,
                       receiverDeclaration: request.receiverDeclaration,
                       allowBackingFieldRefinement: allowsBackingFieldRefinement,
                       sema: request.sema, lexicalContext: isSuperCall ? nil : request.ctx
                   )
                {
                    propResult = refreshed
                }
            }
            let receiverClass = isSuperCall
                ? request.ctx.enclosingClassSymbol
                : driver.helpers.jvmProtectedReceiverClass(
                    of: memberLookupType, types: request.sema.types, symbols: request.sema.symbols
                )
            if let propSymbol = request.sema.symbols.symbol(propResult.symbol),
               !request.ctx.visibilityChecker.isAccessible(
                   propSymbol,
                   fromFile: request.ctx.currentFileID,
                   enclosingClass: request.ctx.enclosingClassSymbol,
                   receiverClass: receiverClass,
                   receiverIsExplicit: !isClassNameReceiver
               )
            {
                driver.helpers.emitVisibilityError(
                    for: propSymbol,
                    name: request.interner.resolve(request.calleeName),
                    range: request.range,
                    diagnostics: request.ctx.sema.diagnostics
                )
                return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
            }
            if !request.safeCall, !isSuperCall,
               potentiallyNullableMemberReceiver
            {
                request.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0026",
                    "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.",
                    range: request.range
                )
                return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
            }
            driver.helpers.checkDeprecation(
                for: propResult.symbol,
                sema: request.sema,
                interner: request.interner,
                range: request.range,
                diagnostics: request.sema.diagnostics
            )
            driver.helpers.checkOptIn(
                for: propResult.symbol,
                ctx: request.ctx,
                range: request.range,
                diagnostics: request.sema.diagnostics
            )
            request.sema.bindings.bindIdentifier(request.id, symbol: propResult.symbol)
            request.sema.bindings.bindExprType(request.id, type: propResult.type)
            bindMemberContextPropertyGetterCall(
                request.id,
                propertySymbol: propResult.symbol,
                memberLookupType: memberLookupType,
                ctx: request.ctx
            )
            let narrowedType: TypeID? = if let reference = request.ctx.dataFlow.resolveStableReference(
                request.id, locals: locals, ast: request.ast, sema: request.sema, interner: request.interner
            ), reference.isStable {
                request.ctx.dataFlow.resolvedTypeFromFlowState(
                    request.ctx.flowState.includingMembers(from: locals), reference: reference.symbol,
                    types: request.sema.types
                )
            } else {
                nil
            }
            let propertyType = narrowedType ?? propResult.type
            let finalType = request.safeCall ? request.sema.types.makeNullable(propertyType) : propertyType
            request.sema.bindings.bindExprType(request.id, type: finalType)
            return finalType
        }
        if !isClassNameReceiver,
           request.args.isEmpty,
           !request.ast.arena.isExplicitCall(request.id),
           let extensionPropertyType = resolveExtensionPropertyGetter(
               id: request.id,
               calleeName: request.calleeName,
               range: request.range,
               receiverType: extensionPropertyReceiverType,
               expectedType: request.expectedType,
               ctx: request.ctx
           )
        {
            let finalType = request.safeCall ? request.sema.types.makeNullable(extensionPropertyType) : extensionPropertyType
            request.sema.bindings.bindExprType(request.id, type: finalType)
            return finalType
        }
        if !isClassNameReceiver,
           !isSuperCall,
           request.args.isEmpty,
           !request.ast.arena.isExplicitCall(request.id),
           let facade = request.sema.symbols.lookupByShortName(request.calleeName).first(where: { candidate in
               guard isBundledPropertyStyleFacadeFunction(candidate, ctx: request.ctx),
                     let signature = request.sema.symbols.functionSignature(for: candidate),
                     signature.typeParameterSymbols.isEmpty,
                     let facadeReceiver = signature.receiverType,
                     extensionSyntheticFallbackReceiverMatches(
                         callSiteReceiver: extensionPropertyReceiverType,
                         declaredReceiver: facadeReceiver,
                         sema: request.sema
                     ),
                     let facadeSymbol = request.sema.symbols.symbol(candidate),
                     request.ctx.visibilityChecker.isAccessible(
                         facadeSymbol,
                         fromFile: request.ctx.currentFileID,
                         enclosingClass: request.ctx.enclosingClassSymbol
                     )
               else { return false }
               return true
           })
        {
            driver.helpers.checkDeprecation(
                for: facade,
                sema: request.sema,
                interner: request.interner,
                range: request.range,
                diagnostics: request.sema.diagnostics
            )
            driver.helpers.checkOptIn(
                for: facade,
                ctx: request.ctx,
                range: request.range,
                diagnostics: request.sema.diagnostics
            )
            let resolved = ResolvedCall(
                chosenCallee: facade,
                substitutedTypeArguments: [:],
                parameterMapping: [:],
                diagnostic: nil
            )
            let resultType = bindCallAndResolveReturnType(request.id, chosen: facade, resolved: resolved, sema: request.sema)
            let finalType = request.safeCall ? request.sema.types.makeNullable(resultType) : resultType
            request.sema.bindings.bindExprType(request.id, type: finalType)
            return finalType
        }

        return nil
    }

    func tryInferRegularMemberCallSpecialCases(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        lookupReceiverType: TypeID,
        memberLookupType: TypeID,
        argTypes: [TypeID],
        isClassNameReceiver: Bool,
        isSuperCall: Bool,
        allCandidates: inout [SymbolID],
        locals: inout LocalBindings
    ) -> TypeID? {

        let receiverClassifier = ReceiverClassifier(sema: request.sema, interner: request.interner)
        let isChannelReceiver = receiverClassifier.isChannelReceiverType(lookupReceiverType)
        if !isClassNameReceiver, isChannelReceiver {
            switch (request.calleeName, request.args.count) {
            case (request.knownNames.receive, 0) where request.ast.arena.isExplicitCall(request.id) && request.explicitTypeArgs.isEmpty:
                // A direct nullable receiver may have an applicable nullable
                // extension, or it may be an unsafe member call. Let ordinary
                // overload resolution decide rather than binding an unguarded
                // channel operation before checking receiver applicability.
                guard receiverClassifier.isKotlinxCoroutinesChannelType(lookupReceiverType),
                      request.safeCall || request.sema.types.nullability(of: lookupReceiverType) != .nullable
                else {
                    break
                }
                let memberFQName = request.knownNames.kotlinxCoroutinesChannelFQName + [request.calleeName]
                if allCandidates.contains(where: { candidate in
                    guard let symbol = request.sema.symbols.symbol(candidate) else { return false }
                    return symbol.fqName == memberFQName && symbol.declSite != nil
                        && !symbol.flags.contains(.synthetic)
                }) {
                    break
                }
                if let compilation = driver.compilationContext,
                   compilation.options.emit.isJVM,
                   let imports = compilation.jvmSemaImports
                {
                    let owner = request.knownNames.kotlinxCoroutinesChannelFQName.map(request.interner.resolve).joined(separator: "/")
                    let inheritedOwners = imports.projectedDirectInterfaceSuspendMemberOwners(
                        owner: owner, name: request.calleeStr, arity: request.args.count)
                    if allCandidates.contains(where: { candidate in
                        guard let symbol = request.symbols.symbol(candidate),
                              !symbol.flags.contains(.synthetic),
                              let site = symbol.declSite,
                              compilation.sourceManager.jvmProvenance(of: site.start.file) == .importedClassfile,
                              imports.declarationFiles.contains(site.start.file),
                              let parent = request.symbols.parentSymbol(for: candidate),
                              let parentSymbol = request.symbols.symbol(parent),
                              let signature = request.symbols.functionSignature(for: candidate),
                              signature.isSuspend, signature.parameterTypes.isEmpty
                        else { return false }
                        return inheritedOwners.contains(parentSymbol.fqName.map(request.interner.resolve).joined(separator: "/"))
                    }) {
                        break
                    }
                }
                driver.specialSuspendingCallNames[request.id] = request.interner.resolve(request.calleeName)
                let resultType: TypeID
                if let element = resolveClassType(lookupReceiverType, sema: request.sema)?.args.first {
                    switch element {
                    case let .invariant(type), let .out(type):
                        resultType = type
                    case .in, .star:
                        resultType = request.sema.types.nullableAnyType
                    }
                } else {
                    resultType = request.sema.types.nullableAnyType
                }
                let finalType = request.safeCall ? request.sema.types.makeNullable(resultType) : resultType
                request.sema.bindings.bindExprType(request.id, type: finalType)
                return finalType
            default:
                break
            }
        }

        // Only the binary String comparison has a bootstrap intrinsic.
        // The overload with ignoreCase is a Kotlin extension; resolving it
        // here could bypass a lexical extension or discard the Boolean.
        if !isClassNameReceiver,
           request.calleeName == request.knownNames.compareTo,
           request.args.count == 1,
           !allCandidates.contains(where: { candidate in
               guard let owner = request.sema.types.stringClassSymbol,
                     request.sema.symbols.parentSymbol(for: candidate) == owner,
                     request.sema.symbols.symbol(candidate)?.flags.contains(.extensionMemberAlias) == false
               else { return false }
               return request.sema.symbols.functionSignature(for: candidate)?.parameterTypes == [request.sema.types.stringType]
           })
        {
            let receiverTypeForCheck = request.safeCall
                ? request.sema.types.makeNonNullable(lookupReceiverType)
                : lookupReceiverType
            // A safe call guards only the receiver, not a nullable argument.
            let arg0Type = argTypes[0]
            let stringArgMatches = arg0Type != request.sema.types.errorType
                && request.sema.types.isSubtype(arg0Type, request.sema.types.stringType)
            if request.sema.types.isSubtype(receiverTypeForCheck, request.sema.types.stringType),
               stringArgMatches
            {
                if let boundType = tryBindSyntheticStringMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    receiverType: receiverTypeForCheck,
                    args: request.args,
                    argTypes: argTypes,
                    range: request.range,
                    ctx: request.ctx,
                    expectedType: request.expectedType,
                    explicitTypeArgs: request.explicitTypeArgs,
                    safeCall: request.safeCall
                ) {
                    return boundType
                }
                let finalType = request.safeCall
                    ? request.sema.types.makeNullable(request.sema.types.intType)
                    : request.sema.types.intType
                request.sema.bindings.bindExprType(request.id, type: finalType)
                return finalType
            }
        }

        let hasReceiverMember = driver.helpers.collectMemberFunctionCandidates(
            named: request.calleeName, receiverType: memberLookupType, sema: request.sema, interner: request.interner
        ).contains {
            request.ctx.cachedSymbol($0)?.flags.contains(.extensionMemberAlias) != true
                && !driver.helpers.declaresExtensionReceiver($0, sema: request.sema, interner: request.interner)
        }
        let localExtensionMatchesCallShape: Bool = {
            guard let local = locals[request.calleeName],
                  request.sema.symbols.functionSignature(for: local.symbol)?.receiverType != nil
            else { return true }
            return extensionCandidateMatchesCallShape(
                local.symbol, request: request, argumentTypes: argTypes, receiverType: memberLookupType
            )
        }()
        if !isSuperCall, !request.args.isEmpty || request.ast.arena.isExplicitCall(request.id),
           !hasReceiverMember,
           localExtensionMatchesCallShape,
           let result = inferLexicalExtensionCallableInvocation(request, receiverType: receiverType, argumentTypes: argTypes, locals: &locals)
        {
            return result
        }

        if !isSuperCall,
           localExtensionMatchesCallShape,
           let local = locals[request.calleeName],
           (allCandidates.isEmpty || allCandidates.contains(local.symbol)),
           !request.ast.arena.isInfixCall(request.id) || request.sema.symbols.symbol(local.symbol)?.flags.contains(.infixFunction) == true,
           let receiver = request.sema.symbols.functionSignature(for: local.symbol)?.receiverType,
           extensionSyntheticFallbackReceiverMatches(
               callSiteReceiver: memberLookupType, declaredReceiver: receiver, sema: request.sema
           ),
           !hasReceiverMember
        {
            allCandidates = [local.symbol]
        }

        return nil
    }
}
// swiftlint:enable cyclomatic_complexity file_length function_body_length
