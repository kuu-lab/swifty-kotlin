extension CallTypeChecker {
    func inferCallableReferenceMember(
        _ id: ExprID, functionType: FunctionType, calleeName: InternedString,
        args: [CallArgument], safeCall: Bool, ctx: TypeInferenceContext, locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let fqName = ["kotlin", "reflect", "KCallable"].map(ctx.interner.intern) + [calleeName]
        guard let member = sema.symbols.lookup(fqName: fqName),
              let info = sema.symbols.symbol(member) else { return nil }
        let memberName = ctx.interner.resolve(calleeName)
        let resultType: TypeID
        if info.kind == .property, args.isEmpty, let type = sema.symbols.propertyType(for: member) {
            resultType = type
        } else if memberName == "callBy" {
            guard args.count == 1,
                  let signature = sema.symbols.functionSignature(for: member),
                  let expected = signature.parameterTypes.first,
                  let callRange = ctx.ast.arena.exprRange(id),
                  parameterMappingForCallArguments(args, in: signature, callRange: callRange, ctx: ctx) != nil
            else { return nil }
            let checkpoint = sema.diagnostics.checkpoint()
            var probeLocals = locals
            let argument = args[0].expr
            let argumentType = driver.inferExpr(argument, ctx: ctx, locals: &probeLocals, expectedType: expected)
            driver.emitSubtypeConstraint(
                left: argumentType,
                right: expected,
                range: ctx.ast.arena.exprRange(argument),
                solver: ConstraintSolver(),
                sema: sema,
                diagnostics: sema.diagnostics
            )
            if argumentType == sema.types.errorType
                || typeContainsErrorType(argumentType, sema: sema)
                || sema.diagnostics.diagnostics.dropFirst(checkpoint).contains(where: { $0.severity == .error })
            {
                sema.diagnostics.rollback(to: checkpoint)
                var restoredLocals = locals
                _ = driver.inferExpr(argument, ctx: ctx, locals: &restoredLocals)
                sema.diagnostics.rollback(to: checkpoint)
                return nil
            }
            locals = probeLocals
            resultType = functionType.returnType
        } else if memberName == "call" {
            for arg in args {
                _ = driver.inferExpr(arg.expr, ctx: ctx, locals: &locals)
            }
            resultType = functionType.returnType
        } else { return nil }
        sema.bindings.bindIdentifier(id, symbol: member)
        let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }
}

extension CallTypeChecker {
    func comparisonSpecialCallKind(
        for calleeName: InternedString,
        argCount: Int,
        resolvedParamType: TypeID?,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> StdlibSpecialCallKind? {
        let visibleCandidates = ctx.filterByVisibility(ctx.cachedScopeLookup(calleeName)).visible
        let comparisonsPackage = [ctx.interner.intern("kotlin"), ctx.interner.intern("comparisons")]
        let symbols = ctx.sema.symbols
        var hasStdlibCandidate = false
        var hasOtherTopLevelCandidate = false
        for candidate in visibleCandidates {
            guard let signature = symbols.functionSignature(for: candidate),
                  signature.receiverType == nil
            else { continue }
            if symbols.symbol(candidate)?.fqName.starts(with: comparisonsPackage) == true {
                hasStdlibCandidate = true
            } else {
                hasOtherTopLevelCandidate = true
            }
        }

        let operation: UInt8 = switch ctx.interner.resolve(calleeName) {
        case "maxOf": 1
        case "minOf": 2
        default: 0
        }
        let types = ctx.sema.types
        let numericType: UInt8 = switch resolvedParamType {
        case types.intType: 1
        case types.longType: 2
        case types.doubleType: 3
        case types.floatType: 4
        case types.byteType: 5
        case types.shortType: 6
        default: 0
        }

        let kind = LeanParser.classifyStdlibComparisonCall(StdlibComparisonCallInput(
            shadowed: locals[calleeName] != nil ? 1 : 0,
            hasStdlibCandidate: hasStdlibCandidate ? 1 : 0,
            hasOtherTopLevelCandidate: hasOtherTopLevelCandidate ? 1 : 0,
            operation: operation,
            numericType: numericType,
            arity: UInt64(argCount)
        ))
        switch kind {
        case 0: return nil
        case 1: return .maxOfInt
        case 2: return .maxOfLong
        case 3: return .maxOfDouble
        case 4: return .maxOfFloat
        case 5: return .maxOfInt3
        case 6: return .maxOfLong3
        case 7: return .maxOfDouble3
        case 8: return .maxOfFloat3
        case 9: return .minOfInt
        case 10: return .minOfLong
        case 11: return .minOfDouble
        case 12: return .minOfFloat
        case 13: return .minOfByte
        case 14: return .minOfShort
        case 15: return .minOfInt3
        case 16: return .minOfLong3
        case 17: return .minOfDouble3
        case 18: return .minOfFloat3
        case 19: return .minOfByte3
        case 20: return .minOfShort3
        default: preconditionFailure("Invalid Lean stdlib comparison call kind: \(kind)")
        }
    }
}

final class FlowBuilderInferenceSession {
    let expectedElementType: TypeID?
    let outerThisSymbol: SymbolID?
    var emittedTypes: [TypeID] = []

