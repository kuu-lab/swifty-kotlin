extension ExprTypeChecker {
    func validateExpressionAnnotationVisibility(_ id: ExprID, ctx: TypeInferenceContext) {
        let annotations = ctx.ast.arena.expressionAnnotations(for: id)
        guard !annotations.isEmpty, let file = ctx.ast.file(for: ctx.currentFileID) else { return }
        let enclosingName = ctx.currentDeclSymbol.flatMap { ctx.sema.symbols.symbol($0)?.fqName } ?? []
        var lexicalOwners: [SymbolID] = []
        var scope: Scope? = ctx.scope
        while let current = scope as? BaseScope {
            if let memberScope = current as? ClassMemberScope { lexicalOwners.append(memberScope.owner) }
            scope = current.parent
        }
        let lexicalNames = lexicalOwners.compactMap { ctx.sema.symbols.symbol($0)?.fqName }
        for annotation in annotations {
            guard let symbolID = resolveAnnotationSymbol(
                named: annotation.name, in: file, symbols: ctx.sema.symbols,
                interner: ctx.interner, types: ctx.sema.types,
                enclosingSymbol: ctx.enclosingClassSymbol, enclosingFQName: enclosingName,
                lexicalEnclosingFQNames: lexicalNames
            ), let symbol = ctx.sema.symbols.symbol(symbolID),
                  !ctx.visibilityChecker.isAccessible(
                      symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                  ), !lexicalOwners.contains(where: {
                      ctx.visibilityChecker.isAccessible(symbol, fromFile: ctx.currentFileID, enclosingClass: $0)
                  }) else { continue }
            driver.helpers.emitVisibilityError(
                for: symbol, name: annotation.name, range: ctx.ast.arena.exprRange(id),
                diagnostics: ctx.sema.diagnostics
            )
        }
    }
}

