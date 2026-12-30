// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func preferMutableMapCandidates(
        in allCandidates: inout [SymbolID],
        request: MemberCallInferenceRequest,
        memberLookupType: TypeID,
        requiresInlineOnlyRemove: Bool
    ) {
        func unaryReceiverSymbol(for candidate: SymbolID) -> SemanticSymbol? {
            guard let candidateSymbol = request.sema.symbols.symbol(candidate),
                  candidateSymbol.kind == .function,
                  (!candidateSymbol.flags.contains(.synthetic)
                      || request.sema.symbols.isSourceBackedSymbol(candidate)),
                  let signature = request.sema.symbols.functionSignature(for: candidate),
                  signature.parameterTypes.count == 1,
                  let receiver = signature.receiverType,
                  let receiverSymbol = driver.helpers.nominalSymbol(of: receiver, types: request.sema.types),
                  let symbol = request.sema.symbols.symbol(receiverSymbol)
            else {
                return nil
            }
            return symbol
        }

        if request.calleeName == request.knownNames.remove,
           ReceiverClassifier(sema: request.sema, interner: request.interner).isMutableMapType(memberLookupType),
           request.args.count == 1
        {
            let mutableMapRemoveCandidates = request.sema.symbols.lookupByShortName(request.calleeName).filter { candidate in
                guard let symbol = unaryReceiverSymbol(for: candidate) else { return false }
                let acceptsRemove = !requiresInlineOnlyRemove
                    || request.sema.symbols.annotations(for: candidate).contains {
                        KnownCompilerAnnotation.inlineOnly.matches($0.annotationFQName)
                    }
                return symbol.fqName == request.knownNames.kotlinCollectionsMutableMapFQName
                    && acceptsRemove
            }
            if !mutableMapRemoveCandidates.isEmpty {
                allCandidates = mutableMapRemoveCandidates
            }
        }
        if request.calleeName == request.knownNames.iterator,
           ReceiverClassifier(sema: request.sema, interner: request.interner).isMutableMapType(memberLookupType)
        {
            let mutableMapIteratorCandidates = request.sema.symbols.lookupByShortName(request.calleeName).filter { candidate in
                guard request.sema.symbols.isSourceBackedSymbol(candidate),
                      let signature = request.sema.symbols.functionSignature(for: candidate),
                      let receiver = signature.receiverType,
                      let receiverSymbol = driver.helpers.nominalSymbol(of: receiver, types: request.sema.types),
                      let symbol = request.sema.symbols.symbol(receiverSymbol)
                else {
                    return false
                }
                return symbol.fqName == request.knownNames.kotlinCollectionsMutableMapFQName
            }
            if !mutableMapIteratorCandidates.isEmpty {
                allCandidates = mutableMapIteratorCandidates
            }
        }
        if request.calleeName == request.knownNames.getValue,
           ReceiverClassifier(sema: request.sema, interner: request.interner).isMutableMapType(memberLookupType),
           request.args.count == 1
        {
            let mapGetValueCandidates = request.sema.symbols.lookupByShortName(request.calleeName).filter { candidate in
                guard let symbol = unaryReceiverSymbol(for: candidate) else { return false }
                return symbol.fqName == request.knownNames.kotlinCollectionsMapFQName
            }
            if !mapGetValueCandidates.isEmpty {
                allCandidates = mapGetValueCandidates
            }
        }
    }

    func collectRegularMemberCallCandidates(
        _ request: MemberCallInferenceRequest,
        argTypes: [TypeID],
        isClassNameReceiver: Bool,
        classNameReceiverNominalSymbol: SymbolID?,
        isSuperCall: Bool,
        supertypeSymbols: Set<SymbolID>,
        lookupReceiverType: TypeID,
        memberLookupType: TypeID,
        rangeSourceMemberLookupType: TypeID?,
        declaredRangeCandidates: [SymbolID]?,
        isSourceBackedProgressionExtremum: Bool,
        isLongRangeLiteralContainsCall: Bool,
        wideRangeLiteralMember: SymbolID?,
        callableReferenceFunctionType: TypeID?,
        locals: LocalBindings,
        typeAliasConstructor: inout TypeAliasConstructorContext?
    ) -> (allCandidates: [SymbolID], companionReceiverType: TypeID?, earlyReturnType: TypeID?) {

        var companionReceiverType: TypeID?

        func collectShapedExtensionCandidates(
            on receiverType: TypeID, matching callShapeMatches: @escaping (SymbolID) -> Bool
        ) -> [SymbolID] {
            collectExtensionCallCandidates(
                named: request.calleeName,
                memberLookupType: receiverType,
                isSuperCall: isSuperCall,
                supertypeSymbols: supertypeSymbols,
                ctx: request.ctx,
                locals: locals,
                sema: request.sema,
                interner: request.interner,
                callShapeMatches: callShapeMatches,
                requiresInfix: request.ast.arena.isInfixCall(request.id)
            )
        }

        var allCandidates: [SymbolID]
        if isClassNameReceiver {
            let companions = classNameCompanionSymbols(
                owner: classNameReceiverNominalSymbol, request: request
            )
            let classNameReceiverBlockSymbol = companions.block
            let classNameReceiverSourceCompanionSymbol = companions.source
            let classNameReceiverCompanionSymbol = classNameReceiverBlockSymbol
                ?? classNameReceiverSourceCompanionSymbol
            let companionExtensionReceiverType = classNameReceiverNominalSymbol.flatMap { owner in
                request.sema.symbols.symbol(owner).map { _ in
                    request.sema.types.make(.classType(ClassType(
                        classSymbol: owner,
                        args: [],
                        nullability: .nonNull
                    )))
                }
            }
            if let companionSymbol = classNameReceiverCompanionSymbol {
                let companionTypeForExtensionLookup = request.sema.types.make(.classType(ClassType(classSymbol: companionSymbol, args: [], nullability: .nonNull)))

                // Explicit calls are invocations, not property reads.
                // Defer their direct companion property to callable
                // applicability after collecting function candidates.
                var explicitPropertyReceiver: TypeID?
                if request.args.isEmpty || request.ast.arena.isExplicitCall(request.id) {
                    let directPropertyReceivers = [
                        classNameReceiverBlockSymbol.map { ($0, companionTypeForExtensionLookup) },
                        classNameReceiverSourceCompanionSymbol.map { symbol in
                            (symbol, request.sema.types.make(.classType(ClassType(
                                classSymbol: symbol, args: [], nullability: .nonNull
                            ))))
                        },
                    ].compactMap { $0 }
                    let directProperty = directPropertyReceivers.first { _, receiverType in
                        driver.helpers.lookupMemberProperty(
                            named: request.calleeName,
                            receiverType: receiverType,
                            sema: request.sema
                        ) != nil
                    }.flatMap { _, receiverType in
                        driver.helpers.lookupMemberProperty(
                            named: request.calleeName,
                            receiverType: receiverType,
                            sema: request.sema
                        ).map { ($0, receiverType) }
                    }
                    if let (_, propertyReceiverType) = directProperty,
                       request.ast.arena.isExplicitCall(request.id)
                    {
                        explicitPropertyReceiver = propertyReceiverType
                    } else if let (propResult, propertyReceiverType) = directProperty {
                        let propSymbol = propResult.symbol
                        let propType = propResult.type
                        if let propSym = request.sema.symbols.symbol(propSymbol),
                           !request.ctx.visibilityChecker.isAccessible(
                               propSym,
                               fromFile: request.ctx.currentFileID,
                               enclosingClass: request.ctx.enclosingClassSymbol
                           )
                        {
                            driver.helpers.emitVisibilityError(for: propSym, name: request.interner.resolve(request.calleeName), range: request.range, diagnostics: request.ctx.sema.diagnostics)
                            return ([], companionReceiverType, driver.helpers.bindAndReturnErrorType(request.id, sema: request.sema))
                        }
                        driver.helpers.checkDeprecation(
                            for: propSymbol,
                            sema: request.sema,
                            interner: request.interner,
                            range: request.range,
                            diagnostics: request.ctx.sema.diagnostics
                        )
                        driver.helpers.checkOptIn(
                            for: propSymbol,
                            ctx: request.ctx,
                            range: request.range,
                            diagnostics: request.ctx.sema.diagnostics
                        )
                        request.sema.bindings.bindExprType(request.receiverID, type: propertyReceiverType)
                        request.sema.bindings.bindIdentifier(request.id, symbol: propSymbol)
                        request.sema.bindings.bindExprType(request.id, type: propType)
                        return ([], companionReceiverType, propType)
                    }

                    if request.args.isEmpty, explicitPropertyReceiver == nil,
                       let sourceCompanion = classNameReceiverSourceCompanionSymbol,
                       sourceCompanion != classNameReceiverBlockSymbol
                    {
                        let sourceCompanionType = request.sema.types.make(.classType(ClassType(
                            classSymbol: sourceCompanion, args: [], nullability: .nonNull
                        )))
                        if let extensionPropertyType = resolveExtensionPropertyGetter(
                            id: request.id,
                            calleeName: request.calleeName,
                            range: request.range,
                            receiverType: sourceCompanionType,
                            expectedType: request.expectedType,
                            ctx: request.ctx
                        ) {
                            request.sema.bindings.bindExprType(request.receiverID, type: sourceCompanionType)
                            request.sema.bindings.bindExprType(request.id, type: extensionPropertyType)
                            return ([], sourceCompanionType, extensionPropertyType)
                        }
                    }
                    if request.args.isEmpty, explicitPropertyReceiver == nil,
                       let ownerReceiverType = companionExtensionReceiverType,
                       let extensionPropertyType = resolveExtensionPropertyGetter(
                           id: request.id,
                           calleeName: request.calleeName,
                           range: request.range,
                           receiverType: ownerReceiverType,
                           expectedType: request.expectedType,
                           ctx: request.ctx,
                           invocationCandidateFilter: { candidate in
                               self.isCompanionExtension(candidate, ctx: request.ctx)
                           }
                       )
                    {
                        companionReceiverType = ownerReceiverType
                        request.sema.bindings.bindExprType(request.receiverID, type: ownerReceiverType)
                        request.sema.bindings.bindExprType(request.id, type: extensionPropertyType)
                        return ([], companionReceiverType, extensionPropertyType)
                    }
                }

                let directMembers = directClassNameCompanionMembers(companions: companions, request: request)
                var companionCandidates = directMembers.candidates
                var selectedCompanionReceiverType = directMembers.receiverType
                if companionCandidates.isEmpty {
                    companionCandidates = collectWorkerMemberCandidates(
                        named: request.calleeName,
                        receiverType: companionTypeForExtensionLookup,
                        sema: request.sema,
                        interner: request.interner
                    )
                }
                if companionCandidates.isEmpty {
                    companionCandidates = collectDispatchReceiverMemberExtensionCandidates(
                        named: request.calleeName,
                        extensionReceiverType: companionTypeForExtensionLookup,
                        ctx: request.ctx
                    )
                }
                if companionCandidates.isEmpty,
                   let ownerReceiverType = companionExtensionReceiverType
                {
                    companionCandidates = companionExtensionFunctionCandidates(
                        named: request.calleeName,
                        ownerReceiverType: ownerReceiverType,
                        ctx: request.ctx
                    )
                    if !companionCandidates.isEmpty {
                        selectedCompanionReceiverType = ownerReceiverType
                    }
                }
                let syntheticCompanionCandidates = {
                    request.sema.symbols.lookupByShortName(request.calleeName).filter { candidate in
                        guard let symbol = request.sema.symbols.symbol(candidate),
                              symbol.kind == .function,
                              symbol.flags.contains(.synthetic),
                              let signature = request.sema.symbols.functionSignature(for: candidate),
                              let recv = signature.receiverType
                        else {
                            return false
                        }
                        guard self.isUnsignedRandomExtensionVisible(symbol, named: request.calleeName, ctx: request.ctx) else {
                            return false
                        }
                        return self.extensionSyntheticFallbackReceiverMatches(
                            callSiteReceiver: companionTypeForExtensionLookup,
                            declaredReceiver: recv,
                            sema: request.sema
                        )
                    }
                }
                if companionCandidates.isEmpty {
                    companionCandidates = request.ctx.cachedScopeLookup(request.calleeName, matching: { candidate in
                        guard let symbol = request.ctx.cachedSymbol(candidate),
                              symbol.kind == .function,
                              let signature = request.sema.symbols.functionSignature(for: candidate),
                              let recv = signature.receiverType
                        else { return false }
                        return extensionSyntheticFallbackReceiverMatches(
                            callSiteReceiver: companionTypeForExtensionLookup,
                            declaredReceiver: recv,
                            sema: request.sema
                        )
                    })
                    if !companionCandidates.isEmpty {
                        // A scoped supertype-receiver extension (e.g.
                        // `fun Base64.encode` resolved through companion
                        // `Default`) satisfies this lookup, but the companion's
                        // synthetic members (inherited `Base64.encode(ByteArray)`)
                        // are still valid targets: keep them in the same set so
                        // member calls are not shadowed by the extension.
                        for candidate in syntheticCompanionCandidates() where !companionCandidates.contains(candidate) {
                            companionCandidates.append(candidate)
                        }
                    }
                }
                if companionCandidates.isEmpty {
                    companionCandidates = syntheticCompanionCandidates()
                }
                if !companionCandidates.isEmpty,
                   selectedCompanionReceiverType == nil
                {
                    selectedCompanionReceiverType = companionTypeForExtensionLookup
                }
                if let selectedCompanionReceiverType {
                    companionReceiverType = selectedCompanionReceiverType
                    request.sema.bindings.bindExprType(request.receiverID, type: selectedCompanionReceiverType)
                }
                if let propertyReceiverType = explicitPropertyReceiver {
                    let memberFunctions = driver.helpers.collectMemberFunctionCandidates(
                        named: request.calleeName,
                        receiverType: selectedCompanionReceiverType ?? propertyReceiverType,
                        sema: request.sema, interner: request.interner
                    )
                    let applicableMemberFunction = memberFunctions.contains { candidate in
                        companionCandidates.contains(candidate)
                            && extensionCandidateMatchesCallShape(
                                candidate, request: request, argumentTypes: argTypes,
                                receiverType: selectedCompanionReceiverType ?? propertyReceiverType
                            )
                    }
                    if !applicableMemberFunction {
                        var invocationLocals = locals
                        if let result = tryInferCallableMemberPropertyInvocation(
                            request, memberLookupType: propertyReceiverType, argTypes: argTypes,
                            isClassNameReceiver: false, locals: &invocationLocals
                        ) {
                            request.sema.bindings.bindExprType(request.receiverID, type: propertyReceiverType)
                            return ([], propertyReceiverType, result)
                        }
                    }
                }
                allCandidates = companionCandidates
            } else {
                if let ownerReceiverType = companionExtensionReceiverType {
                    if request.args.isEmpty,
                       let extensionPropertyType = resolveExtensionPropertyGetter(
                           id: request.id,
                           calleeName: request.calleeName,
                           range: request.range,
                           receiverType: ownerReceiverType,
                           expectedType: request.expectedType,
                           ctx: request.ctx,
                           invocationCandidateFilter: { candidate in
                               self.isCompanionExtension(candidate, ctx: request.ctx)
                           }
                       )
                    {
                        companionReceiverType = ownerReceiverType
                        request.sema.bindings.bindExprType(request.receiverID, type: ownerReceiverType)
                        request.sema.bindings.bindExprType(request.id, type: extensionPropertyType)
                        return ([], companionReceiverType, extensionPropertyType)
                    }
                    allCandidates = companionExtensionFunctionCandidates(
                        named: request.calleeName,
                        ownerReceiverType: ownerReceiverType,
                        ctx: request.ctx
                    )
                    if !allCandidates.isEmpty {
                        companionReceiverType = ownerReceiverType
                        request.sema.bindings.bindExprType(request.receiverID, type: ownerReceiverType)
                    }
                } else {
                    allCandidates = []
                }
            }
        } else {
            let allowedOwnerSymbols = isSuperCall && !supertypeSymbols.isEmpty ?
                supertypeSymbols : nil
            let hasScopedExactRangeExtension = rangeSourceMemberLookupType.map { sourceReceiverType in
                guard isSourceBackedProgressionExtremum,
                      let sourceReceiverSymbol = driver.helpers.nominalSymbol(
                    of: request.sema.types.makeNonNullable(sourceReceiverType),
                    types: request.sema.types
                ) else {
                    return false
                }
                return request.ctx.cachedScopeLookup(request.calleeName).contains { candidate in
                    guard let symbol = request.sema.symbols.symbol(candidate),
                          symbol.kind == .function,
                          !symbol.flags.contains(.synthetic),
                          let signature = request.sema.symbols.functionSignature(for: candidate),
                          signature.parameterTypes.count == request.args.count,
                          let declaredReceiver = signature.receiverType,
                          let declaredReceiverSymbol = driver.helpers.nominalSymbol(
                              of: request.sema.types.makeNonNullable(declaredReceiver),
                              types: request.sema.types
                          )
                    else {
                        return false
                    }
                    return declaredReceiverSymbol == sourceReceiverSymbol
                }
            } ?? false
            let rangeSourceCandidates = hasScopedExactRangeExtension
                ? []
                : declaredRangeCandidates ?? rangeSourceMemberLookupType.map {
                    collectRangeSourceExtensionCandidates(
                        named: request.calleeName,
                        receiverType: $0,
                        sema: request.sema,
                        interner: request.interner
                    )
                } ?? []
            // A concrete member must win before package extensions. The
            // imported package declarations may have the same semantic parent,
            // so determine ownership from the declaration FQN.
            let nominalRangeMembers: [SymbolID] = {
                guard !rangeSourceCandidates.isEmpty, request.args.isEmpty,
                      request.ast.arena.isExplicitCall(request.id),
                      let owner = driver.helpers.nominalSymbol(
                          of: memberLookupType, types: request.sema.types
                      ),
                      let ownerFQName = request.sema.symbols.symbol(owner)?.fqName
                else { return [] }
                let memberFQName = ownerFQName + [request.calleeName]
                let members = driver.helpers.collectMemberFunctionCandidates(
                    named: request.calleeName, receiverType: memberLookupType, sema: request.sema,
                    interner: request.interner
                ).filter { candidate in
                    request.sema.symbols.symbol(candidate)?.fqName == memberFQName
                        && request.sema.symbols.isSourceBackedSymbol(candidate)
                        && !request.sema.symbols.isSyntheticStubSymbol(candidate)
                        && request.sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil
                        && extensionCandidateMatchesCallShape(
                            candidate, request: request, argumentTypes: argTypes, receiverType: memberLookupType
                        )
                }
                return request.ctx.filterByVisibility(members).0
            }()
            let rangeReceiverKind = MemberRuntimeDispatch.rangeReceiverKind(
                receiverExpr: request.receiverID,
                receiverType: lookupReceiverType,
                sema: request.sema,
                interner: request.interner
            )
            func scopedRangeCandidates(receiverType: TypeID) -> [SymbolID] {
                collectScopedRangeUserExtensionCandidates(
                    named: request.calleeName,
                    receiverType: receiverType,
                    ctx: request.ctx,
                    sema: request.sema,
                    interner: request.interner
                )
            }
            func matchesScopedRangeArgumentLabel(_ signature: FunctionSignature) -> Bool {
                guard let label = request.args[0].label else { return true }
                guard signature.valueParameterSymbols.count == 1,
                      let parameter = request.sema.symbols.symbol(signature.valueParameterSymbols[0])
                else {
                    return false
                }
                return parameter.name == label
            }
            let scopedRangeUserCandidates: [SymbolID] = if request.calleeName == request.knownNames.contains,
                                                               let rangeSourceMemberLookupType,
                                                               rangeReceiverKind == .intRange
            {
                scopedRangeCandidates(receiverType: rangeSourceMemberLookupType).filter { candidate in
                    guard isIntRangeCrossTypeContainsCandidate(candidate, sema: request.sema),
                          request.args.count == 1,
                          argTypes.count == 1,
                          let signature = request.sema.symbols.functionSignature(for: candidate),
                          signature.parameterTypes[0] == argTypes[0]
                    else {
                        return false
                    }
                    return matchesScopedRangeArgumentLabel(signature)
                }
            } else if request.calleeName == request.knownNames.contains,
                      let rangeSourceMemberLookupType,
                      rangeReceiverKind == .uintRange
            {
                scopedRangeCandidates(receiverType: rangeSourceMemberLookupType).filter { candidate in
                    guard isUIntRangeCrossTypeContainsCandidate(candidate, sema: request.sema),
                          request.args.count == 1,
                          argTypes.count == 1,
                          let signature = request.sema.symbols.functionSignature(for: candidate),
                          signature.parameterTypes[0] == argTypes[0]
                    else {
                        return false
                    }
                    return matchesScopedRangeArgumentLabel(signature)
                }
            } else if request.calleeName == request.knownNames.contains,
                      let rangeSourceMemberLookupType,
                      rangeReceiverKind == .longRange,
                      !isLongRangeLiteralContainsCall
            {
                scopedRangeCandidates(receiverType: rangeSourceMemberLookupType).filter { candidate in
                    guard request.args.count == 1,
                          argTypes.count == 1,
                          let signature = request.sema.symbols.functionSignature(for: candidate),
                          signature.parameterTypes.count == 1,
                          signature.parameterTypes[0] == argTypes[0],
                          [request.sema.types.byteType, request.sema.types.intType, request.sema.types.shortType]
                              .contains(signature.parameterTypes[0])
                    else {
                        return false
                    }
                    return matchesScopedRangeArgumentLabel(signature)
                }
            } else if request.calleeName == request.knownNames.contains,
                      let rangeSourceMemberLookupType,
                      rangeReceiverKind == .ulongRange,
                      wideRangeLiteralMember == nil
            {
                scopedRangeCandidates(receiverType: rangeSourceMemberLookupType).filter {
                    extensionCandidateMatchesCallShape(
                        $0, request: request, argumentTypes: argTypes, receiverType: rangeSourceMemberLookupType
                    )
                }
            } else {
                []
            }
            let bundledStdlibCandidates = collectBundledStdlibExtensionCandidates(
                named: request.calleeName,
                receiverType: memberLookupType,
                sourceFile: request.ctx.currentASTFile,
                sema: request.sema,
                interner: request.interner
            )
            let primitiveArraySourceCandidates = collectPrimitiveArraySourceMembers(
                named: request.calleeName,
                receiverType: memberLookupType,
                sema: request.sema,
                interner: request.interner
            )
            let arrayConversionSourceCandidates = collectArraySourceBackedCandidates(
                named: request.calleeName,
                receiverType: memberLookupType,
                arguments: request.args,
                ctx: request.ctx,
                sema: request.sema,
                interner: request.interner
            )
            var mutableMapPutAllSourceCandidates: [SymbolID] = []
            if request.calleeName == request.knownNames.putAll,
               ReceiverClassifier(sema: request.sema, interner: request.interner).isMutableMapType(memberLookupType),
               request.args.count == 1,
               let argumentType = argTypes.first,
               !ReceiverClassifier(sema: request.sema, interner: request.interner).isMapLikeCollectionType(argumentType)
            {
                let argumentExpr = request.args[0].expr
                let isArrayArgument = ReceiverClassifier(sema: request.sema, interner: request.interner)
                    .isArrayLikeReceiver(receiverID: argumentExpr)
                let isSequenceArgument = ReceiverClassifier(sema: request.sema, interner: request.interner)
                    .isSequenceLikeType(argumentType)
                mutableMapPutAllSourceCandidates = request.sema.symbols.lookupAll(
                    fqName: request.knownNames.kotlinCollectionsPackage + [request.calleeName]
                ).filter { candidate in
                    guard let candidateSymbol = request.sema.symbols.symbol(candidate),
                          candidateSymbol.kind == .function,
                          (!candidateSymbol.flags.contains(.synthetic)
                              || request.sema.symbols.isSourceBackedSymbol(candidate)),
                          let signature = request.sema.symbols.functionSignature(for: candidate),
                          let receiver = signature.receiverType,
                          signature.parameterTypes.count == 1,
                          let receiverSymbol = driver.helpers.nominalSymbol(of: receiver, types: request.sema.types),
                          let receiverInfo = request.sema.symbols.symbol(receiverSymbol),
                          let parameterSymbol = driver.helpers.nominalSymbol(
                              of: signature.parameterTypes[0], types: request.sema.types
                          ),
                          let parameterInfo = request.sema.symbols.symbol(parameterSymbol)
                    else {
                        return false
                    }
                    guard receiverInfo.fqName == request.knownNames.kotlinCollectionsMutableMapFQName else {
                        return false
                    }
                    if isArrayArgument {
                        return parameterInfo.fqName == request.knownNames.kotlinArrayFQName
                    }
                    if isSequenceArgument {
                        return parameterInfo.fqName == request.knownNames.kotlinSequenceFQName
                    }
                    return parameterInfo.fqName == request.knownNames.kotlinCollectionsIterableFQName
                }
            }
            let standardMemberCandidates: [SymbolID]
            let workerMemberCandidates = collectWorkerMemberCandidates(
                named: request.calleeName, receiverType: memberLookupType, sema: request.sema, interner: request.interner
            )
            // The argument is already contextualized to the member width. Consider the
            // actual receiver member before the package's narrower extensions.
            if let wideRangeLiteralMember {
                standardMemberCandidates = [wideRangeLiteralMember]
            } else if !workerMemberCandidates.isEmpty {
                standardMemberCandidates = workerMemberCandidates
            } else if !arrayConversionSourceCandidates.isEmpty {
                standardMemberCandidates = arrayConversionSourceCandidates
            } else if !mutableMapPutAllSourceCandidates.isEmpty {
                standardMemberCandidates = mutableMapPutAllSourceCandidates
            } else if !primitiveArraySourceCandidates.isEmpty {
                standardMemberCandidates = primitiveArraySourceCandidates
            } else if !scopedRangeUserCandidates.isEmpty {
                standardMemberCandidates = scopedRangeUserCandidates
            } else if !nominalRangeMembers.isEmpty {
                standardMemberCandidates = nominalRangeMembers
            } else if !rangeSourceCandidates.isEmpty {
                standardMemberCandidates = rangeSourceCandidates
            } else if !bundledStdlibCandidates.isEmpty {
                // Published nominal declarations have the ordinary member
                // tier. The old importless migration collector prefers the
                // current package and can otherwise hide a real member behind
                // its compatibility extension (including the extension's own
                // forwarding body). Keep that legacy collector for receivers
                // with no real member; ordinary failed applicability still
                // reaches the existing extension recovery.
                let members = driver.helpers.collectMemberFunctionCandidates(
                    named: request.calleeName,
                    receiverType: memberLookupType,
                    sema: request.sema,
                    allowedOwnerSymbols: allowedOwnerSymbols,
                    interner: request.interner
                )
                let hasRealMember = members.contains { candidate in
                    request.sema.symbols.isSourceBackedSymbol(candidate)
                        && !request.sema.symbols.isSyntheticStubSymbol(candidate)
                        && request.sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil
                        && !driver.helpers.declaresExtensionReceiver(
                            candidate, sema: request.sema, interner: request.interner
                        )
                }
                standardMemberCandidates = hasRealMember ? members : bundledStdlibCandidates
            } else {
                standardMemberCandidates = driver.helpers.collectMemberFunctionCandidates(
                    named: request.calleeName,
                    receiverType: memberLookupType,
                    sema: request.sema,
                    allowedOwnerSymbols: allowedOwnerSymbols,
                    interner: request.interner
                )
            }
            // Duration.toString(DurationUnit, Int) is a bundled source extension
            // that overloads Duration's ordinary zero-argument toString member.
            // Keep the source extension in the same candidate set when a member
            // with the same name already exists; otherwise the non-empty argument
            // call would stop at the zero-argument member and never reach the
            // normal extension fallback.
            let sourceBackedOverloads: [SymbolID] = {
                let memberName = request.interner.resolve(request.calleeName)
                guard memberName == "toString" || memberName == "replace"
                    || memberName == "encode" || memberName == "decode"
                    || memberName == "encodeToByteArray" || memberName == "encodeIntoByteArray"
                    || memberName == "decodeIntoByteArray" || memberName == "encodeToAppendable"
                else {
                    return []
                }
                if memberName == "toString" {
                    guard !request.args.isEmpty else { return [] }
                } else if memberName == "replace" {
                    // An empty member tier needs no contextual source injection.
                    // The ordinary scoped extension collector can supply it.
                    guard !standardMemberCandidates.isEmpty,
                          request.args.count == 2,
                          request.ast.arena.expr(request.args[1].expr)?.isLambdaOrCallableRef == true
                    else {
                        return []
                    }
                }
                let receiverForExtensionLookup = request.sema.types.makeNonNullable(memberLookupType)
                return request.sema.symbols.lookupByShortName(request.calleeName).filter { candidate in
                    guard request.sema.symbols.isSourceBackedSymbol(candidate),
                          let symbol = request.sema.symbols.symbol(candidate),
                          symbol.kind == .function,
                          let signature = request.sema.symbols.functionSignature(for: candidate),
                          let declaredReceiver = signature.receiverType,
                          signature.parameterTypes.count >= request.args.count
                    else {
                        return false
                    }
                    guard extensionSyntheticFallbackReceiverMatches(
                        callSiteReceiver: receiverForExtensionLookup,
                        declaredReceiver: declaredReceiver,
                        sema: request.sema
                    ) else {
                        return false
                    }
                    if memberName == "toString" {
                        // This compatibility lane is only for bundled member
                        // authority represented as an extension (e.g. Duration).
                        // Ordinary user/project extensions must pass lexical
                        // scope lookup after genuine member applicability.
                        let hasBundledSource = symbol.declSite.map {
                            driver.sourceManager?.hasBundledDeclarationAuthority(for: $0.start.file) == true
                        } == true
                        return !request.sema.symbols.isSyntheticStubSymbol(candidate)
                            && (hasBundledSource || request.sema.symbols.isImportedStdlibSymbol(candidate))
                    }
                    if memberName != "replace" {
                        return true
                    }

                    // String has a legacy member-shaped `replace(Regex, String)`
                    // candidate. Keep the bundled CharSequence transform overload
                    // beside it so its function parameter supplies the lambda's
                    // implicit `it` type before overload resolution rejects the
                    // String replacement candidate.
                    let knownNames = KnownCompilerNames(interner: request.interner)
                    func isNominalType(_ type: TypeID, fqName: [InternedString]) -> Bool {
                        guard let nominal = driver.helpers.nominalSymbol(of: type, types: request.sema.types),
                              let symbol = request.sema.symbols.symbol(nominal)
                        else {
                            return false
                        }
                        return symbol.fqName == fqName
                    }
                    guard request.args.count == 2,
                          signature.parameterTypes.count == 2,
                          isNominalType(declaredReceiver, fqName: knownNames.kotlinCharSequenceFQName),
                          isNominalType(signature.parameterTypes[0], fqName: knownNames.kotlinRegexFQName),
                          case let .functionType(transformType) = request.sema.types.kind(
                              of: request.sema.types.makeNonNullable(signature.parameterTypes[1])
                          ),
                          transformType.params.count == 1,
                          isNominalType(transformType.params[0], fqName: knownNames.kotlinTextMatchResultFQName),
                          isNominalType(transformType.returnType, fqName: knownNames.kotlinCharSequenceFQName)
                    else {
                        return false
                    }
                    return true
                }
            }()
            // Imported extensions can be reached both through the explicit
            // source-backed overload path above and through ordinary member
            // collection after the compact index restores their receiver
            // owner. Keep one instance of the same symbol so overload
            // resolution does not report a self-ambiguity.
            var seenMemberCandidates: Set<SymbolID> = []
            let unfilteredMemberCandidates = (sourceBackedOverloads + standardMemberCandidates).filter {
                seenMemberCandidates.insert($0).inserted
                    && primitiveCompareToCandidateMatches(
                        $0, calleeName: request.calleeName, receiverType: memberLookupType,
                        argTypes: argTypes, sema: request.sema
                    )
            }
            let memberCandidates = unfilteredMemberCandidates.filter {
                (!request.ast.arena.isExplicitCall(request.id) || !isSyntheticCharPropertyFacadeFunction($0, ctx: request.ctx))
                    && (!request.ast.arena.isInfixCall(request.id) || request.sema.symbols.symbol($0)?.flags.contains(.infixFunction) == true)
            }
            // KUU-4345: for primitive receivers the member probe also surfaces
            // kotlin/kotlin.ranges/kotlin.text package extensions as
            // pseudo-members. Those are really default-import-tier extensions,
            // so a scope-visible extension (same package, explicit or wildcard
            // import) must outrank them. Resolve through the ordinary
            // extension path when only pseudo-members remain applicable;
            // a genuinely applicable nominal member still owns its tier.
            let hasLexicalAggregateCallback = hasLexicalAggregateCallbackCandidate(
                named: request.calleeName, knownNames: request.knownNames,
                receiverType: memberLookupType, args: request.args,
                range: request.range, ctx: request.ctx, locals: locals
            )
            let effectiveMemberCandidates: [SymbolID] = {
                let primitiveProbePackages: [[InternedString]] = [
                    [request.knownNames.kotlin],
                    request.knownNames.kotlinRangesPackage,
                    request.knownNames.kotlinTextPackage,
                ]
                func isExtensionProbePseudoMember(_ candidate: SymbolID, includeRuntimeAliases: Bool) -> Bool {
                    guard let declaration = request.sema.symbols.symbol(candidate),
                          !declaration.flags.contains(.compilerDefinedMember),
                          request.sema.symbols.functionSignature(for: candidate)?.receiverType != nil,
                          request.sema.symbols.memberExtensionOwnerSymbol(for: candidate) == nil
                    else {
                        return false
                    }
                    // Extension lookup follows the declaration's package, not
                    // the receiver used as its semantic parent after import. A
                    // real compiler-defined member retains member priority even
                    // when its authored source keeps the package FQName.
                    // Primitive-array registry entries are also actual
                    // extension declarations, not receiver members.
                    // Header collection's runtime-link aliases represent a
                    // lexical extension, not a receiver-declared member.
                    // Keep their bootstrap fallback when no scoped extension
                    // applies, but never give the alias a nominal-tier advantage.
                    // These aggregate compatibility entries do not declare
                    // real receiver members. A visible user extension must
                    // be considered by ordinary scoped applicability.
                    let isAggregateCompatibilityEntry = hasLexicalAggregateCallback
                        && (isScopeExtensionCandidate(candidate, ctx: request.ctx)
                            || request.sema.symbols.isSyntheticStubSymbol(candidate))
                    return (includeRuntimeAliases && declaration.flags.contains(.extensionMemberAlias))
                        || primitiveArraySourceCandidates.contains(candidate)
                        || primitiveProbePackages.contains(Array(declaration.fqName.dropLast()))
                        || isAggregateCompatibilityEntry
                }
                func isExtensionProbePseudoMember(_ candidate: SymbolID) -> Bool {
                    isExtensionProbePseudoMember(candidate, includeRuntimeAliases: true)
                }
                // A deprecated HIDDEN member cannot shadow a visible extension.
                // Keep it when no extension applies so a standalone use still
                // receives the established hidden-deprecation diagnostic.
                let allMembersHidden = memberCandidates.allSatisfy {
                    isHiddenByDeprecationOrVersionAnnotation($0, symbols: request.sema.symbols)
                }
                guard !memberCandidates.isEmpty, !isSuperCall else {
                    return memberCandidates
                }
                let allMembersPseudo = memberCandidates.allSatisfy(isExtensionProbePseudoMember)
                let mixedPrimitiveNominalMembers: [SymbolID]? = {
                    guard !allMembersHidden, !allMembersPseudo,
                          case .primitive = request.sema.types.kind(of: request.sema.types.makeNonNullable(memberLookupType)),
                          request.ast.arena.isExplicitCall(request.id),
                          !request.ast.arena.isInfixCall(request.id),
                          request.explicitTypeArgs.isEmpty,
                          request.args.count == argTypes.count,
                          !request.args.contains(where: { argument in
                              argument.isSpread || argument.isTrailingLambda
                                  || request.ast.arena.expr(argument.expr)?.isLambdaOrCallableRef == true
                                  || request.ast.arena.isAnonymousFunction(argument.expr)
                                  || isInferableNestedCallExpr(argument.expr, ast: request.ast)
                          }),
                          !argTypes.contains(where: {
                              typeContainsErrorType($0, sema: request.sema)
                                  || request.sema.types.typeContainsAnyTypeParam($0)
                          })
                    else { return nil }
                    let nominalMembers = memberCandidates.filter { candidate in
                        !isExtensionProbePseudoMember(candidate)
                            || request.sema.symbols.symbol(candidate)?.flags.contains(.compilerDefinedMember) == true
                    }
                    guard !nominalMembers.isEmpty, nominalMembers.count < memberCandidates.count else {
                        return nil
                    }
                    return nominalMembers
                }()
                if let nominalMembers = mixedPrimitiveNominalMembers {
                    let call = preparedResolverCall(
                        candidates: nominalMembers,
                        args: request.args, argTypes: argTypes, range: request.range,
                        calleeName: request.calleeName, explicitTypeArgs: request.explicitTypeArgs,
                        ctx: request.ctx
                    )
                    // Probe without an expected return type. An applicable
                    // nominal overload (even an ambiguity or a mismatching
                    // result) must never fall through to an extension.
                    if !request.ctx.resolver.probeCall(
                        candidates: nominalMembers, call: call, expectedType: nil,
                        implicitReceiverType: memberLookupType, ctx: request.sema
                    ).viableCandidates.isEmpty {
                        return nominalMembers
                    }
                }
                let mixedPrimitiveMembersInapplicable = mixedPrimitiveNominalMembers != nil
                guard allMembersHidden || allMembersPseudo || mixedPrimitiveMembersInapplicable else {
                    return memberCandidates
                }
                // Only the newly recognized runtime-link aliases require a
                // genuinely lexical replacement. The existing primitive and
                // hidden-member recovery paths retain their old behavior.
                // collectExtensionCallCandidates also has importless recovery;
                // using that here can rediscover an alias alongside its own
                // source declaration and produce a false ambiguity.
                // In the mixed primitive case the genuine members have
                // already proved inapplicable; classify only its pseudo tier.
                let recoveryMembers = if let nominalMembers = mixedPrimitiveNominalMembers {
                    memberCandidates.filter { !nominalMembers.contains($0) }
                } else {
                    memberCandidates
                }
                let usesLegacyRecovery = allMembersHidden || recoveryMembers.allSatisfy {
                    isExtensionProbePseudoMember($0, includeRuntimeAliases: false)
                }
                let lexicalCandidates = usesLegacyRecovery ? nil : Set(request.ctx.scope.lookupMergingChain(request.calleeName))
                if lexicalCandidates?.isEmpty == true { return memberCandidates }
                func isPotentialExtensionReplacement(_ candidate: SymbolID) -> Bool {
                    if let lexicalCandidates {
                        guard lexicalCandidates.contains(candidate),
                              request.sema.symbols.symbol(candidate)?.flags.contains(.extensionMemberAlias) == false
                        else { return false }
                    }
                    if allMembersHidden || mixedPrimitiveMembersInapplicable {
                        let sema = request.sema
                        guard let declaration = sema.symbols.symbol(candidate),
                              !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols),
                              request.ctx.visibilityChecker.isAccessible(
                                  declaration, fromFile: request.ctx.currentFileID,
                                  enclosingClass: request.ctx.enclosingClassSymbol
                              )
                        else { return false }
                    }
                    return extensionCandidateMatchesCallShape(
                        candidate, request: request, argumentTypes: argTypes, receiverType: memberLookupType
                    )
                }
                let scopedExtensionCandidates = collectShapedExtensionCandidates(
                    on: memberLookupType, matching: isPotentialExtensionReplacement
                )
                let applicableScopedCandidates = scopedExtensionCandidates.filter(isPotentialExtensionReplacement)
                return applicableScopedCandidates.isEmpty ? memberCandidates : applicableScopedCandidates
            }()
            if !effectiveMemberCandidates.isEmpty {
                if let first = effectiveMemberCandidates.first,
                   let parentSymbol = request.sema.symbols.parentSymbol(for: first),
                   let ownerNominal = driver.helpers.nominalSymbol(of: memberLookupType, types: request.sema.types),
                   parentSymbol != ownerNominal,
                   request.sema.symbols.companionObjectSymbol(for: ownerNominal) == parentSymbol
                {
                    companionReceiverType = request.sema.types.make(.classType(ClassType(classSymbol: parentSymbol, args: [], nullability: .nonNull)))
                }
                allCandidates = effectiveMemberCandidates
            } else {
                let innerCtorCandidates = driver.helpers.collectInnerClassConstructorCandidates(
                    named: request.calleeName,
                    receiverType: memberLookupType,
                    sema: request.sema,
                    interner: request.interner
                )
                if !innerCtorCandidates.isEmpty {
                    allCandidates = innerCtorCandidates
                } else if let aliasConstructors = driver.helpers.collectInnerClassTypeAliasConstructorCandidates(
                    named: request.calleeName,
                    receiverType: memberLookupType,
                    explicitTypeArgs: request.explicitTypeArgs,
                    ctx: request.ctx,
                    interner: request.interner
                ) {
                    allCandidates = aliasConstructors.candidates
                    typeAliasConstructor = aliasConstructors.typeAliasConstructor
                } else {
                    if let callableReferenceFunctionType {
                        allCandidates = collectShapedExtensionCandidates(on: callableReferenceFunctionType) {
                            self.extensionCandidateMatchesCallShape(
                                $0, request: request, argumentTypes: argTypes,
                                receiverType: callableReferenceFunctionType, referenceLocals: locals
                            )
                        }
                    } else {
                        allCandidates = []
                    }
                    if allCandidates.isEmpty {
                        allCandidates = collectShapedExtensionCandidates(on: memberLookupType) {
                            self.extensionCandidateMatchesCallShape(
                                $0, request: request, argumentTypes: argTypes, receiverType: memberLookupType, referenceLocals: locals
                            )
                        }
                    }
                }
            }
        }
        if request.ast.arena.isExplicitCall(request.id) {
            allCandidates.removeAll { isSyntheticCharPropertyFacadeFunction($0, ctx: request.ctx) }
        }
        if request.ast.arena.isInfixCall(request.id), allCandidates.isEmpty {
            allCandidates = driver.helpers.collectMemberFunctionCandidates(
                named: request.calleeName, receiverType: memberLookupType,
                sema: request.sema, interner: request.interner
            ).filter {
                primitiveCompareToCandidateMatches(
                    $0, calleeName: request.calleeName, receiverType: memberLookupType,
                    argTypes: argTypes, sema: request.sema
                )
            }
            if allCandidates.isEmpty {
                allCandidates = collectExtensionCallCandidates(
                    named: request.calleeName, memberLookupType: memberLookupType,
                    isSuperCall: isSuperCall, supertypeSymbols: supertypeSymbols,
                    ctx: request.ctx, locals: locals, sema: request.sema, interner: request.interner
                )
            }
        }
        preferMutableMapCandidates(
            in: &allCandidates, request: request, memberLookupType: memberLookupType,
            requiresInlineOnlyRemove: false
        )

        return (allCandidates, companionReceiverType, nil)
    }


    func companionExtensionFunctionCandidates(
        named name: InternedString,
        ownerReceiverType: TypeID,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let sema = ctx.sema
        var candidates = ctx.cachedScopeLookup(name)
        for symbol in driver.companionExtensionFunctionDeclsByName[name] ?? []
        where !candidates.contains(symbol) {
            candidates.append(symbol)
        }
        return candidates.filter { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  sema.symbols.isFilePrivateTopLevelVisible(symbol, fileID: ctx.currentFileID),
                  isCompanionExtension(candidate, ctx: ctx),
                  let receiver = sema.symbols.functionSignature(for: candidate)?.receiverType
            else {
                return false
            }
            return extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: ownerReceiverType,
                declaredReceiver: receiver,
                sema: sema
            )
        }
    }

    func isCompanionExtension(_ symbolID: SymbolID, ctx: TypeInferenceContext) -> Bool {
        guard let symbol = ctx.sema.symbols.symbol(symbolID),
              let sourceFileID = symbol.declSite?.start.file,
              let file = ctx.ast.file(for: sourceFileID)
        else {
            return false
        }
        for declID in file.topLevelDecls {
            guard let decl = ctx.ast.arena.decl(declID) else { continue }
            switch decl {
            case let .funDecl(funDecl) where funDecl.range == symbol.declSite:
                return funDecl.modifiers.contains(.companion) && funDecl.receiverType != nil
            case let .propertyDecl(propertyDecl) where propertyDecl.range == symbol.declSite:
                return propertyDecl.modifiers.contains(.companion) && propertyDecl.receiverType != nil
            default:
                continue
            }
        }
        return false
    }
}
// swiftlint:enable cyclomatic_complexity file_length function_body_length