    init(expectedElementType: TypeID?, outerThisSymbol: SymbolID?) {
        self.expectedElementType = expectedElementType
        self.outerThisSymbol = outerThisSymbol
    }

    func elementType(types: TypeSystem) -> TypeID {
        expectedElementType ?? (emittedTypes.isEmpty ? types.anyType : types.lub(emittedTypes))
    }
}

extension CallTypeChecker {
    func flowBuilderEmitHasReceiverMember(ctx: TypeInferenceContext, locals: LocalBindings) -> Bool {
        // Only a receiver introduced inside the builder lambda shadows the
        // FlowCollector. When `this` is still the receiver from the `flow { }`
        // boundary — e.g. the enclosing class, which
        // `syncingImplicitReceiver` can restore over the synthetic Any
        // placeholder — its `emit` member does not take precedence.
        if let session = ctx.flowBuilderInference,
           locals[ctx.interner.intern("this")]?.symbol == session.outerThisSymbol
        {
            return false
        }
        guard let receiverType = ctx.implicitReceiverType else { return false }
        return !driver.helpers.collectMemberFunctionCandidates(
            named: ctx.interner.intern("emit"),
            receiverType: ctx.sema.types.makeNonNullable(receiverType),
            sema: ctx.sema,
            interner: ctx.interner
        ).isEmpty
    }

    func isFlowCollectorType(_ type: TypeID, ctx: TypeInferenceContext) -> Bool {
        guard let classType = resolveClassType(type, sema: ctx.sema),
              let symbol = ctx.sema.symbols.symbol(classType.classSymbol)
        else { return false }
        return symbol.fqName == [
            ctx.interner.intern("kotlinx"), ctx.interner.intern("coroutines"),
            ctx.interner.intern("flow"), ctx.interner.intern("FlowCollector"),
        ]
    }

    func flowBuilderElementType(_ type: TypeID?, ctx: TypeInferenceContext) -> TypeID? {
        guard let type,
              case let .classType(classType) = ctx.sema.types.kind(of: type),
              let symbol = ctx.sema.symbols.symbol(classType.classSymbol),
              symbol.fqName == ["kotlinx", "coroutines", "flow", "Flow"].map(ctx.interner.intern),
              let argument = classType.args.first
        else { return nil }
        switch argument {
        case let .invariant(type), let .in(type), let .out(type):
            return type
        case .star:
            return nil
        }
    }

    func recordFlowBuilderEmission(_ type: TypeID, range: SourceRange?, ctx: TypeInferenceContext) {
        guard let session = ctx.flowBuilderInference,
              type != ctx.sema.types.errorType
        else { return }
        session.emittedTypes.append(type)
        if let expectedType = session.expectedElementType {
            driver.emitSubtypeConstraint(
                left: type, right: expectedType, range: range,
                solver: ConstraintSolver(), sema: ctx.sema,
                diagnostics: ctx.sema.diagnostics,
                diagnosticCode: "KSWIFTK-SEMA-0473",
                failureMessage: "Argument type mismatch."
            )
        }
    }