extension ExprTypeChecker {
    func inferExplicitArrayClassRef(
        _ id: ExprID,
        receiverTypeRef: TypeRefID,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> TypeID {
        let sema = ctx.sema
        let target = driver.helpers.resolveTypeRef(
            receiverTypeRef, ast: ctx.ast, sema: sema, interner: ctx.interner,
            scope: ctx.scope, diagnostics: ctx.sema.diagnostics,
            inferenceContext: ctx, usageRange: range
        )
        if target == sema.types.errorType {
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }
        guard LeanParser.isArrayClassLiteral(arrayClassLiteralWords(target, ctx: ctx)) else {
            ctx.sema.diagnostics.error(
                "KSWIFTK-SEMA-0022",
                "Only concrete Array types may have type arguments on the left-hand side of '::class'.",
                range: range
            )
            return driver.helpers.bindAndReturnErrorType(id, sema: sema)
        }
        sema.bindings.bindClassRefTargetType(id, type: target)
        let result = sema.types.makeKClassType(argument: target)
        sema.bindings.bindExprType(id, type: result)
        return result
    }

    private enum ClassLiteralWord: UInt64 {
        case array = 0
        case otherClass = 1
        case typeParameter = 2
        case builtin = 3
        case star = 4
        case unsupported = 5
    }

    private func arrayClassLiteralWords(_ target: TypeID, ctx: TypeInferenceContext) -> [UInt64] {
        let sema = ctx.sema
        let arraySymbol: SymbolID?
        if case let .classType(owner) = sema.types.kind(of: target),
           sema.symbols.symbol(owner.classSymbol)?.fqName == [ctx.interner.intern("kotlin"), ctx.interner.intern("Array")]
        {
            arraySymbol = owner.classSymbol
        } else {
            arraySymbol = nil
        }

        var words: [UInt64] = [sema.types.nullability(of: target) == .nonNull ? 1 : 0]
        var current = target
        while true {
            switch sema.types.kind(of: current) {
            case let .classType(owner):
                let kind: ClassLiteralWord = owner.classSymbol == arraySymbol ? .array : .otherClass
                words.append(kind.rawValue)
                words.append(UInt64(owner.args.count))
                guard kind == .array, let argument = owner.args.first else { return words }
                switch argument {
                case .star:
                    words.append(ClassLiteralWord.star.rawValue)
                    return words
                case let .invariant(inner), let .out(inner), let .in(inner):
                    current = inner
                }
            case let .typeParam(parameter):
                let reified = sema.symbols.symbol(parameter.symbol)?.flags.contains(.reifiedTypeParameter) == true
                words.append(ClassLiteralWord.typeParameter.rawValue)
                words.append(reified ? 1 : 0)
                return words
            case .primitive, .stringStruct, .any, .unit:
                words.append(ClassLiteralWord.builtin.rawValue)
                return words
            default:
                words.append(ClassLiteralWord.unsupported.rawValue)
                return words
            }
        }
    }
}

extension ExprTypeChecker {
    func inferBuilderBoundCallableReferenceReceiverType(
        signature: FunctionSignature,
        targetSymbol: SymbolID,
        boundReceiverType: TypeID,
        expectedFunctionType: TypeID,
        range: SourceRange,
        availableContextReceiverTypes: [TypeID],
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        guard let session = ctx.builderInference,
              !session.isFinalized
        else {
            return nil
        }

        let inferredType = driver.helpers.callableFunctionType(
            for: signature,
            bindReceiver: true,
            boundReceiver: (targetSymbol, boundReceiverType),
            targetSymbol: targetSymbol,
            interner: ctx.interner,
            sema: sema
        )
        let contextualType = driver.helpers.unitCoercedCallableReferenceType(
            inferredType,
            expectedFunctionType: expectedFunctionType,
            sema: sema
        ) ?? inferredType
        let constraintExpectedType = driver.helpers.suspendConvertedCallableReferenceExpectedType(
            contextualType,
            expectedFunctionType: expectedFunctionType,
            sema: sema
        ) ?? expectedFunctionType
        let constraints = ctx.resolver.decomposeSubtypeConstraint(
            subtype: contextualType,
            supertype: constraintExpectedType,
            typeVarBySymbol: session.typeVarBySymbol,
            typeSystem: sema.types,
            blameRange: range
        )
        let sessionVariables = Set(session.typeVarBySymbol.values)
        let introducedVariables = Set(ctx.resolver.usedTypeVariables(from: constraints))
        guard !constraints.isEmpty,
              !sessionVariables.isDisjoint(with: introducedVariables)
        else {
            return nil
        }

        let proposedConstraints = session.constraints + constraints
        let solution = ConstraintSolver().solve(
            vars: ctx.resolver.usedTypeVariables(from: proposedConstraints),
            constraints: proposedConstraints,
            typeSystem: sema.types
        )
        guard solution.isSuccess else {
            return nil
        }

        let resolvedReceiverType = sema.types.substituteTypeParameters(
            in: boundReceiverType,
            substitution: solution.substitution,
            typeVarBySymbol: session.typeVarBySymbol
        )
        guard driver.helpers.contextualCallableReferenceBinding(
            for: signature,
            targetSymbol: targetSymbol,
            bindReceiver: true,
            boundReceiver: (targetSymbol, resolvedReceiverType),
            expectedFunctionType: expectedFunctionType,
            interner: ctx.interner,
            availableContextReceiverTypes: availableContextReceiverTypes,
            sema: sema
        ) != nil else {
            return nil
        }

        session.constraints.append(contentsOf: constraints)
        return resolvedReceiverType
    }
}

extension ExprTypeChecker {
    func inferFunInterfaceConstructorCallableReference(
        _ expression: ExprID,
        interfaceSymbol: SymbolID,
        expectedType: TypeID?,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        guard let interface = ctx.cachedSymbol(interfaceSymbol),
              interface.kind == .interface,
              interface.flags.contains(.funInterface)
        else {
            return nil
        }

        let expectedFunctionTypeID: TypeID? = {
            guard let expectedType else { return nil }
            if case .functionType = sema.types.kind(of: expectedType) {
                return expectedType
            }
            guard let functionType = sema.types.nominalFunctionType(for: expectedType) else {
                return nil
            }
            return sema.types.make(.functionType(functionType))
        }()
        if expectedType != nil, expectedFunctionTypeID == nil {
            return nil
        }

        let expectedFunction = expectedFunctionTypeID.flatMap { typeID -> FunctionType? in
            guard case let .functionType(functionType) = sema.types.kind(of: typeID) else { return nil }
            return functionType
        }
        let expectedInterface = expectedFunction.flatMap { function in
            resolveClassType(function.returnType, sema: sema)
        }.flatMap { classType in
            classType.classSymbol == interfaceSymbol ? classType : nil
        }
        let typeParameters = sema.types.nominalTypeParameterSymbols(for: interfaceSymbol)
        let interfaceArgs: [TypeArg]
        if let expectedInterface {
            interfaceArgs = expectedInterface.args
        } else if typeParameters.isEmpty {
            interfaceArgs = []
        } else {
            return nil
        }
        guard interfaceArgs.count == typeParameters.count else {
            return nil
        }

        let interfaceType = sema.types.make(.classType(ClassType(
            classSymbol: interfaceSymbol,
            args: interfaceArgs,
            nullability: .nonNull
        )))
        guard let samFunctionType = driver.helpers.samCallableReferenceFunctionType(
            for: interfaceType,
            sema: sema
        ) else {
            return nil
        }
        let samFunctionTypeID = sema.types.make(.functionType(samFunctionType))
        let referenceType = sema.types.make(.functionType(FunctionType(
            params: [samFunctionTypeID],
            returnType: interfaceType,
            isCallableReference: true
        )))
        if let expectedFunctionTypeID,
           !sema.types.isSubtype(referenceType, expectedFunctionTypeID)
        {
            sema.diagnostics.error(
                "KSWIFTK-TYPE-0001",
                "Type constraint could not be satisfied.",
                range: range
            )
            sema.bindings.bindExprType(expression, type: sema.types.errorType)
            return sema.types.errorType
        }

        sema.bindings.bindIdentifier(expression, symbol: interfaceSymbol)
        sema.bindings.bindCallableRefKind(expression, kind: .functionRef)
        sema.bindings.bindSamInterfaceType(expression, type: interfaceType)
        sema.bindings.bindSamUnderlyingFunctionType(expression, type: samFunctionTypeID)
        sema.bindings.bindExprType(expression, type: referenceType)
        return referenceType
    }
}

extension ExprTypeChecker {
    func collectLocalOperatorExtensionCandidates(
        names: [InternedString],
        receiverType: TypeID,
        call: CallExpr? = nil,
        locals: LocalBindings,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        let sema = ctx.sema
        var signatures: [Int: FunctionSignature] = [:]
        var declaredReceivers: [Int: TypeID] = [:]

        func factValue(
            for candidateIndex: Int,
            fact: LeanParser.LocalOperatorExtensionFact
        ) -> Bool {
            let local = locals[names[candidateIndex]]
            let symbolID = local?.symbol
            let symbol = symbolID.flatMap { ctx.cachedSymbol($0) }
            switch fact {
            case .hasLocalBinding:
                return local != nil
            case .hasSymbol:
                return symbol != nil
            case .isFunction:
                return symbol?.kind == .function
            case .isLocalFunction:
                return symbol?.flags.contains(.localFunction) == true
            case .isOperatorFunction:
                return symbol?.flags.contains(.operatorFunction) == true
            case .hasSignature:
                guard let symbolID,
                      let signature = sema.symbols.functionSignature(for: symbolID)
                else { return false }
                signatures[candidateIndex] = signature
                return true
            case .hasDeclaredReceiver:
                if signatures[candidateIndex] == nil,
                   let symbolID,
                   let signature = sema.symbols.functionSignature(for: symbolID)
                {
                    signatures[candidateIndex] = signature
                }
                guard let receiver = signatures[candidateIndex]?.receiverType else { return false }
                declaredReceivers[candidateIndex] = receiver
                return true
            case .declaresExtensionReceiver:
                guard let symbolID else { return false }
                return driver.helpers.declaresExtensionReceiver(symbolID, sema: sema, interner: ctx.interner)
            case .isHidden:
                guard let symbolID else { return false }
                return isHiddenByDeprecationOrVersionAnnotation(symbolID, symbols: sema.symbols)
            case .isAccessible:
                guard let symbol else { return false }
                return ctx.visibilityChecker.isAccessible(
                    symbol, fromFile: ctx.currentFileID, enclosingClass: ctx.enclosingClassSymbol
                )
            case .isReplacedExpect:
                guard let symbolID else { return false }
                return symbol?.flags.contains(.expectDeclaration) == true
                    && sema.symbols.actualSymbol(for: symbolID) != nil
            case .receiverMatches:
                if declaredReceivers[candidateIndex] == nil,
                   let receiver = signatures[candidateIndex]?.receiverType
                {
                    declaredReceivers[candidateIndex] = receiver
                }
                guard let declaredReceiver = declaredReceivers[candidateIndex] else { return false }
                return driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                    callSiteReceiver: sema.types.makeNonNullable(receiverType),
                    declaredReceiver: declaredReceiver,
                    sema: sema
                )
            case .isViable:
                guard let call, let symbolID else { return false }
                return !ctx.resolver.probeCall(
                    candidates: [symbolID], call: call, expectedType: nil,
                    implicitReceiverType: receiverType, ctx: sema
                ).viableCandidates.isEmpty
            }
        }

