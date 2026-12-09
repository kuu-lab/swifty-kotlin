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