    func recordFlowBuilderEmitAll(_ id: ExprID, args: [CallArgument], ctx: TypeInferenceContext) {
        guard ctx.flowBuilderInference != nil,
              let binding = ctx.sema.bindings.callBinding(for: id),
              let symbol = ctx.sema.symbols.symbol(binding.chosenCallee),
              symbol.fqName == ["kotlinx", "coroutines", "flow", "emitAll"].map(ctx.interner.intern),
              ctx.sema.symbols.functionSignature(for: symbol.id)?.receiverType == nil,
              let argumentIndex = binding.parameterMapping.first(where: { $0.value == 0 })?.key,
              args.indices.contains(argumentIndex),
              let elementType = flowBuilderElementType(
                  ctx.sema.bindings.exprType(for: args[argumentIndex].expr), ctx: ctx
              )
        else { return }
        recordFlowBuilderEmission(elementType, range: ctx.ast.arena.exprRange(id), ctx: ctx)
    }
}

extension CallTypeChecker {
    static func jvmSequenceAggregateResultType(
        member: String,
        elementType: TypeID,
        sema: SemaModule
    ) -> TypeID? {
        guard case let .primitive(primitive, .nonNull) = sema.types.kind(of: elementType) else { return nil }
        guard let plan = LeanJVMSequenceAggregatePlanner.plan(
            member: member,
            projection: .typed,
            element: JVMSequenceAggregateElementKind(primitive)
        ) else { return nil }
        return plan.resultType.semaType(in: sema.types)
    }

}

extension CallTypeChecker {
    private static let jvmSequenceBuilderCandidateWidth = 9

    private static func jvmSequenceBuilderWireValue(_ name: InternedString?) -> UInt64 {
        guard let name else { return 0 }
        return UInt64(UInt32(bitPattern: name.rawValue))
    }

    func jvmSequenceBuilderName(_ name: InternedString?, ctx: TypeInferenceContext, locals: LocalBindings) -> InternedString? {
        let visible = name.map { ctx.filterByVisibility(ctx.cachedScopeLookup($0)).visible } ?? []
        var words: [UInt64] = [UInt64(visible.count)]
        words.reserveCapacity(1 + visible.count * Self.jvmSequenceBuilderCandidateWidth)
        for candidate in visible {
            let symbol = ctx.cachedSymbol(candidate)
            let standard = symbol?.declSite.map {
                driver.sourceManager?.origin(of: $0.start.file) == .residualStdlib
            } == true
            words.append(symbol == nil ? 0 : 1)
            words.append(symbol?.kind == .function ? 1 : 0)
            words.append(standard ? 1 : 0)
            words.append(symbol?.flags.contains(.synthetic) == true ? 1 : 0)
            words.append(Self.jvmSequenceBuilderWireValue(symbol?.name))
            let fqName = symbol?.fqName ?? []
            words.append(UInt64(fqName.count))
            for index in 0 ..< 3 {
                words.append(fqName.indices.contains(index) ? Self.jvmSequenceBuilderWireValue(fqName[index]) : 0)
            }
        }

        let knownNames = KnownCompilerNames(interner: ctx.interner)
        let result = requireLeanResult(LeanParser.jvmSequenceBuilderResolution(
            words: words,
            requiresResolvedLibraryCalls: ctx.sema.requiresResolvedLibraryCalls,
            hasName: name != nil,
            localShadowed: name.map { locals[$0] != nil } ?? false,
            kotlin: Self.jvmSequenceBuilderWireValue(knownNames.kotlin),
            sequences: Self.jvmSequenceBuilderWireValue(knownNames.sequences),
            sequenceName: Self.jvmSequenceBuilderWireValue(knownNames.sequenceFn),
            iteratorName: Self.jvmSequenceBuilderWireValue(knownNames.iterator)
        ))
        switch result.status {
        case 0:
            return nil
        case 1:
            guard let bits = UInt32(exactly: result.name) else {
                preconditionFailure("Lean JVM sequence-builder result does not fit an interned name")
            }
            return InternedString(rawValue: Int32(bitPattern: bits))
        default:
            preconditionFailure("Lean JVM sequence-builder resolution rejected a malformed candidate matrix")
        }
    }
}

extension CallTypeChecker {
    func inferMemberCallExpr(
        _ id: ExprID, receiverID: ExprID, calleeName: InternedString,
        args: [CallArgument], range: SourceRange, ctx: TypeInferenceContext,
        locals: inout LocalBindings, expectedType: TypeID?, explicitTypeArgs: [TypeID] = []
    ) -> TypeID {
        let knownNames = KnownCompilerNames(interner: ctx.interner)
        // Same foreign-typeParam guard as `inferCallExpr`: an enclosing
        // call's own inference variable must not reach the callee as a
        // same-symbol pin target (e.g. `xs.listOf(x.listOf(y))`).
        var memberExpectedType = expectedType
        if let expected = expectedType {
            memberExpectedType = dropForeignTypeParamExpectedType(expected, ctx: ctx)
        }
        let result = inferMemberCallImpl(
            id, receiverID: receiverID, calleeName: calleeName,
            args: args, range: range, ctx: ctx, locals: &locals,
            expectedType: memberExpectedType, explicitTypeArgs: explicitTypeArgs,
            safeCall: false
        )
        guard ctx.ast.arena.isInfixCall(id), result != ctx.sema.types.errorType else {
            return result
        }
        let isPrimitiveIntrinsic = isInfixPrimitiveIntrinsic(
            calleeName, receiverType: ctx.sema.bindings.exprType(for: receiverID), ctx: ctx
        )
        let isInfix: Bool
        if let binding = ctx.sema.bindings.callBindings[id] {
            let isUnsignedComparableCompareTo = isPrimitiveIntrinsic
                && calleeName == knownNames.compareTo
                && ctx.sema.symbols.parentSymbol(for: binding.chosenCallee) == ctx.sema.types.comparableInterfaceSymbol
            isInfix = ctx.sema.symbols.symbol(binding.chosenCallee)?.flags.contains(.infixFunction) == true
                || isUnsignedComparableCompareTo
        } else {
            isInfix = isPrimitiveIntrinsic
        }
        guard isInfix else {
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0307",
                "'infix' modifier is required on '\(ctx.interner.resolve(calleeName))'.",
                range: range
            )
            ctx.sema.bindings.bindExprType(id, type: ctx.sema.types.errorType)
            return ctx.sema.types.errorType
        }
        return result
    }