        let selectedPositions = requireLeanResult(LeanParser.localOperatorExtensionSelection(
            candidateCount: names.count,
            receiverIsError: receiverType == sema.types.errorType,
            hasCall: call != nil,
            query: { factValue(for: $0, fact: $1) }
        ))
        return selectedPositions.compactMap { locals[names[$0]]?.symbol }
    }
}

extension TypeCheckHelpers {
    func lexicalTypeParameterSymbols(in ctx: TypeInferenceContext) -> Set<SymbolID> {
        (ctx.scope as? BaseScope)?.lexicalTypeParameterSymbols() ?? []
    }

    func callableReferenceExpectedTypeHasInferenceParameters(
        _ type: TypeID,
        inferenceParameters: Set<SymbolID>,
        sema: SemaModule
    ) -> Bool {
        guard !inferenceParameters.isEmpty else { return false }
        func contains(_ candidate: TypeID) -> Bool {
            callableReferenceExpectedTypeHasInferenceParameters(
                candidate, inferenceParameters: inferenceParameters, sema: sema
            )
        }
        switch sema.types.kind(of: sema.types.makeNonNullable(type)) {
        case let .typeParam(typeParam):
            return typeParam.capture == nil && inferenceParameters.contains(typeParam.symbol)
        case let .classType(classType):
            return sema.types.allTypeArguments(for: classType).contains { argument in
                switch argument {
                case let .invariant(inner), let .out(inner), let .in(inner):
                    return contains(inner)
                case .star:
                    return false
                }
            }
        case let .functionType(functionType):
            return functionType.contextReceivers.contains(where: contains)
                || (functionType.receiver.map(contains) ?? false)
                || functionType.params.contains(where: contains)
                || contains(functionType.returnType)
        case let .kClassType(kClassType):
            return contains(kClassType.argument)
        case let .intersection(members):
            return members.contains(where: contains)
        default:
            return false
        }
    }

