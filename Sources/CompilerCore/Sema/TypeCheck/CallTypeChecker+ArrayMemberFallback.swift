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

    // Seed nested comparator factories before regular argument inference caches
    // their selector lambda without the Array receiver's element type (KUU-1248).
    func contextualizeArrayComparatorArgument(
        calleeName: InternedString, receiverID: ExprID, receiverType: TypeID,
        args: [CallArgument], ctx: TypeInferenceContext, locals: inout LocalBindings
    ) {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        guard calleeName == knownNames.sortedWith, args.count == 1,
              let (_, receiverSymbol) = resolveClassTypeSymbol(
                  sema.types.makeNonNullable(receiverType), sema: sema
              ),
              receiverSymbol.fqName == knownNames.kotlinArrayFQName,
              ctx.ast.arena.expr(args[0].expr)?.isLambdaOrCallableRef != true,
              let comparatorSymbol = sema.symbols.lookup(fqName: [
                  interner.intern("kotlin"), interner.intern("Comparator"),
              ])
        else { return }
        let elementType = arrayFallbackElementType(receiverID: receiverID, sema: sema, interner: interner)
        let expected = sema.types.make(.classType(ClassType(
            classSymbol: comparatorSymbol, args: [.in(elementType)], nullability: .nonNull
        )))
        _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: expected)
    }

    // Recheck the callback with the solved accumulator type. Imported generic
    // parameters otherwise survive in lambda locals and lose numeric boxing.
    func contextualizeArrayReduceRightLambda(
        args: [CallArgument], resolved: ResolvedCall,
        ctx: TypeInferenceContext, locals: inout LocalBindings
    ) {
        let sema = ctx.sema
        let knownNames = KnownCompilerNames(interner: ctx.interner)
        guard let chosen = resolved.chosenCallee,
              let symbol = sema.symbols.symbol(chosen),
              symbol.name == knownNames.reduceRight,
              sema.symbols.isSourceBackedSymbol(chosen),
              symbol.fqName == [ctx.interner.intern("kotlin"), ctx.interner.intern("collections"), symbol.name],
              let signature = sema.symbols.functionSignature(for: chosen),
              let receiver = signature.receiverType,
              let receiverClass = driver.helpers.nominalSymbol(of: receiver, types: sema.types),
              sema.symbols.symbol(receiverClass)?.fqName == [ctx.interner.intern("kotlin"), ctx.interner.intern("Array")]
        else { return }
        let variables = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        for (index, argument) in args.enumerated() {
            guard case .lambdaLiteral = ctx.ast.arena.expr(argument.expr),
                  let parameterIndex = resolved.parameterMapping[index],
                  signature.parameterTypes.indices.contains(parameterIndex)
            else { continue }
            let expected = sema.types.substituteTypeParameters(
                in: signature.parameterTypes[parameterIndex],
                substitution: resolved.substitutedTypeArguments,
                typeVarBySymbol: variables
            )
            _ = driver.inferExpr(argument.expr, ctx: ctx, locals: &locals, expectedType: expected)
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
        // Kotlin hides FloatArray/DoubleArray.contains. Do not accept an
        // unresolved member and leave a dangling call for the linker.
        if calleeName == knownNames.contains,
           let receiverType = sema.bindings.exprTypes[receiverID],
           let (_, receiverSymbol) = resolveClassTypeSymbol(
               sema.types.makeNonNullable(receiverType), sema: sema
           ),
           receiverSymbol.fqName == knownNames.kotlinFloatArrayFQName
               || receiverSymbol.fqName == knownNames.kotlinDoubleArrayFQName
        {
            return nil
        }
        guard let memberTag = arrayMemberFallbackTag(calleeName, knownNames: knownNames) else {
            return nil
        }
        let fallbackDecision = requireLeanResult(LeanParser.arrayMemberFallbackDecision(
            memberTag: memberTag,
            argumentCount: min(args.count, Int(UInt8.max))
        ))
        guard fallbackDecision.isSupported, fallbackDecision.hasValidArity else { return nil }

        // KSP-687: primitive-array source members are bundled Kotlin extensions, not
        // unresolved members. Let ordinary overload resolution select the
        // source declaration so the legacy raw-array bridge cannot intercept
        // the call (especially joinToString(transform)).
        if !collectPrimitiveArraySourceMembers(
            named: calleeName,
            receiverType: sema.bindings.exprTypes[receiverID] ?? sema.types.anyType,
            sema: sema,
            interner: interner
        ).isEmpty {
            return nil
        }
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
        if calleeName == knownNames.copyOf, args.indices.contains(0) {
            inferArrayMemberIntArgument(args[0].expr, ctx: ctx, locals: &locals)
        } else if calleeName == knownNames.copyOfRange {
            for argument in args {
                inferArrayMemberIntArgument(argument.expr, ctx: ctx, locals: &locals)
            }
        }
        // The accumulator of `fold`/`foldIndexed` takes the type of the initial
        // value: typing it as `Any` makes a primitive accumulator arrive at the
        // operator lowering as a reference, so `DoubleArray.fold(0.0) { a, b -> a + b }`
        // reinterprets the accumulator's raw word as an Int.
        if (calleeName == knownNames.fold || calleeName == knownNames.foldIndexed), args.indices.contains(0) {
            _ = driver.inferExpr(
                args[0].expr,
                ctx: ctx,
                locals: &locals,
                expectedType: nil
            )
        }
        if let expectation = arrayMemberLambdaExpectation(
            calleeName: calleeName,
            knownNames: knownNames,
            argCount: args.count,
            receiverElementType: receiverElementType,
            sema: sema
        ),
            args.indices.contains(expectation.argumentIndex)
        {
            let lambdaArgExpr = args[expectation.argumentIndex].expr
            if let lambdaExpr = ctx.ast.arena.expr(lambdaArgExpr), lambdaExpr.isLambdaOrCallableRef {
                sema.bindings.markCollectionHOFLambdaExpr(lambdaArgExpr)
            }
            _ = driver.inferExpr(
                lambdaArgExpr,
                ctx: ctx,
                locals: &locals,
                expectedType: expectation.expectedType
            )
        }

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
        case knownNames.toList: 1
        case knownNames.toMutableList: 2
        case knownNames.copyOf: 3
        case knownNames.copyOfRange: 4
        case knownNames.copyInto: 5
        case knownNames.fill: 6
        case knownNames.size: 7
        case knownNames.get: 8
        case knownNames.contains: 9
        case knownNames.isEmpty: 10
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

    private func arrayMemberLambdaExpectation(
        calleeName: InternedString,
        knownNames: KnownCompilerNames,
        argCount: Int,
        receiverElementType: TypeID,
        sema: SemaModule
    ) -> (argumentIndex: Int, expectedType: TypeID)? {
        if calleeName == knownNames.copyOf, argCount == 2 {
            let expectedType = sema.types.make(.functionType(FunctionType(
                params: [sema.types.intType],
                returnType: receiverElementType,
                isSuspend: false,
                nullability: .nonNull
            )))
            return (argumentIndex: 1, expectedType: expectedType)
        }
        return nil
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

    private func isKFunctionReceiverType(
        _ receiverType: TypeID,
        sema: SemaModule
    ) -> Bool {
        guard let classType = resolveClassType(receiverType, sema: sema),
              let kFuncSym = sema.types.kFunctionInterfaceSymbol,
              classType.classSymbol == kFuncSym
        else {
            return false
        }
        return true
    }

    private func kFunctionReturnType(
        _ receiverType: TypeID,
        sema: SemaModule
    ) -> TypeID {
        guard let classType = resolveClassType(receiverType, sema: sema),
              classType.args.count == 1
        else {
            return sema.types.anyType
        }
        switch classType.args[0] {
        case let .out(t), let .invariant(t): return t
        default: return sema.types.anyType
        }
    }

    func tryKFunctionMemberFallback(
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
        guard !isClassNameReceiver else { return nil }
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        guard isKFunctionReceiverType(receiverType, sema: sema) else { return nil }
        let knownNames = KnownCompilerNames(interner: interner)
        switch calleeName {
        case knownNames.call:
            for arg in args {
                _ = driver.inferExpr(arg.expr, ctx: ctx, locals: &locals, expectedType: nil)
            }
            let returnType = kFunctionReturnType(receiverType, sema: sema)
            let finalType = safeCall ? sema.types.makeNullable(returnType) : returnType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        case knownNames.name:
            let resultType = sema.types.stringType
            let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        case knownNames.returnType:
            let kTypeSymbol = sema.symbols.lookup(fqName: [
                interner.intern("kotlin"),
                interner.intern("reflect"),
                interner.intern("KType"),
            ])
            let resultType = kTypeSymbol.map { symbol in
                sema.types.make(.classType(ClassType(
                    classSymbol: symbol,
                    args: [],
                    nullability: .nonNull
                )))
            } ?? sema.types.anyType
            let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        case knownNames.isSuspend:
            let resultType = sema.types.booleanType
            let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        case knownNames.parameters:
            let resultType = sema.types.anyType
            let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
            sema.bindings.bindExprType(id, type: finalType)
            return finalType
        default:
            return nil
        }
    }
}