    func isInfixPrimitiveIntrinsic(
        _ calleeName: InternedString, receiverType: TypeID?, ctx: TypeInferenceContext
    ) -> Bool {
        let name = ctx.interner.resolve(calleeName)
        switch receiverType.map({ ctx.sema.types.kind(of: $0) }) {
        case .primitive(.int, .nonNull), .primitive(.long, .nonNull):
            return ["and", "or", "xor", "shl", "shr", "ushr"].contains(name)
        case .primitive(.boolean, .nonNull):
            return ["and", "or", "xor"].contains(name)
        case .primitive(.uint, .nonNull), .primitive(.ulong, .nonNull):
            return ["and", "or", "xor", "shl", "shr"].contains(name)
                || name == "compareTo"
        case .primitive(.ubyte, .nonNull), .primitive(.ushort, .nonNull):
            return ["and", "or", "xor", "shl", "shr"].contains(name)
        default:
            return false
        }
    }

    func inferSafeMemberCallExpr(
        _ id: ExprID, receiverID: ExprID, calleeName: InternedString,
        args: [CallArgument], range: SourceRange, ctx: TypeInferenceContext,
        locals: inout LocalBindings, expectedType: TypeID?, explicitTypeArgs: [TypeID] = []
    ) -> TypeID {
        inferMemberCallImpl(
            id, receiverID: receiverID, calleeName: calleeName,
            args: args, range: range, ctx: ctx, locals: &locals,
            expectedType: expectedType.flatMap {
                dropForeignTypeParamExpectedType($0, ctx: ctx)
            }, explicitTypeArgs: explicitTypeArgs,
            safeCall: true
        )
    }
}

extension CallTypeChecker.MemberCallCollectionFlowContext {
    private enum FoldTypeKind: UInt8 {
        case other = 0
        case nominal = 1
        case nothing = 2
    }