    func postponedCallableReferenceReturnTypeParameter(
        _ type: TypeID?, inferenceParameters: Set<SymbolID>, sema: SemaModule
    ) -> SymbolID? {
        guard let type, case let .functionType(function) = sema.types.kind(of: type),
              case let .typeParam(parameter) = sema.types.kind(of: function.returnType),
              inferenceParameters.contains(parameter.symbol) else { return nil }
        let inputs = function.contextReceivers + (function.receiver.map { [$0] } ?? []) + function.params
        guard !inputs.contains(where: { input in
            inferenceParameters.contains { sema.types.typeContainsTypeParam(input, symbol: $0) }
        }) else { return nil }
        return parameter.symbol
    }
}

extension CallTypeChecker {
    func maybeRecordPowerAssertCall(
        callExprID: ExprID,
        chosenCallee: SymbolID,
        sema: SemaModule
    ) {
        guard !sema.powerAssertFunctions.isEmpty,
              let calleeSym = sema.symbols.symbol(chosenCallee)
        else { return }

        let interner = driver.interner
        let fqName = calleeSym.fqName.map(interner.resolve).joined(separator: ".")
        guard sema.powerAssertFunctions.contains(fqName) else { return }

        guard let expr = driver.ast.arena.expr(callExprID) else { return }
        let args: [CallArgument]
        let callRange: SourceRange
        switch expr {
        case let .call(_, _, callArgs, range):
            args = callArgs
            callRange = range
        case let .memberCall(_, _, _, callArgs, range):
            args = callArgs
            callRange = range
        default:
            return
        }

        guard args.count == 1 else { return }

        if let origin = driver.sourceManager?.origin(of: callRange.start.file), origin != .user {
            return
        }

        guard let messageOverload = findPowerAssertMessageOverload(
            for: chosenCallee,
            fqNameParts: calleeSym.fqName,
            sema: sema
        ) else { return }

        let callText: String
        let baseOffset: Int
        if let sourceManager = driver.sourceManager {
            let sliced = String(sourceManager.slice(callRange))
            callText = sliced.components(separatedBy: .newlines).first ?? sliced
            baseOffset = callRange.start.offset
        } else {
            callText = interner.resolve(calleeSym.name) + "(...)"
            baseOffset = callRange.start.offset
        }

        let captures = LeanPowerAssertCapturePlanner.authoritativeCaptures(
            rootExprID: args[0].expr,
            baseOffset: baseOffset,
            callText: callText,
            expression: { driver.ast.arena.expr($0) },
            range: { driver.ast.arena.exprRange($0) }
        ).map { PowerAssertCaptureExpr(exprID: $0.exprID, columnOffset: $0.columnOffset) }

        sema.powerAssertCalls[callExprID] = PowerAssertCallInfo(
            messageOverloadCallee: messageOverload,
            callLineText: callText,
            captureExprs: captures
        )
    }

