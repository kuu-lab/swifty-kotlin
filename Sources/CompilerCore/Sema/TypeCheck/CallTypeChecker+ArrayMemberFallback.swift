extension CallTypeChecker {
    // Array.fill consumes the invariant extension parameter rather than the
    // Array class parameter, so the ordinary member variance check misses it.
    func arrayFillHasWriteForbiddenProjection(
        chosenCallee: SymbolID, receiverType: TypeID, ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        guard let symbol = sema.symbols.symbol(chosenCallee),
              sema.symbols.isSourceBackedSymbol(chosenCallee),
              symbol.fqName == knownNames.kotlinCollectionsFillFQName
        else { return false }
        if let file = sema.symbols.sourceFileID(for: chosenCallee) ?? symbol.declSite?.start.file {
            guard ctx.visibilityChecker.sourceManager?.origin(of: file)?.isBundledStdlib == true else { return false }
        } else {
            guard sema.symbols.isImportedStdlibSymbol(chosenCallee) else { return false }
        }
        guard
              let declaredReceiver = sema.symbols.functionSignature(for: chosenCallee)?.receiverType,
              case let .classType(declared) = sema.types.kind(of: sema.types.makeNonNullable(declaredReceiver)),
              case let .classType(actual) = sema.types.kind(of: sema.types.makeNonNullable(receiverType)),
              sema.symbols.symbol(declared.classSymbol)?.fqName == knownNames.kotlinArrayFQName,
              sema.symbols.symbol(actual.classSymbol)?.fqName == knownNames.kotlinArrayFQName,
              actual.args.count == 1
        else { return false }
        switch actual.args[0] {
        case .out, .star:
            return true
        case .invariant, .in:
            return false
        }
    }

    func collectPrimitiveArraySourceMembers(
        named calleeName: InternedString,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        let knownNames = KnownCompilerNames(interner: interner)
        if sema.requiresResolvedLibraryCalls, calleeName == knownNames.withIndex {
            return []
        }
        guard knownNames.primitiveArraySourceMemberNames.contains(calleeName),
              let receiverClass = driver.helpers.nominalSymbol(of: sema.types.makeNonNullable(receiverType), types: sema.types),
              let receiverSymbol = sema.symbols.symbol(receiverClass),
              receiverSymbol.fqName.count == 2,
              receiverSymbol.fqName[0] == knownNames.kotlin,
              receiverSymbol.name != knownNames.array,
              knownNames.isArrayLikeName(receiverSymbol.name)
        else {
            return []
        }

        let sourceFQName = [
            knownNames.kotlin,
            knownNames.collections,
            calleeName,
        ]
        return sema.symbols.lookupAll(fqName: sourceFQName).filter { candidate in
            guard sema.symbols.isSourceBackedSymbol(candidate),
                  let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  let signatureReceiver = sema.symbols.functionSignature(for: candidate)?.receiverType,
                  let signatureClass = driver.helpers.nominalSymbol(of: sema.types.makeNonNullable(signatureReceiver), types: sema.types),
                  let signatureSymbol = sema.symbols.symbol(signatureClass)
            else {
                return false
            }
            return signatureSymbol.fqName == receiverSymbol.fqName
        }
    }

    func collectArraySourceBackedCandidates(
        named calleeName: InternedString,
        receiverType: TypeID,
        arguments: [CallArgument]? = nil,
        ctx: TypeInferenceContext,
        sema: SemaModule,
        interner: StringInterner
    ) -> [SymbolID] {
        let knownNames = KnownCompilerNames(interner: interner)
        guard knownNames.arraySourceBackedNames.contains(calleeName),
              let receiverClass = driver.helpers.nominalSymbol(of: sema.types.makeNonNullable(receiverType), types: sema.types),
              let receiverSymbol = sema.symbols.symbol(receiverClass),
              receiverSymbol.fqName.count == 2,
              receiverSymbol.fqName[0] == knownNames.kotlin,
              knownNames.isArrayLikeName(receiverSymbol.name)
        else {
            return []
        }

        let sourceFQName = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            calleeName,
        ]
        let sourceCandidates = sema.symbols.lookupAll(fqName: sourceFQName).filter { candidate in
            guard sema.symbols.isSourceBackedSymbol(candidate),
                  let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  let signatureReceiver = sema.symbols.functionSignature(for: candidate)?.receiverType,
                  let signatureClass = driver.helpers.nominalSymbol(of: sema.types.makeNonNullable(signatureReceiver), types: sema.types),
                  let signatureSymbol = sema.symbols.symbol(signatureClass)
            else {
                return false
            }
            return signatureSymbol.fqName == receiverSymbol.fqName
        }
        let userCandidates = ctx.cachedScopeLookup(calleeName).filter { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  sema.symbols.isSourceBackedSymbol(candidate),
                  Array(symbol.fqName.dropLast()) != Array(sourceFQName.dropLast()),
                  let declaredReceiver = sema.symbols.functionSignature(for: candidate)?.receiverType
            else {
                return false
            }
            return extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: sema.types.makeNonNullable(receiverType),
                declaredReceiver: declaredReceiver,
                sema: sema
            )
        }
        guard !userCandidates.isEmpty || !sourceCandidates.isEmpty else { return [] }
        let fixedArguments = arguments.flatMap { args in
            !args.isEmpty && !args.contains(where: \.isSpread) ? args : nil
        }
        let hasSingleArgument = fixedArguments?.count == 1
        let argumentLabel = hasSingleArgument ? arguments?.first?.label : nil
        let candidates = userCandidates + sourceCandidates
        if let arguments, !userCandidates.isEmpty, !sourceCandidates.isEmpty,
           let applicableTier = applicableArrayExtensionTier(
               candidates, named: calleeName, arguments: arguments, ctx: ctx,
               receiverType: sema.types.makeNonNullable(receiverType)
           ) {
            return applicableTier
        }
        let preferred: Set<SymbolID>
        if fixedArguments != nil, !userCandidates.isEmpty, !sourceCandidates.isEmpty {
            let candidateIDs = Set(candidates)
            // Use the ordinary value lookup order, including single-name
            // imports before package declarations. Equal-tier overloads
            // are kept together for normal ambiguity checking.
            preferred = Set(ctx.valueScopeLookup(calleeName, matching: { candidate in
                guard candidateIDs.contains(candidate),
                      let symbol = sema.symbols.symbol(candidate)
                else { return false }
                return !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
                    && ctx.visibilityChecker.isAccessible(
                        symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                    )
            }).matches)
        } else {
            preferred = []
        }
        func plannerCandidate(
            _ candidate: SymbolID,
            isUserCandidate: Bool
        ) -> LeanArraySourceBackedCandidatesPlanner.Candidate {
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let receiver = signature.receiverType
            else {
                preconditionFailure("Array source-backed candidate lost its function signature")
            }
            let labelMatches: Bool
            var parameterTypes = signature.parameterTypes
            if let fixedArguments, fixedArguments.count > 1 {
                // Compare types in call order after the ordinary mapper
                // validates labels and default availability. Keep omitted
                // parameter types in the key so differing full signatures
                // still compete normally.
                if signature.parameterTypes.count >= fixedArguments.count,
                   !signature.valueParameterIsVararg.contains(true),
                   let first = fixedArguments.first,
                   let callRange = ctx.ast.arena.exprRange(first.expr),
                   let mapping = parameterMappingForCallArguments(
                       fixedArguments, in: signature, callRange: callRange, ctx: ctx
                   ) {
                    let mappedIndices = fixedArguments.indices.compactMap { mapping[$0] }
                    let supplied = Set(mappedIndices)
                    labelMatches = mappedIndices.count == fixedArguments.count
                        && supplied.count == fixedArguments.count
                        && mappedIndices.allSatisfy { parameterTypes.indices.contains($0) }
                    if labelMatches {
                        let omitted = signature.parameterTypes.indices.filter { !supplied.contains($0) }
                        parameterTypes = (mappedIndices + omitted).map { signature.parameterTypes[$0] }
                    }
                } else {
                    labelMatches = false
                }
            } else if isUserCandidate, let argumentLabel {
                labelMatches = signature.valueParameterSymbols.first
                    .flatMap { sema.symbols.symbol($0)?.name } == argumentLabel
            } else {
                labelMatches = true
            }
            return LeanArraySourceBackedCandidatesPlanner.Candidate(
                symbol: candidate,
                hasTypeParameters: !signature.typeParameterSymbols.isEmpty,
                hasVararg: signature.valueParameterIsVararg.contains(true),
                isSuspend: signature.isSuspend,
                receiverType: receiver,
                contextReceiverTypes: signature.contextReceiverTypes,
                parameterTypes: parameterTypes,
                labelMatches: labelMatches
            )
        }
        if !preferred.isEmpty {
            var seen = Set<SymbolID>()
            let unique = candidates.filter { seen.insert($0).inserted }
            return LeanArraySourceBackedCandidatesPlanner.select(
                userCandidates: unique.filter(preferred.contains).map { plannerCandidate($0, isUserCandidate: true) },
                sourceCandidates: unique.filter { !preferred.contains($0) }.map { plannerCandidate($0, isUserCandidate: false) },
                shadowedSignatureArity: fixedArguments?.count ?? 0
            )
        }
        return LeanArraySourceBackedCandidatesPlanner.select(
            userCandidates: userCandidates.map { plannerCandidate($0, isUserCandidate: true) },
            sourceCandidates: sourceCandidates.map { plannerCandidate($0, isUserCandidate: false) },
            shadowedSignatureArity: 0
        )
    }

    /// Keep lexical tiers separate from within-tier specificity when the
    /// already-typed call can be probed without choosing a contextual type.
    private func applicableArrayExtensionTier(
        _ candidates: [SymbolID],
        named calleeName: InternedString,
        arguments: [CallArgument],
        ctx: TypeInferenceContext,
        receiverType: TypeID
    ) -> [SymbolID]? {
        let sema = ctx.sema
        let argTypes = arguments.compactMap { sema.bindings.exprTypes[$0.expr] }
        var seen = Set<SymbolID>()
        let unique = candidates.filter { seen.insert($0).inserted }
        guard unique.count > 1, arguments.count >= 2, arguments.count == argTypes.count,
              let first = arguments.first,
              let range = ctx.ast.arena.exprRange(first.expr),
              arguments.allSatisfy({ argument in
                  !argument.isSpread && !ctx.ast.arena.isAnonymousFunction(argument.expr)
                      && ctx.ast.arena.expr(argument.expr)?.isLambdaOrCallableRef != true
              }),
              argTypes.allSatisfy({ $0 != sema.types.errorType && $0 != sema.types.anyType
                  && !sema.types.typeContainsAnyTypeParam($0) })
        else { return nil }

        let signatures = unique.compactMap { sema.symbols.functionSignature(for: $0) }
        guard signatures.count == unique.count,
              Set(signatures.map { $0.parameterTypes.count }).count > 1,
              signatures.allSatisfy({ signature in
                  signature.typeParameterSymbols.isEmpty && signature.contextReceiverTypes.isEmpty
                      && !signature.valueParameterIsVararg.contains(true)
              })
        else { return nil }

        let call = CallExpr(
            range: range,
            calleeName: calleeName,
            args: zip(arguments, argTypes).map { argument, type in
                let literal = integerLiteralValues(argument.expr, ast: ctx.ast)
                return CallArg.source(
                    argument, type: type, callRange: range, ast: ctx.ast,
                    signedIntegerLiteral: literal.signed, unsignedIntegerLiteral: literal.unsigned
                )
            }
        )
        let visible = unique.filter { candidate in
            guard let symbol = sema.symbols.symbol(candidate) else { return false }
            return !isHiddenByDeprecationOrVersionAnnotation(candidate, symbols: sema.symbols)
                && ctx.visibilityChecker.isAccessible(
                    symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                )
        }
        let viable = Set(ctx.resolver.probeCall(
            candidates: visible, call: call, expectedType: nil,
            implicitReceiverType: receiverType, ctx: sema
        ).viableCandidates.map(\.symbol))
        let tier = Set(ctx.valueScopeLookup(calleeName, matching: viable.contains).matches)
        return tier.isEmpty ? nil : unique.filter(tier.contains)
    }

    func tryArrayMemberFallback(
        _ id: ExprID,
        calleeName: InternedString,
        isClassNameReceiver: Bool,
        safeCall: Bool,
        receiverID: ExprID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner

        guard !isClassNameReceiver,
              isArrayLikeReceiver(receiverID: receiverID, sema: sema, interner: interner)
        else {
            return nil
        }

        let knownNames = KnownCompilerNames(interner: interner)
        // Old libraries without the zero-argument kotlin.text declaration
        // carry only a CharArray bridge, never an arbitrary array conversion.
        if calleeName == knownNames.concatToString {
            guard let receiverType = sema.bindings.exprTypes[receiverID],
                  resolveClassTypeSymbol(receiverType, sema: sema)?.symbol.fqName == knownNames.kotlinCharArrayFQName
            else { return nil }
        }
        guard let memberTag = arrayMemberFallbackTag(calleeName, knownNames: knownNames) else {
            return nil
        }
        let fallbackDecision = requireLeanResult(LeanParser.arrayMemberFallbackDecision(
            memberTag: memberTag,
            argumentCount: min(args.count, Int(UInt8.max))
        ))
        guard fallbackDecision.isSupported, fallbackDecision.hasValidArity else { return nil }

        // Raw fallback names do not overlap the primitive-only registry.
        // Let the shared registry send declared overloads to ordinary resolution.
        if !collectArraySourceBackedCandidates(
            named: calleeName,
            receiverType: sema.bindings.exprTypes[receiverID] ?? sema.types.anyType,
            ctx: ctx,
            sema: sema,
            interner: interner
        ).isEmpty {
            return nil
        }

        let receiverElementType = arrayFallbackElementType(receiverID: receiverID, sema: sema, interner: interner)
        if fallbackDecision.returnsCollection {
            sema.bindings.markCollectionExpr(id)
        }

        let resultType = materializeArrayMemberResultType(
            resultKind: fallbackDecision.resultKind,
            receiverID: receiverID,
            elementType: receiverElementType,
            sema: sema,
            interner: interner
        )
        let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

    private func inferArrayMemberIntArgument(
        _ expression: ExprID,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) {
        let sema = ctx.sema
        let argumentType = driver.inferExpr(
            expression,
            ctx: ctx,
            locals: &locals,
            expectedType: sema.types.intType
        )
        driver.emitSubtypeConstraint(
            left: argumentType,
            right: sema.types.intType,
            range: ctx.ast.arena.exprRange(expression),
            solver: ConstraintSolver(),
            sema: sema,
            diagnostics: sema.diagnostics,
            diagnosticCode: "KSWIFTK-SEMA-0473",
            failureMessage: "Argument type mismatch."
        )
    }

    func isSupportedArrayMember(_ calleeName: InternedString, knownNames: KnownCompilerNames) -> Bool {
        knownNames.arrayFallbackMemberNames.contains(calleeName)
    }

    private func arrayMemberFallbackTag(
        _ calleeName: InternedString,
        knownNames: KnownCompilerNames
    ) -> UInt8? {
        guard isSupportedArrayMember(calleeName, knownNames: knownNames) else { return nil }
        return switch calleeName {
        case knownNames.copyOf: 3
        case knownNames.concatToString: 11
        default:
            nil
        }
    }

    private func materializeArrayMemberResultType(
        resultKind: UInt8,
        receiverID: ExprID,
        elementType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        switch resultKind {
        case 1:
            return sema.types.intType
        case 2:
            return sema.types.booleanType
        case 3:
            return sema.types.unitType
        case 4:
            return sema.types.stringType
        case 5:
            return elementType
        case 6:
            let receiverType = sema.bindings.exprTypes[receiverID]
                ?? sema.bindings.identifierSymbol(for: receiverID).flatMap { sema.symbols.propertyType(for: $0) }
                ?? sema.types.anyType
            return sema.types.makeNonNullable(receiverType)
        case 7:
            if let listSymbol = sema.symbols.lookupByShortName(interner.intern("List")).first {
                return sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.invariant(elementType)],
                    nullability: .nonNull
                )))
            }
            return sema.types.anyType
        case 8:
            if let mutableListSymbol = sema.symbols.lookupByShortName(interner.intern("MutableList")).first {
                return sema.types.make(.classType(ClassType(
                    classSymbol: mutableListSymbol,
                    args: [.invariant(elementType)],
                    nullability: .nonNull
                )))
            }
            return sema.types.anyType
        default:
            return sema.types.anyType
        }
    }

    private func arrayFallbackElementType(
        receiverID: ExprID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        let receiverType = sema.bindings.exprTypes[receiverID]
            ?? sema.bindings.identifierSymbol(for: receiverID).flatMap { sema.symbols.propertyType(for: $0) }
            ?? sema.types.anyType
        let nonNull = sema.types.makeNonNullable(receiverType)
        guard let (classType, symbol) = resolveClassTypeSymbol(nonNull, sema: sema) else {
            return sema.types.anyType
        }

        let knownNames = KnownCompilerNames(interner: interner)

        if symbol.name == knownNames.array, let firstArg = classType.args.first {
            return switch firstArg {
            case let .invariant(type), let .out(type), let .in(type):
                type
            case .star:
                sema.types.anyType
            }
        }

        return primitiveArrayElementType(
            className: symbol.name,
            sema: sema,
            interner: interner
        ) ?? sema.types.anyType
    }

    func primitiveArrayElementType(
        className: InternedString,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let knownNames = KnownCompilerNames(interner: interner)
        let primitiveMapping: [(InternedString, TypeID)] = [
            (knownNames.intArray, sema.types.intType),
            (knownNames.longArray, sema.types.longType),
            (knownNames.shortArray, sema.types.intType),
            (knownNames.byteArray, sema.types.intType),
            (knownNames.ubyteArray, sema.types.ubyteType),
            (knownNames.ushortArray, sema.types.ushortType),
            (knownNames.uintArray, sema.types.uintType),
            (knownNames.ulongArray, sema.types.ulongType),
            (knownNames.doubleArray, sema.types.doubleType),
            (knownNames.floatArray, sema.types.floatType),
            (knownNames.booleanArray, sema.types.booleanType),
            (knownNames.charArray, sema.types.charType),
        ]
        return primitiveMapping.first { $0.0 == className }?.1
    }
}