    func inferFoldAccumulatorType(initialType: TypeID, locals: inout LocalBindings) -> TypeID {
        guard let expectedType else {
            return initialType
        }
        let accumulatorType = sema.types.makeNonNullable(expectedType)
        var kinds: [UInt8] = []
        appendFoldTypeKinds(initialType, to: &kinds)
        let expectedStart = kinds.count
        appendFoldTypeKinds(accumulatorType, to: &kinds)
        guard let plan = LeanParser.runScan(FoldAccumulatorInput(
            kinds: kinds,
            expectedStart: UInt64(expectedStart),
            expectedHasTypeParameter: sema.types.typeContainsAnyTypeParam(accumulatorType)
        )) else {
            preconditionFailure("Lean fold accumulator planning is unavailable")
        }
        guard plan.retryWithExpected else {
            return initialType
        }
        let checkpoint = sema.diagnostics.checkpoint()
        let contextualInitialType = driver.inferExpr(
            args[0].expr,
            ctx: ctx,
            locals: &locals,
            expectedType: accumulatorType
        )
        let hasError = sema.diagnostics.diagnostics.dropFirst(checkpoint).contains { $0.severity == .error }
        let isSubtype = !hasError && sema.types.isSubtype(contextualInitialType, accumulatorType)
        let outcome = FoldContextualInitialInput(hasError: hasError, isSubtype: isSubtype)
        guard let result = LeanParser.runWordBatch([outcome])?.first else {
            preconditionFailure("Lean contextual fold inference planning is unavailable")
        }
        if result.acceptContextual {
            if let argumentRange = ast.arena.exprRange(args[0].expr) {
                for diagnostic in sema.diagnostics.removeErrorDiagnostics(containedIn: argumentRange)
                where diagnostic.code != "KSWIFTK-SEMA-INFER" || diagnostic.primaryRange != argumentRange {
                    sema.diagnostics.emit(diagnostic)
                }
            }
            return accumulatorType
        }
        sema.diagnostics.rollback(to: checkpoint)
        _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals)
        return initialType
    }

    private func appendFoldTypeKinds(_ type: TypeID, to kinds: inout [UInt8]) {
        // The bridge receives the root first, followed by the types reachable through class arguments.
        switch sema.types.kind(of: type) {
        case let .classType(classType):
            kinds.append(FoldTypeKind.nominal.rawValue)
            for argument in classType.args {
                switch argument {
                case let .invariant(inner), let .out(inner), let .in(inner):
                    appendFoldTypeKinds(inner, to: &kinds)
                case .star:
                    break
                }
            }
        case .nothing:
            kinds.append(FoldTypeKind.nothing.rawValue)
        default:
            kinds.append(FoldTypeKind.other.rawValue)
        }
    }
}

extension CallTypeChecker {
    func isNullableCollectionIsNullOrEmptyReceiver(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let (_, symbol) = resolveClassTypeSymbol(receiverType, sema: sema) else {
            return false
        }
        switch KnownCompilerNames(interner: interner).collectionKind(of: symbol) {
        case .map?, .set?, .array?, .list?, .collection?:
            return true
        case .sequence?, nil:
            return false
        }
    }
}

extension CallTypeChecker {
    func hasUserFloorDivExtension(
        _ request: MemberCallInferenceRequest,
        lookupReceiverType: TypeID,
        argTypes: [TypeID],
        locals: LocalBindings
    ) -> Bool {
        let receiver = request.sema.types.makeNonNullable(lookupReceiverType)
        let receiverIsPrimitive: Bool
        if case .primitive = request.sema.types.kind(of: receiver) {
            receiverIsPrimitive = true
        } else {
            receiverIsPrimitive = false
        }
        guard receiverIsPrimitive else {
            return requireLeanResult(LeanParser.primitiveFloorDivHasUserExtension(
                receiverIsPrimitive: false,
                candidateWords: []
            ))
        }
        let candidates = collectExtensionCallCandidates(
            named: request.calleeName,
            memberLookupType: lookupReceiverType,
            isSuperCall: false,
            supertypeSymbols: [],
            ctx: request.ctx,
            locals: locals,
            sema: request.sema,
            interner: request.interner,
            callShapeMatches: {
                self.extensionCandidateMatchesCallShape(
                    $0, request: request, argumentTypes: argTypes, receiverType: lookupReceiverType
                )
            },
            requiresInfix: request.ctx.ast.arena.isInfixCall(request.id)
        )
        let kotlinPackage = request.interner.intern("kotlin")
        return candidates.contains { candidate in
            let candidateWord: UInt64
            guard let symbol = request.sema.symbols.symbol(candidate) else {
                candidateWord = LeanParser.primitiveFloorDivOverrideCandidateWord(
                    symbolFound: false,
                    accessible: false,
                    callShapeMatches: false,
                    originKnown: false,
                    originIsUser: false,
                    fqNameFirstIsKotlin: false
                )
                return requireLeanResult(LeanParser.primitiveFloorDivHasUserExtension(
                    receiverIsPrimitive: true,
                    candidateWords: [candidateWord]
                ))
            }
            let accessible = request.ctx.visibilityChecker.isAccessible(
                symbol, fromFile: request.ctx.currentFileID, enclosingClass: request.ctx.enclosingClassSymbol
            )
            let callShapeMatches = accessible && extensionCandidateMatchesCallShape(
                candidate, request: request, argumentTypes: argTypes, receiverType: lookupReceiverType
            )
            var originKnown = false
            var originIsUser = false
            if let file = symbol.declSite?.start.file, let origin = driver.sourceManager?.origin(of: file) {
                originKnown = true
                originIsUser = origin == .user
            }
            candidateWord = LeanParser.primitiveFloorDivOverrideCandidateWord(
                symbolFound: true,
                accessible: accessible,
                callShapeMatches: callShapeMatches,
                originKnown: originKnown,
                originIsUser: originIsUser,
                fqNameFirstIsKotlin: symbol.fqName.first == kotlinPackage
            )
            return requireLeanResult(LeanParser.primitiveFloorDivHasUserExtension(
                receiverIsPrimitive: true,
                candidateWords: [candidateWord]
            ))
        }
    }
}