    private func findPowerAssertMessageOverload(
        for originalCallee: SymbolID,
        fqNameParts: [InternedString],
        sema: SemaModule
    ) -> SymbolID? {
        guard let origSig = sema.symbols.functionSignature(for: originalCallee) else {
            return nil
        }
        let candidates = sema.symbols.lookupAll(fqName: fqNameParts).filter { $0 != originalCallee }
        for candidate in candidates {
            guard let sig = sema.symbols.functionSignature(for: candidate),
                  sig.parameterTypes.count == origSig.parameterTypes.count + 1,
                  sig.parameterTypes.first == origSig.parameterTypes.first,
                  let lastParamType = sig.parameterTypes.last,
                  case let .functionType(fnType) = sema.types.kind(of: lastParamType),
                  fnType.params.isEmpty
            else { continue }
            return candidate
        }
        return nil
    }

}

enum LeanAnonymousExposurePlanner {
    enum Resolution {
        case keepPrivate
        case descend
        case keepNominal(Nullability)
        case exposeSupertype(SymbolID, Nullability)
        case exposeAny(Nullability)
        case rejectMultipleSupertypes
    }

    static func resolve(
        ownerIsPrivate: Bool,
        isRoot: Bool,
        classType: ClassType?,
        ctx: TypeInferenceContext
    ) -> Resolution {
        let symbols = ctx.sema.symbols
        var symbolIsClass = false
        var symbolIsSynthetic = false
        var symbolIsObjectLiteral = false
        var supertypeSymbols: [SymbolID] = []
        var supertypeWords: [UInt64] = []
        var inputNullability: Nullability = .nonNull

        if let classType {
            inputNullability = classType.nullability
            let info = symbols.symbol(classType.classSymbol)
            symbolIsClass = info?.kind == .class
            symbolIsSynthetic = info?.flags.contains(.synthetic) == true
            symbolIsObjectLiteral = symbols.isObjectLiteralSynthetic(classType.classSymbol)

            let privateRoot = ownerIsPrivate && isRoot
            let mayNeedSupertypes = symbolIsClass && symbolIsSynthetic && symbolIsObjectLiteral
            if !privateRoot, mayNeedSupertypes {
                let knownNames = KnownCompilerNames(interner: ctx.interner)
                supertypeSymbols = symbols.directSupertypes(for: classType.classSymbol)
                supertypeWords = supertypeSymbols.map { supertype in
                    symbols.symbol(supertype)?.fqName == knownNames.kotlinAnyFQName ? 1 : 0
                }
            }
        }

        let result = requireLeanResult(LeanParser.runScan(AnonymousExposureInput(
            supertypes: supertypeWords,
            ownerIsPrivate: ownerIsPrivate,
            isRoot: isRoot,
            nodeIsClass: classType != nil,
            symbolIsClass: symbolIsClass,
            symbolIsSynthetic: symbolIsSynthetic,
            symbolIsObjectLiteralSynthetic: symbolIsObjectLiteral,
            nullability: nullabilityWord(inputNullability)
        )))
        let nullability = requireLeanResult(nullability(from: result.nullability))
        switch result.action {
        case 0:
            return .keepPrivate
        case 1:
            return .descend
        case 2:
            return .keepNominal(nullability)
        case 3:
            guard result.selectedIndex < UInt64(supertypeSymbols.count) else {
                preconditionFailure("Lean anonymous exposure selected an invalid supertype index.")
            }
            return .exposeSupertype(supertypeSymbols[Int(result.selectedIndex)], nullability)
        case 4:
            return .exposeAny(nullability)
        case 5:
            return .rejectMultipleSupertypes
        default:
            preconditionFailure("Lean anonymous exposure returned an unknown action.")
        }
    }

    private static func nullabilityWord(_ nullability: Nullability) -> UInt8 {
        switch nullability {
        case .nonNull: 0
        case .nullable: 1
        case .platformType: 2
        }
    }

    private static func nullability(from word: UInt8) -> Nullability? {
        switch word {
        case 0: .nonNull
        case 1: .nullable
        case 2: .platformType
        default: nil
        }
    }
}
