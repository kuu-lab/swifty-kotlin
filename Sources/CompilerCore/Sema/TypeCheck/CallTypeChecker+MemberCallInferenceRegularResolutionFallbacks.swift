// swiftlint:disable file_length function_body_length cyclomatic_complexity

enum DefinitelyNullReceiverMemberProbe {
    case none
    case unsafeCall
    case inaccessiblePrivate(SymbolID)
}

extension CallTypeChecker {
    func handleRegularMemberResolutionDiagnostic(
        _ request: MemberCallInferenceRequest,
        candidates: [SymbolID],
        preparedArgs: PreparedCallArguments,
        resolved: inout ResolvedCall,
        argTypes: [TypeID],
        receiverType: TypeID,
        lookupReceiverType: TypeID,
        memberLookupType: TypeID,
        effectiveReceiverType: TypeID,
        isClassNameReceiver: Bool,
        classNameReceiverNominalSymbol: SymbolID?,
        isSuperCall: Bool,
        locals: inout LocalBindings
    ) -> TypeID? {

        if let diagnostic = resolved.diagnostic {
            if diagnostic.code == "KSWIFTK-SEMA-BOUND" {
                let callee = request.interner.resolve(request.calleeName)
                if callee == "sorted" || callee == "sortedDescending" {
                    request.ctx.sema.diagnostics.emit(diagnostic)
                    return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
                }
            }
            if isClassNameReceiver,
               request.args.isEmpty,
               let classNameReceiverNominalSymbol,
               let staticMember = resolveClassNameMemberValue(
                   ownerNominalSymbol: classNameReceiverNominalSymbol,
                   memberName: request.calleeName,
                   sema: request.sema
               ),
               !(receiverQualifierIsTypeAlias(receiverID: request.receiverID, ctx: request.ctx)
                   && request.sema.symbols.symbol(staticMember.symbol)?.kind == .object),
               !(request.ctx.ast.arena.isExplicitCall(request.id)
                   && request.sema.symbols.symbol(staticMember.symbol)?.kind == .object)
            {
                if let memberSymbol = request.sema.symbols.symbol(staticMember.symbol),
                   !request.ctx.visibilityChecker.isAccessible(
                       memberSymbol,
                       fromFile: request.ctx.currentFileID,
                       enclosingClass: request.ctx.enclosingClassSymbol
                   )
                {
                    driver.helpers.emitVisibilityError(
                        for: memberSymbol,
                        name: request.interner.resolve(request.calleeName),
                        range: request.range,
                        diagnostics: request.ctx.sema.diagnostics
                    )
                    return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
                }
                request.sema.bindings.bindIdentifier(request.id, symbol: staticMember.symbol)
                request.sema.bindings.bindExprType(request.id, type: staticMember.type)
                return staticMember.type
            }
            if let projectionDiagnostic = makeProjectionViolationDiagnostic(
                candidates: candidates,
                receiverType: lookupReceiverType,
                calleeName: request.calleeName,
                range: request.range,
                sema: request.sema,
                interner: request.interner
            ) {
                request.ctx.sema.diagnostics.emit(projectionDiagnostic)
                return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
            }
            if let fallbackType = tryRegexMemberFallback(
                request.id,
                calleeName: request.calleeName,
                isClassNameReceiver: isClassNameReceiver,
                safeCall: request.safeCall,
                receiverID: request.receiverID,
                args: request.args,
                ctx: request.ctx,
                locals: &locals
            ) {
                return fallbackType
            }
            if let fallbackType = tryKFunctionMemberFallback(
                request.id,
                calleeName: request.calleeName,
                isClassNameReceiver: isClassNameReceiver,
                safeCall: request.safeCall,
                receiverID: request.receiverID,
                args: request.args,
                ctx: request.ctx,
                locals: &locals
            ) {
                return fallbackType
            }
            if let fallbackType = tryStringMemberFallback(
                request.id,
                calleeName: request.calleeName,
                isClassNameReceiver: isClassNameReceiver,
                safeCall: request.safeCall,
                receiverID: request.receiverID,
                args: request.args,
                ctx: request.ctx,
                locals: &locals
            ) {
                return fallbackType
            }
            if let fallbackType = tryNativePlacementAllocExtensionFallback(
                request.id,
                calleeName: request.calleeName,
                isClassNameReceiver: isClassNameReceiver,
                safeCall: request.safeCall,
                receiverID: request.receiverID,
                args: request.args,
                explicitTypeArgs: request.explicitTypeArgs,
                ctx: request.ctx
            ) {
                return fallbackType
            }
            if let fallbackType = tryNativeCInteropReadValueExtensionFallback(
                request.id,
                calleeName: request.calleeName,
                isClassNameReceiver: isClassNameReceiver,
                safeCall: request.safeCall,
                receiverID: request.receiverID,
                args: request.args,
                ctx: request.ctx
            ) {
                return fallbackType
            }
            if let fallbackType = tryFileMemberFallback(
                request.id,
                calleeName: request.calleeName,
                isClassNameReceiver: isClassNameReceiver,
                safeCall: request.safeCall,
                receiverID: request.receiverID,
                args: request.args,
                ctx: request.ctx,
                locals: &locals
            ) {
                return fallbackType
            }
            if let fallbackType = tryArrayMemberFallback(
                request.id,
                calleeName: request.calleeName,
                isClassNameReceiver: isClassNameReceiver,
                safeCall: request.safeCall,
                receiverID: request.receiverID,
                args: request.args,
                ctx: request.ctx,
                locals: &locals
            ) {
                return fallbackType
            }
            if let fallbackType = tryRangeMemberFallback(
                request.id,
                calleeName: request.calleeName,
                isClassNameReceiver: isClassNameReceiver,
                safeCall: request.safeCall,
                receiverID: request.receiverID,
                args: request.args,
                ctx: request.ctx,
                locals: &locals
            ) {
                return fallbackType
            }
            if let retried = retryResolutionReinferringNestedCallArguments(
                candidates: candidates,
                args: request.args,
                argTypes: preparedArgs.argTypes,
                range: request.range,
                calleeName: request.calleeName,
                explicitTypeArgs: request.explicitTypeArgs,
                expectedType: request.expectedType,
                implicitReceiverType: effectiveReceiverType,
                lambdaLiteralIndices: preparedArgs.lambdaLiteralIndices,
                inputOnlyLambdaIndices: preparedArgs.inputOnlyLambdaIndices,
                blockedLambdaRefinement: preparedArgs.blockedLambdaRefinement,
                hasUnresolvableImplicitLambdaParameter: preparedArgs.hasUnresolvableImplicitLambdaParameter,
                ctx: request.ctx,
                locals: &locals
            ) {
                resolved = retried
            }
            if resolved.diagnostic != nil,
               let fallbackType = tryBindShadowedExtensionCallFallback(
                   request,
                   receiverType: receiverType,
                   lookupReceiverType: lookupReceiverType,
                   memberLookupType: memberLookupType,
                   argTypes: argTypes,
                   isClassNameReceiver: isClassNameReceiver,
                   isSuperCall: isSuperCall,
                   locals: &locals
               )
            {
                return fallbackType
            }
            if resolved.diagnostic != nil,
               let propertyType = tryInferCallableMemberPropertyInvocation(
                   request, memberLookupType: memberLookupType, argTypes: argTypes,
                   isClassNameReceiver: isClassNameReceiver, locals: &locals
               ) { return propertyType }
            if resolved.diagnostic != nil {
                let nullableReceiverProbeResolves: Bool = {
                    let receiverIsNullableNothing = lookupReceiverType == request.sema.types.nullableNothingType
                    guard !request.safeCall,
                          ((diagnostic.code == "KSWIFTK-SEMA-0002"
                              || diagnostic.code == "KSWIFTK-SEMA-0480")
                              && receiverIsNullableNothing)
                              || (diagnostic.code == "KSWIFTK-TYPE-0001"
                                  && request.sema.types.nullability(of: lookupReceiverType) == .nullable)
                    else {
                        return false
                    }
                    let probeArgs = zip(request.args, preparedArgs.argTypes).map { argument, type in
                        let literal = integerArgumentValues(argument.expr, ctx: request.ctx)
                        return CallArg.source(
                            argument, type: type, callRange: request.range, ast: request.ctx.ast,
                            signedIntegerLiteral: literal.signed,
                            unsignedIntegerLiteral: literal.unsigned
                        )
                    }
                    let probe = request.ctx.resolver.resolveCall(
                        candidates: candidates,
                        call: CallExpr(
                            range: request.range,
                            calleeName: request.calleeName,
                            args: probeArgs,
                            explicitTypeArgs: request.explicitTypeArgs,
                            dispatchReceiverTypes: request.ctx.implicitReceiverMemberLookupEntries().map(\.type)
                        ),
                        expectedType: nil,
                        implicitReceiverType: request.sema.types.makeNonNullable(effectiveReceiverType),
                        ctx: request.ctx.sema
                    )
                    if probe.chosenCallee != nil {
                        return true
                    }
                    return probe.diagnostic?.code == "KSWIFTK-SEMA-0003"
                }()
                let nullableReceiverConstraintFailure: Bool = {
                    guard diagnostic.code == "KSWIFTK-TYPE-0001",
                          !request.safeCall,
                          request.sema.types.nullability(of: lookupReceiverType) == .nullable,
                          lookupReceiverType != request.sema.types.nullableNothingType
                    else {
                        return false
                    }
                    let probeArgs = zip(request.args, preparedArgs.argTypes).map { argument, type in
                        let literal = integerArgumentValues(argument.expr, ctx: request.ctx)
                        return CallArg.source(
                            argument, type: type, callRange: request.range, ast: request.ctx.ast,
                            signedIntegerLiteral: literal.signed,
                            unsignedIntegerLiteral: literal.unsigned
                        )
                    }
                    let probe = request.ctx.resolver.resolveCall(
                        candidates: candidates,
                        call: CallExpr(
                            range: request.range,
                            calleeName: request.calleeName,
                            args: probeArgs,
                            explicitTypeArgs: request.explicitTypeArgs,
                            dispatchReceiverTypes: request.ctx.implicitReceiverMemberLookupEntries().map(\.type)
                        ),
                        expectedType: request.expectedType,
                        implicitReceiverType: request.sema.types.makeNonNullable(effectiveReceiverType),
                        ctx: request.ctx.sema
                    )
                    return probe.chosenCallee != nil
                }()
                let definitelyNullReceiverProbe: DefinitelyNullReceiverMemberProbe = {
                    guard diagnostic.code == "KSWIFTK-SEMA-0480" || diagnostic.code == "KSWIFTK-SEMA-0024" else {
                        return .none
                    }
                    return probeDefinitelyNullReceiverDeclaredMember(
                        request,
                        argumentTypes: preparedArgs.argTypes,
                        lookupReceiverType: lookupReceiverType,
                        locals: locals
                    )
                }()
                if let projectionDiagnostic = makeProjectionViolationDiagnostic(
                    candidates: candidates,
                    receiverType: lookupReceiverType,
                    calleeName: request.calleeName,
                    range: request.range,
                    sema: request.sema,
                    interner: request.interner
                ) {
                    request.ctx.sema.diagnostics.emit(projectionDiagnostic)
                } else if case .unsafeCall = definitelyNullReceiverProbe {
                    request.ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0026",
                        "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.",
                        range: request.range
                    )
                } else if case .inaccessiblePrivate(let symbolID) = definitelyNullReceiverProbe,
                          let symbol = request.sema.symbols.symbol(symbolID)
                {
                    driver.helpers.emitVisibilityError(
                        for: symbol,
                        name: request.calleeStr,
                        range: request.range,
                        diagnostics: request.ctx.sema.diagnostics
                    )
                    return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
                } else if nullableReceiverProbeResolves {
                    if lookupReceiverType == request.sema.types.nullableNothingType {
                        request.ctx.sema.diagnostics.error(
                            "KSWIFTK-SEMA-0026",
                            "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.",
                            range: request.range
                        )
                    } else {
                        request.ctx.sema.diagnostics.error(
                            "KSWIFTK-SEMA-0002",
                            "No viable overload found for call.",
                            range: request.range
                        )
                    }
                } else if nullableReceiverConstraintFailure {
                    request.ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0002",
                        "No viable overload found for call.",
                        range: request.range
                    )
                } else if diagnostic.code == "KSWIFTK-SEMA-0473",
                          hasApplicableUnimportedBundledExtension(
                              request,
                              receiverType: effectiveReceiverType,
                              preparedArgs: preparedArgs,
                              isClassNameReceiver: isClassNameReceiver,
                              isSuperCall: isSuperCall
                          )
                {
                    request.ctx.sema.diagnostics.error(
                        "KSWIFTK-SEMA-0002",
                        "No viable overload found for call.",
                        range: request.range
                    )
                } else {
                    request.ctx.sema.diagnostics.emit(diagnostic)
                }
                return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
            }
        }

        return nil
    }

    /// Flow typing can collapse a definitely-null local to `Nothing?`, which
    /// has no user-declared members. When that happens, member lookup falls
    /// through to unrelated synthetic stubs or reports an unresolved member
    /// even though the receiver's declared type has the callee. Probe the
    /// declared non-null type so the diagnostic stays about overload/null
    /// resolution instead of a missing argument or member.
    func probeDefinitelyNullReceiverDeclaredMember(
        _ request: MemberCallInferenceRequest,
        argumentTypes: [TypeID],
        lookupReceiverType: TypeID,
        locals: LocalBindings
    ) -> DefinitelyNullReceiverMemberProbe {
        let sema = request.sema
        let nullnessAction = LeanParser.definitelyNullReceiverNullnessAction(
            safeCall: request.safeCall,
            lookupReceiverIsNullableNothing: lookupReceiverType == sema.types.nullableNothingType
        )
        guard nullnessAction == .queryDeclaredType else {
            return .none
        }
        let declaredType = definitelyNullReceiverDeclaredType(request, locals: locals)
        let preLookupAction = LeanParser.definitelyNullReceiverPreLookupAction(
            hasDeclaredType: declaredType != nil
        )
        guard preLookupAction == .lookupDeclaredMembers, let declaredType else {
            return .none
        }
        let declaredMemberLookupType = sema.types.makeNonNullable(declaredType)
        let declaredCandidates = driver.helpers.collectMemberFunctionCandidates(
            named: request.calleeName,
            receiverType: declaredMemberLookupType,
            sema: sema,
            interner: request.interner
        )
        guard !declaredCandidates.isEmpty else {
            return .none
        }
        let candidateFacts = declaredCandidates.map { candidate in
            guard let symbol = sema.symbols.symbol(candidate) else {
                return DefinitelyNullReceiverCandidateFact(
                    hasSymbol: false,
                    accessible: false,
                    isPrivate: false
                )
            }
            return DefinitelyNullReceiverCandidateFact(
                hasSymbol: true,
                accessible: request.ctx.visibilityChecker.isAccessible(
                    symbol,
                    fromFile: request.ctx.currentFileID,
                    enclosingClass: request.ctx.enclosingClassSymbol
                ),
                isPrivate: symbol.visibility == .private
            )
        }
        let candidateSelection = LeanParser.definitelyNullReceiverCandidateSelection(facts: candidateFacts)
        let accessibleCandidates: [SymbolID]
        switch candidateSelection.action {
        case .none:
            return .none
        case .inaccessiblePrivate:
            guard let index = candidateSelection.inaccessiblePrivateIndex else {
                preconditionFailure(
                    "Lean definitely-null receiver probe omitted the inaccessible-private candidate index"
                )
            }
            return .inaccessiblePrivate(declaredCandidates[index])
        case .resolveAccessible:
            accessibleCandidates = candidateSelection.accessibleIndexes.map { declaredCandidates[$0] }
        }
        let probeArgs = zip(request.args, argumentTypes).map { argument, type in
            let literal = integerArgumentValues(argument.expr, ctx: request.ctx)
            return CallArg.source(
                argument, type: type, callRange: request.range, ast: request.ctx.ast,
                signedIntegerLiteral: literal.signed,
                unsignedIntegerLiteral: literal.unsigned
            )
        }
        let probe = request.ctx.resolver.resolveCall(
            candidates: accessibleCandidates,
            call: CallExpr(
                range: request.range,
                calleeName: request.calleeName,
                args: probeArgs,
                explicitTypeArgs: request.explicitTypeArgs,
                dispatchReceiverTypes: request.ctx.implicitReceiverMemberLookupEntries().map(\.type)
            ),
            expectedType: nil,
            implicitReceiverType: declaredMemberLookupType,
            ctx: sema
        )
        switch LeanParser.definitelyNullReceiverResolverOutcome(
            chosenCallee: probe.chosenCallee != nil,
            ambiguousOverloadDiagnostic: probe.diagnostic?.code == "KSWIFTK-SEMA-0003"
        ) {
        case .unsafeCall:
            return .unsafeCall
        case .none:
            return .none
        }
    }

    private func definitelyNullReceiverDeclaredType(
        _ request: MemberCallInferenceRequest,
        locals: LocalBindings
    ) -> TypeID? {
        let sema = request.sema
        if let symbol = sema.bindings.identifierSymbol(for: request.receiverID),
           let declaredType = sema.symbols.propertyType(for: symbol)
        {
            return declaredType
        }
        guard case let .nameRef(name, _) = request.ctx.ast.arena.expr(request.receiverID),
              let local = locals[name]
        else {
            return nil
        }
        return sema.symbols.propertyType(for: local.symbol)
    }

    private func hasApplicableUnimportedBundledExtension(
        _ request: MemberCallInferenceRequest,
        receiverType: TypeID,
        preparedArgs: PreparedCallArguments,
        isClassNameReceiver: Bool,
        isSuperCall: Bool
    ) -> Bool {
        guard !isClassNameReceiver,
              !isSuperCall,
              request.args.count == preparedArgs.argTypes.count,
              preparedArgs.argTypes.allSatisfy({ $0 != request.sema.types.errorType }),
              !request.args.contains(where: {
                  request.ast.arena.expr($0.expr)?.isLambdaOrCallableRef == true
              }),
              let sourceFile = request.ctx.currentASTFile,
              let sourceManager = request.ctx.visibilityChecker.sourceManager
        else {
            return false
        }

        let defaultImportPackages = TypeCheckScopeBuilder().makeDefaultImportPackages(
            interner: request.interner
        )
        let visibleCandidates = Set(request.ctx.scope.lookupMergingChain(request.calleeName))
        let callArguments = zip(request.args, preparedArgs.argTypes).map { argument, type in
            let literal = integerArgumentValues(argument.expr, ctx: request.ctx)
            return CallArg.source(
                argument,
                type: type,
                callRange: request.range,
                ast: request.ast,
                signedIntegerLiteral: literal.signed,
                unsignedIntegerLiteral: literal.unsigned
            )
        }
        let call = CallExpr(
            range: request.range,
            calleeName: request.calleeName,
            args: callArguments,
            explicitTypeArgs: request.explicitTypeArgs,
            elvisLhsExpectedTypeHint: request.ctx.isElvisBranchExpectedTypeHint,
            elvisRhsCallResultTypeHint: request.ctx.elvisRhsCallResultTypeHint
        )

        for candidate in request.sema.symbols.lookupByShortName(request.calleeName) {
            guard !visibleCandidates.contains(candidate),
                  let symbol = request.sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  !request.ast.arena.isInfixCall(request.id) || symbol.flags.contains(.infixFunction),
                  request.sema.symbols.isSourceBackedSymbol(candidate),
                  isScopeExtensionCandidate(candidate, ctx: request.ctx),
                  let signature = request.sema.symbols.functionSignature(for: candidate),
                  let declaredReceiver = signature.receiverType,
                  extensionSyntheticFallbackReceiverMatches(
                      callSiteReceiver: receiverType,
                      declaredReceiver: declaredReceiver,
                      sema: request.sema
                  ),
                  request.ctx.visibilityChecker.isAccessible(
                      symbol,
                      fromFile: request.ctx.currentFileID,
                      enclosingClass: request.ctx.enclosingClassSymbol
                  ),
                  !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: request.sema.symbols)
            else {
                continue
            }

            let isBundled = request.sema.symbols.isImportedStdlibSymbol(candidate)
                || symbol.declSite.map {
                    sourceManager.origin(of: $0.start.file)?.isBundledStdlib == true
                } == true
            guard isBundled else { continue }

            let package = Array(symbol.fqName.dropLast())
            guard package != sourceFile.packageFQName,
                  !defaultImportPackages.contains(package)
            else {
                continue
            }
            let importedByName = sourceFile.imports.contains { importDecl in
                if importDecl.isWildcard {
                    return importDecl.path == package
                }
                return importDecl.path == symbol.fqName
                    && (importDecl.alias ?? symbol.name) == request.calleeName
            }
            guard !importedByName,
                  extensionCandidateMatchesCallShape(
                      candidate,
                      request: request,
                      argumentTypes: preparedArgs.argTypes,
                      receiverType: receiverType
                  )
            else {
                continue
            }

            let probe = request.ctx.resolver.probeCall(
                candidates: [candidate],
                call: call,
                expectedType: request.expectedType,
                implicitReceiverType: receiverType,
                ctx: request.sema
            )
            if !probe.viableCandidates.isEmpty {
                return true
            }
        }
        return false
    }

    func bindChosenRegularMemberCall(
        _ request: MemberCallInferenceRequest,
        candidates: [SymbolID],
        resolved: ResolvedCall,
        argTypes: [TypeID],
        receiverType: TypeID,
        lookupReceiverType: TypeID,
        memberLookupType: TypeID,
        isClassNameReceiver: Bool,
        classNameReceiverNominalSymbol: SymbolID?,
        isSuperCall: Bool,
        typeAliasConstructor: TypeAliasConstructorContext? = nil,
        locals: inout LocalBindings
    ) -> TypeID {

        guard let chosen = resolved.chosenCallee else {
            if isClassNameReceiver,
               request.args.isEmpty,
               let classNameReceiverNominalSymbol,
               let staticMember = resolveClassNameMemberValue(
                   ownerNominalSymbol: classNameReceiverNominalSymbol,
                   memberName: request.calleeName,
                   sema: request.sema
               ),
               !(receiverQualifierIsTypeAlias(receiverID: request.receiverID, ctx: request.ctx)
                   && request.sema.symbols.symbol(staticMember.symbol)?.kind == .object),
               !(request.ctx.ast.arena.isExplicitCall(request.id)
                   && request.sema.symbols.symbol(staticMember.symbol)?.kind == .object)
            {
                if let memberSymbol = request.sema.symbols.symbol(staticMember.symbol),
                   !request.ctx.visibilityChecker.isAccessible(
                       memberSymbol,
                       fromFile: request.ctx.currentFileID,
                       enclosingClass: request.ctx.enclosingClassSymbol
                   )
                {
                    driver.helpers.emitVisibilityError(
                        for: memberSymbol,
                        name: request.interner.resolve(request.calleeName),
                        range: request.range,
                        diagnostics: request.ctx.sema.diagnostics
                    )
                    return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
                }
                request.sema.bindings.bindIdentifier(request.id, symbol: staticMember.symbol)
                request.sema.bindings.bindExprType(request.id, type: staticMember.type)
                return staticMember.type
            }
            if let projectionDiagnostic = makeProjectionViolationDiagnostic(
                candidates: candidates,
                receiverType: lookupReceiverType,
                calleeName: request.calleeName,
                range: request.range,
                sema: request.sema,
                interner: request.interner
            ) {
                request.ctx.sema.diagnostics.emit(projectionDiagnostic)
                return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
            }
            if let fallbackType = tryCommonMemberCallFallbacks(
                request,
                isClassNameReceiver: isClassNameReceiver,
                collectionFallbackFirst: true,
                admitNominalIterableReceiver: false,
                locals: &locals
            ) {
                return fallbackType
            }
            if let fallbackType = tryBindShadowedExtensionCallFallback(
                request,
                receiverType: receiverType,
                lookupReceiverType: lookupReceiverType,
                memberLookupType: memberLookupType,
                argTypes: argTypes,
                isClassNameReceiver: isClassNameReceiver,
                isSuperCall: isSuperCall,
                locals: &locals
            ) {
                return fallbackType
            }
            if let propertyType = tryInferCallableMemberPropertyInvocation(
                request, memberLookupType: memberLookupType, argTypes: argTypes,
                isClassNameReceiver: isClassNameReceiver, locals: &locals
            ) { return propertyType }
            switch probeDefinitelyNullReceiverDeclaredMember(
                request,
                argumentTypes: argTypes,
                lookupReceiverType: lookupReceiverType,
                locals: locals
            ) {
            case .unsafeCall:
                request.ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0026",
                    "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.",
                    range: request.range
                )
                return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
            case .inaccessiblePrivate(let symbolID):
                if let symbol = request.sema.symbols.symbol(symbolID) {
                    driver.helpers.emitVisibilityError(
                        for: symbol,
                        name: request.calleeStr,
                        range: request.range,
                        diagnostics: request.ctx.sema.diagnostics
                    )
                    return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
                }
            case .none:
                break
            }
            request.ctx.sema.diagnostics.error("KSWIFTK-SEMA-0024", "Unresolved member function '\(request.interner.resolve(request.calleeName))'.", range: request.range)
            return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
        }
        if request.sema.symbols.symbol(chosen)?.flags.contains(.localFunction) == true {
            request.sema.bindings.bindIdentifier(request.id, symbol: chosen)
        }
        markRegexReplaceLambdaIfNeeded(chosenCallee: chosen, args: request.args, ctx: request.ctx)
        markResultObserverCallback(chosen, resolved: resolved, request: request)
        driver.helpers.checkDeprecation(
            for: chosen,
            sema: request.sema,
            interner: request.interner,
            range: request.range,
            diagnostics: request.ctx.sema.diagnostics
        )
        driver.helpers.checkOptIn(
            for: chosen,
            constructorTypeAlias: typeAliasConstructor?.typeAliasSymbol,
            ctx: request.ctx,
            range: request.range,
            diagnostics: request.ctx.sema.diagnostics
        )
        if isSuperCall,
           let chosenSym = request.sema.symbols.symbol(chosen),
           chosenSym.flags.contains(SymbolFlags.abstractType),
           chosenSym.kind == SymbolKind.function || chosenSym.kind == SymbolKind.property
        {
            let memberName = request.interner.resolve(request.calleeName)
            request.ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-ABSTRACT",
                "Cannot call abstract member '\(memberName)' via super.",
                range: request.range
            )
            return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
        }

        // kotlinc prohibits a super-call from omitting an argument that carries
        // a default value ("super-calls with default arguments are prohibited.
        // Specify all arguments of 'super.<name>' explicitly.") -- resolving the
        // default and dispatching statically to the base implementation can
        // never re-evaluate an override's own default expression. The call is
        // otherwise fully well-typed, so diagnose without erroring the
        // expression's type -- an error type here would risk cascading into a
        // second, spurious kswiftc-only diagnostic on an unrelated line.
        if isSuperCall,
           let signature = request.sema.symbols.functionSignature(for: chosen)
        {
            let defaultSignature = resolved.defaultArgumentOwner.flatMap {
                request.sema.symbols.functionSignature(for: $0)
            } ?? signature
            let suppliedParameterIndices = Set(resolved.parameterMapping.values)
            let hasOmittedDefaultArgument = defaultSignature.valueParameterHasDefaultValues.indices.contains { index in
                defaultSignature.valueParameterHasDefaultValues[index] && !suppliedParameterIndices.contains(index)
            }
            if hasOmittedDefaultArgument {
                let memberName = request.interner.resolve(request.calleeName)
                request.ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-0306",
                    "Super-calls with default arguments are prohibited. Specify all arguments of 'super.\(memberName)' explicitly.",
                    range: request.range
                )
            }
        }

        if arrayFillHasWriteForbiddenProjection(
            chosenCallee: chosen, receiverType: lookupReceiverType, ctx: request.ctx
        ) {
            request.ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-VAR-OUT",
                "A type projection on the receiver prevents calling 'fill' because its element type cannot be written.",
                range: request.range
            )
            return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
        }
        let selectedContextReceiverSymbols = contextParameterReceiverSymbols(
            for: chosen,
            substitution: resolved.substitutedTypeArguments,
            ctx: request.ctx
        )
        let selectedDispatchReceiverSymbol = request.sema.symbols.memberExtensionOwnerSymbol(for: chosen).flatMap { owner in
            request.ctx.implicitReceiverMemberLookupEntries().first { entry in
                driver.helpers.allNominalSymbols(
                    of: entry.type,
                    types: request.sema.types,
                    symbols: request.sema.symbols,
                    interner: request.interner
                ).contains { receiverSymbol in
                    receiverSymbol == owner || request.sema.types.isNominalSubtypeSymbol(receiverSymbol, of: owner)
                }
            }?.symbol
        }
        let projectionReceiverType: TypeID = if request.calleeName == request.knownNames.receive,
                                                let channelBoundReceiverType = ReceiverClassifier(
                                                    sema: request.sema,
                                                    interner: request.interner
                                                ).channelUpperBoundType(of: lookupReceiverType) {
            channelBoundReceiverType
        } else {
            lookupReceiverType
        }
        if let signature = request.sema.symbols.functionSignature(for: chosen),
           let varianceResult = request.sema.types.buildVarianceProjectionSubstitutions(
               receiverType: projectionReceiverType,
               signature: signature,
               symbols: request.sema.symbols
           )
        {
            if !allowsProjectedReceiverUnsafeVariance(chosen, sema: request.sema, interner: request.interner),
               let violatingParamIndex = request.sema.types.checkVarianceViolationInParameters(
                   signature: signature,
                   writeForbiddenSymbols: varianceResult.writeForbiddenSymbols,
                   nullableWriteSymbols: varianceResult.nullableWriteSymbols,
                   argumentTypes: argTypes,
                   parameterMapping: resolved.parameterMapping
               )
            {
                if request.calleeName == request.knownNames.remove,
                   request.args.count == 1,
                   ReceiverClassifier(sema: request.sema, interner: request.interner).isMutableMapType(memberLookupType),
                   let fallbackType = tryBindShadowedExtensionCallFallback(
                       request,
                       receiverType: receiverType,
                       lookupReceiverType: lookupReceiverType,
                       memberLookupType: memberLookupType,
                       argTypes: argTypes,
                       isClassNameReceiver: isClassNameReceiver,
                       isSuperCall: isSuperCall,
                       locals: &locals
                   )
                {
                    return fallbackType
                }
                let paramType = request.sema.types.displayName(
                    of: signature.parameterTypes[violatingParamIndex],
                    symbols: request.sema.symbols,
                    interner: request.interner
                )
                request.ctx.sema.diagnostics.error(
                    "KSWIFTK-SEMA-VAR-OUT",
                    "A type projection on the receiver prevents calling '\(request.interner.resolve(request.calleeName))' because the type parameter appears in an 'in' position (parameter type '\(paramType)').",
                    range: request.range
                )
                return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
            }

            let typeVarBySymbol = request.sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
            // An inner constructor captures the projected outer argument in
            // its result type. Replacing that capture with the readable upper
            // bound here would let later calls write through an out projection.
            let mergedSubstitution: [TypeVarID: TypeID] = if request.sema.symbols.symbol(chosen)?.kind == .constructor {
                resolved.substitutedTypeArguments
            } else {
                resolved.substitutedTypeArguments.merging(
                    varianceResult.covariantSubstitution,
                    uniquingKeysWith: { _, projected in projected }
                )
            }
            if !validateReifiedTypeArguments(
                for: chosen,
                substitutedTypeArguments: mergedSubstitution,
                range: request.range,
                sema: request.sema
            ) {
                return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
            }
            let projectedContextReceiverSymbols = contextParameterReceiverSymbols(
                for: chosen,
                substitution: mergedSubstitution,
                ctx: request.ctx
            )
            request.sema.bindings.bindCall(
                request.id,
                binding: CallBinding(
                    chosenCallee: chosen,
                    substitutedTypeArguments: mergedSubstitution
                        .sorted(by: { $0.key.rawValue < $1.key.rawValue })
                        .map(\.value),
                    parameterMapping: resolved.parameterMapping,
                    defaultArgumentOwner: resolved.defaultArgumentOwner,
                    dispatchReceiverSymbol: selectedDispatchReceiverSymbol,
                    contextParameterReceiverSymbols: projectedContextReceiverSymbols
                )
            )
            request.sema.bindings.bindCallableTarget(request.id, target: .symbol(chosen))
            if request.sema.symbols.symbol(chosen)?.fqName == ["kotlin", "reflect", "full", "findAnnotation"].map(request.interner.intern),
               let searchType = request.sema.bindings.callBindings[request.id]?.substitutedTypeArguments.first {
                request.sema.bindings.bindFindAnnotationSearchType(request.id, type: searchType)
            }
            let projectedReturnType = request.sema.types.substituteTypeParameters(
                in: signature.returnType,
                substitution: mergedSubstitution,
                typeVarBySymbol: typeVarBySymbol
            )
            if isSuperCall { request.sema.bindings.markSuperCall(request.id) }
            let finalType = request.safeCall ? request.sema.types.makeNullable(projectedReturnType) : projectedReturnType
            request.sema.bindings.bindExprType(request.id, type: finalType)
            return finalType
        }

        contextualizeArrayReduceRightLambda(args: request.args, resolved: resolved, ctx: request.ctx, locals: &locals)
        contextualizeResolvedIntegerArguments(args: request.args, resolved: resolved, ctx: request.ctx, locals: &locals)
        let returnType = bindCallAndResolveReturnType(
            request.id,
            chosen: chosen,
            resolved: resolved,
            sema: request.sema,
            dispatchReceiverSymbol: selectedDispatchReceiverSymbol,
            contextParameterReceiverSymbols: selectedContextReceiverSymbols
        )
        applyContractEffects(
            id: request.id,
            chosen: chosen,
            args: request.args,
            ctx: request.ctx,
            locals: &locals
        )
        let adjustedReturnType: TypeID = if request.sema.symbols.externalLinkName(for: chosen) == "kk_coroutine_scope_async",
                                          let block = request.args.first(where: { $0.label == request.interner.intern("block") }) ?? request.args.last
        {
            coroutineBuilderNarrowedReturnType(
                id: request.id, launcherName: "async", lambdaArgExpr: block.expr,
                fallback: returnType, ast: request.ast, sema: request.sema
            )
        } else if request.sema.symbols.externalLinkName(for: chosen) == "kk_kxmini_async_await" {
            deferredAwaitResultType(receiverID: request.receiverID, fallback: returnType, ast: request.ast, sema: request.sema)
        } else {
            returnType
        }
        if isSuperCall { request.sema.bindings.markSuperCall(request.id) }
        let finalType = request.safeCall ? request.sema.types.makeNullable(adjustedReturnType) : adjustedReturnType
        request.sema.bindings.bindExprType(request.id, type: finalType)
        return finalType
    }
    /// Result's inline observers return the unchanged receiver and take one
    /// inline Unit callback. The selected declaration, rather than the source
    /// spelling of the call or lambda, determines the closure-bearing argument.
    private func markResultObserverCallback(
        _ chosen: SymbolID,
        resolved: ResolvedCall,
        request: MemberCallInferenceRequest
    ) {
        let sema = request.sema
        guard let declaration = sema.symbols.symbol(chosen),
              declaration.flags.contains(.inlineFunction),
              declaration.fqName.dropLast().elementsEqual(request.knownNames.kotlinResultFQName),
              sema.symbols.isSourceBackedSymbol(chosen),
              let signature = sema.symbols.functionSignature(for: chosen),
              signature.receiverType == signature.returnType,
              signature.parameterTypes.count == 1,
              signature.valueParameterAllowsNonLocalReturn.first == true,
              case let .functionType(callback) = sema.types.kind(of: signature.parameterTypes[0]),
              callback.params.count == 1,
              callback.returnType == sema.types.unitType,
              let argumentIndex = resolved.parameterMapping.first(where: { $0.value == 0 })?.key,
              request.args.indices.contains(argumentIndex)
        else { return }
        let file = sema.symbols.sourceFileID(for: chosen) ?? declaration.declSite?.start.file
        let bundledSource = file.flatMap {
            request.ctx.visibilityChecker.sourceManager?.origin(of: $0)?.isBundledStdlib
        } == true
        guard bundledSource || sema.symbols.isImportedStdlibSymbol(chosen) else { return }
        sema.bindings.markCollectionHOFLambdaExpr(request.args[argumentIndex].expr)
    }

}
// swiftlint:enable cyclomatic_complexity file_length function_body_length