extension CallTypeChecker {
    private static let projectedReceiverVariance = requireLeanResult(LeanParser.projectedReceiverVariancePolicy())

    func allowsProjectedReceiverUnsafeVariance(
        _ candidate: SymbolID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        let policy = Self.projectedReceiverVariance
        if let externalLinkName = sema.symbols.externalLinkName(for: candidate),
           policy.externalLinks.contains(externalLinkName) {
            return true
        }

        guard let symbol = sema.symbols.symbol(candidate),
              let owner = ProjectedReceiverVariancePolicy.Owner(
                  memberFQName: symbol.fqName,
                  knownNames: KnownCompilerNames(interner: interner)
              ),
              let rule = policy.memberRules[owner]?[StringInternerKey(interner.resolve(symbol.name))]
        else {
            return false
        }

        return rule.allows(candidate, symbols: sema.symbols)
    }

    func makeProjectionViolationDiagnostic(
        candidates: [SymbolID],
        receiverType: TypeID,
        calleeName: InternedString,
        range: SourceRange,
        sema: SemaModule,
        interner: StringInterner
    ) -> Diagnostic? {
        var firstViolatedParamType: TypeID?
        var hasProjectionCompatibleCandidate = false

        for candidate in candidates {
            if allowsProjectedReceiverUnsafeVariance(candidate, sema: sema, interner: interner) {
                hasProjectionCompatibleCandidate = true
                continue
            }
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let varianceResult = sema.types.buildVarianceProjectionSubstitutions(
                      receiverType: receiverType,
                      signature: signature,
                      symbols: sema.symbols
                  )
            else {
                continue
            }

            if let violatingParamIndex = sema.types.checkVarianceViolationInParameters(
                signature: signature,
                writeForbiddenSymbols: varianceResult.writeForbiddenSymbols
            ) {
                if firstViolatedParamType == nil {
                    firstViolatedParamType = signature.parameterTypes[violatingParamIndex]
                }
            } else {
                hasProjectionCompatibleCandidate = true
            }
        }

        guard !hasProjectionCompatibleCandidate,
              let violatingParamType = firstViolatedParamType
        else {
            return nil
        }

        let renderedParamType = sema.types.displayName(
            of: violatingParamType,
            symbols: sema.symbols,
            interner: interner
        )
        return Diagnostic(
            severity: .error,
            code: "KSWIFTK-SEMA-VAR-OUT",
            message: "A type projection on the receiver prevents calling '\(interner.resolve(calleeName))'"
                + " because the type parameter appears in an 'in' position (parameter type '\(renderedParamType)').",
            primaryRange: range,
            secondaryRanges: []
        )
    }

}

