// swiftlint:disable function_body_length cyclomatic_complexity

enum DefinitelyNullReceiverMemberProbe {
    case none
    case unsafeCall
    case inaccessiblePrivate(SymbolID)
}

extension CallTypeChecker {
    private func literalAwareMemberFallbackArguments(
        _ request: MemberCallInferenceRequest, types: [TypeID]
    ) -> [CallArg] {
        zip(request.args, types).map { argument, type in
            let literal = integerArgumentValues(argument.expr, ctx: request.ctx)
            return CallArg.source(
                argument,
                type: type,
                callRange: request.range,
                ast: request.ctx.ast,
                signedIntegerLiteral: literal.signed,
                unsignedIntegerLiteral: literal.unsigned
            )
        }
    }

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
                   sema: request.sema,
                   isExplicitCall: request.ast.arena.isExplicitCall(request.id)
               ),
               !(receiverQualifierIsTypeAlias(receiverID: request.receiverID, ctx: request.ctx)
                   && request.sema.symbols.symbol(staticMember.symbol)?.kind == .object),
               !(request.ctx.ast.arena.isExplicitCall(request.id)
                   && request.sema.symbols.symbol(staticMember.symbol)?.kind == .object)
            {
                return bindResolvedClassNameStaticMemberValue(
                    request, symbol: staticMember.symbol, type: staticMember.type,
                    diagnosticName: request.interner.resolve(request.calleeName)
                )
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
            if let fallbackType = tryRangeMemberFallback(
                request.id,
                calleeName: request.calleeName,
                isClassNameReceiver: isClassNameReceiver,
                safeCall: request.safeCall,
                receiverID: request.receiverID,
                args: request.args,
                explicitTypeArgs: request.explicitTypeArgs,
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
                    let probeArgs = literalAwareMemberFallbackArguments(request, types: preparedArgs.argTypes)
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
                    let probeArgs = literalAwareMemberFallbackArguments(request, types: preparedArgs.argTypes)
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
                    guard diagnostic.code == "KSWIFTK-SEMA-0480" || diagnostic.code == "KSWIFTK-SEMA-0024"
                        || (diagnostic.code == "KSWIFTK-SEMA-0002"
                            && !request.safeCall
                            && lookupReceiverType == request.sema.types.nullableNothingType)
                    else {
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
        let probeArgs = literalAwareMemberFallbackArguments(request, types: argumentTypes)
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

    func reportUnresolvedMemberCallAfterNullProbe(
        _ request: MemberCallInferenceRequest,
        argTypes: [TypeID],
        lookupReceiverType: TypeID,
        locals: LocalBindings,
        unresolvedName: @autoclosure () -> String
    ) -> TypeID {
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
        request.ctx.sema.diagnostics.error("KSWIFTK-SEMA-0024", "Unresolved member function '\(unresolvedName())'.", range: request.range)
        return driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema)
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
        let callArguments = literalAwareMemberFallbackArguments(request, types: preparedArgs.argTypes)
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

    func inferUnresolvedRegularMemberCallFallback(
        _ request: MemberCallInferenceRequest,
        candidates: [SymbolID],
        argTypes: [TypeID],
        receiverType: TypeID,
        lookupReceiverType: TypeID,
        memberLookupType: TypeID,
        isClassNameReceiver: Bool,
        classNameReceiverNominalSymbol: SymbolID?,
        isSuperCall: Bool,
        locals: inout LocalBindings
    ) -> TypeID {
        if isClassNameReceiver,
           request.args.isEmpty,
           let classNameReceiverNominalSymbol,
           let staticMember = resolveClassNameMemberValue(
               ownerNominalSymbol: classNameReceiverNominalSymbol,
               memberName: request.calleeName,
               sema: request.sema,
               isExplicitCall: request.ast.arena.isExplicitCall(request.id)
           ),
           !(receiverQualifierIsTypeAlias(receiverID: request.receiverID, ctx: request.ctx)
               && request.sema.symbols.symbol(staticMember.symbol)?.kind == .object),
           !(request.ctx.ast.arena.isExplicitCall(request.id)
               && request.sema.symbols.symbol(staticMember.symbol)?.kind == .object)
        {
            return bindResolvedClassNameStaticMemberValue(
                request, symbol: staticMember.symbol, type: staticMember.type,
                diagnosticName: request.interner.resolve(request.calleeName)
            )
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
        return reportUnresolvedMemberCallAfterNullProbe(
            request, argTypes: argTypes, lookupReceiverType: lookupReceiverType,
            locals: locals, unresolvedName: request.interner.resolve(request.calleeName)
        )
    }
}
// swiftlint:enable cyclomatic_complexity function_body_length