extension CallTypeChecker {
    func validateReifiedTypeArguments(
        for callee: SymbolID,
        substitutedTypeArguments: [TypeVarID: TypeID],
        range: SourceRange,
        sema: SemaModule
    ) -> Bool {
        guard let signature = sema.symbols.functionSignature(for: callee) else { return true }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        var reifiedIndices = signature.reifiedTypeParameterIndices
        if sema.symbols.symbol(callee)?.fqName == ["kotlin", "arrayOf"].map(driver.interner.intern) {
            reifiedIndices.insert(0)
        }
        var hasInvalidArgument = false

        for index in reifiedIndices.sorted() {
            guard signature.typeParameterSymbols.indices.contains(index) else { continue }
            let typeParameter = signature.typeParameterSymbols[index]
            guard let typeVariable = typeVarBySymbol[typeParameter],
                  let typeArgument = substitutedTypeArguments[typeVariable]
            else {
                continue
            }

            if sema.types.containsCapturedTypes(typeArgument) {
                sema.diagnostics.error(
                    "KSWIFTK-SEMA-REIFIED",
                    "Cannot use '\(reifiedCapturedArgumentName(of: typeArgument, sema: sema))' as reified type parameter.",
                    range: range
                )
                hasInvalidArgument = true
                continue
            }

            guard case let .intersection(parts) = sema.types.kind(of: typeArgument) else {
                continue
            }

            let nonAnyParts = parts.filter { $0 != sema.types.anyType }
            if parts.count == 2, nonAnyParts.count == 1,
               case let .typeParam(parameter) = sema.types.kind(of: nonAnyParts[0]),
               parameter.capture == nil
            {
                continue
            }

            let parameterName = sema.symbols.symbol(typeParameter).map { driver.interner.resolve($0.name) } ?? "T"
            let renderedParts = parts.map { part in
                "'\(sema.types.displayName(of: part, symbols: sema.symbols, interner: driver.interner))'"
            }.joined(separator: " & ")
            sema.diagnostics.error(
                "KSWIFTK-SEMA-REIFIED",
                "Type argument for reified type parameter '\(parameterName)' was inferred to the intersection of [\(renderedParts)]. Reification of an intersection type results in the common supertype being used. This may lead to subtle issues and an explicit type argument is encouraged.",
                range: range
            )
            hasInvalidArgument = true
        }

        return !hasInvalidArgument
    }

    private func reifiedCapturedArgumentName(of type: TypeID, sema: SemaModule) -> String {
        func render(_ part: TypeID) -> String {
            sema.types.displayName(of: part, symbols: sema.symbols, interner: driver.interner)
        }
        guard case let .typeParam(parameter) = sema.types.kind(of: type),
              let capture = parameter.capture
        else {
            return render(type)
        }
        if capture.lower != sema.types.nothingType {
            return "CapturedType(in \(render(capture.lower)))"
        }
        let declaredBounds = sema.types.declaredUpperBounds(for: parameter.symbol)
        let declaredBound = declaredBounds.isEmpty
            ? sema.types.nullableAnyType
            : declaredBounds.count == 1 ? declaredBounds[0] : sema.types.make(.intersection(declaredBounds))
        if capture.upper == declaredBound || capture.upper == sema.types.anyType {
            return "CapturedType(*)"
        }
        return "CapturedType(out \(render(capture.upper)))"
    }
}

private struct TypeQualifierPathNode {
    enum Kind: UInt64 {
        case name = 0
        case member = 1
        case call = 2
    }

    let word: UInt64
    let name: InternedString?
    let typeArgs: [TypeRefID]

    init(
        _ kind: Kind,
        name: InternedString? = nil,
        typeArgs: [TypeRefID] = [],
        hasValueArguments: Bool = false,
        marked: Bool = false
    ) {
        self.word = kind.rawValue
            | (typeArgs.isEmpty ? 0 : 4)
            | (hasValueArguments ? 8 : 0)
            | (marked ? 16 : 0)
        self.name = name
        self.typeArgs = typeArgs
    }
}

extension CallTypeChecker {
    func inferTypeQualifierCallExpr(
        _ id: ExprID,
        calleeID: ExprID,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let ast = ctx.ast
        let sema = ctx.sema

        guard let path = planTypeQualifierPath(from: calleeID, arena: ast.arena) else { return nil }
        let typeRefID = ast.arena.appendTypeRef(path.typeRef)
        let resolved = driver.helpers.resolveTypeRef(
            typeRefID,
            ast: ast,
            sema: sema,
            interner: ctx.interner,
            scope: ctx.scope,
            diagnostics: nil,
            inferenceContext: ctx,
            usageRange: range
        )
        guard let nominal = driver.helpers.nominalSymbol(of: resolved, types: sema.types) else {
            return nil
        }
        sema.bindings.bindIdentifier(id, symbol: nominal)
        sema.bindings.bindIdentifier(path.root, symbol: nominal)
        sema.bindings.bindExprType(path.root, type: resolved)
        sema.bindings.bindExprType(id, type: resolved)
        return resolved
    }

    private func planTypeQualifierPath(from calleeID: ExprID, arena: ASTArena) -> (typeRef: TypeRef, root: ExprID)? {
        var nodes: [TypeQualifierPathNode] = []
        var exprID = calleeID
        collect: while let expr = arena.expr(exprID) {
            switch expr {
            case let .nameRef(name, _):
                nodes.append(TypeQualifierPathNode(.name, name: name))
                break collect
            case let .memberCall(owner, name, typeArgs, args, _):
                nodes.append(TypeQualifierPathNode(
                    .member, name: name, typeArgs: typeArgs, hasValueArguments: !args.isEmpty,
                    marked: arena.isExplicitCall(exprID)
                ))
                exprID = owner
            case let .call(callee, typeArgs, args, _):
                nodes.append(TypeQualifierPathNode(
                    .call, typeArgs: typeArgs, hasValueArguments: !args.isEmpty,
                    marked: arena.isTypeQualifierCall(exprID)
                ))
                exprID = callee
            default:
                break collect
            }
        }
        nodes.reverse()

        let plan = requireLeanResult(LeanParser.runScan(
            TypeQualifierCallPathInput(steps: nodes.map(\.word))
        ))
        guard plan.accepted else { return nil }

        let boundaries = plan.segmentStarts.map { Int($0) } + [nodes.count]
        let segments = zip(boundaries, boundaries.dropFirst()).map { start, end in
            let name = requireLeanResult(nodes[start].name)
            let args = nodes[start ..< end].flatMap(\.typeArgs).map(TypeArgRef.invariant)
            return NamedTypeSegment(name: name, args: args)
        }
        let typeRef: TypeRef = if plan.isQualified {
            .qualifiedNamed(segments: segments, nullable: false)
        } else {
            .named(path: segments.map(\.name), args: requireLeanResult(segments.last).args, nullable: false)
        }
        return (typeRef, exprID)
    }
}

extension CallTypeChecker {
    func isUnsignedRandomExtensionVisible(
        _ symbol: SemanticSymbol,
        named calleeName: InternedString,
        ctx: TypeInferenceContext
    ) -> Bool {
        let interner = ctx.interner
        guard symbol.fqName.count == 3,
              symbol.fqName[0] == interner.intern("kotlin"),
              symbol.fqName[1] == interner.intern("random"),
              symbol.name == interner.intern("nextUInt") || symbol.name == interner.intern("nextULong")
        else { return true }
        guard let file = ctx.currentASTFile else { return false }

        let filePackage = file.packageFQName
        let (filePackageFirst, filePackageSecond) = filePackage.count == 2
            ? (encodeName(filePackage[0]), encodeName(filePackage[1]))
            : (0, 0)
        var imports: [UInt64] = []
        for declaration in file.imports where (2 ... 3).contains(declaration.path.count) {
            imports.append(encodeName(declaration.path[0]))
            imports.append(encodeName(declaration.path[1]))
            imports.append(declaration.path.count == 3 ? encodeName(declaration.path[2]) : 0)
            imports.append(declaration.alias.map(encodeName) ?? 0)
            imports.append(declaration.isWildcard ? 1 : 0)
        }
        return requireLeanResult(LeanParser.runScan(UnsignedRandomExtensionVisibilityInput(
            imports: imports,
            filePackageFirst: filePackageFirst,
            filePackageSecond: filePackageSecond,
            packageFirst: encodeName(symbol.fqName[0]),
            packageSecond: encodeName(symbol.fqName[1]),
            pathMember: encodeName(symbol.fqName[2]),
            declarationName: encodeName(symbol.name),
            calleeName: encodeName(calleeName)
        ))).visible
    }

    private func encodeName(_ name: InternedString) -> UInt64 {
        UInt64(UInt32(bitPattern: name.rawValue)) + 1
    }
}

// swiftlint:disable file_length

// swiftlint:disable type_body_length
final class CallTypeChecker {
    unowned let driver: TypeCheckDriver

    init(driver: TypeCheckDriver) {
        self.driver = driver
    }

}

// swiftlint:enable type_body_length
