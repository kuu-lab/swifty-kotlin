extension CallTypeChecker {
    func planDefaultAndCoerceInCandidates(
        _ candidates: [SymbolID],
        request: MemberCallInferenceRequest,
        lookupReceiverType: TypeID
    ) -> [SymbolID] {
        let adjustment: UInt64
        if request.calleeName == request.knownNames.withDefault {
            adjustment = 0
        } else if request.calleeName == request.knownNames.coerceIn {
            // JVM has an ordinary implementation of the nominal range
            // overload. Only the Native-family scalar range bridge needs to
            // adjust candidates based on the expression representation.
            guard driver.compilationContext?.options.emit.isJVM != true else { return candidates }
            adjustment = 1
        } else {
            return candidates
        }

        let floatingRangeArguments = adjustment == 1
            ? request.args.map { request.sema.bindings.isFloatingPointRangeExpr($0.expr) }
            : []
        let genericRangeCandidates = adjustment == 1 && floatingRangeArguments.contains(true)
            ? request.sema.symbols.lookupByShortName(request.calleeName)
            : []

        var catalog = candidates
        // Retain duplicate original rows, and encode every reference to the
        // first occurrence just as firstIndex(of:) did.
        var firstCatalogIndices: [SymbolID: Int] = [:]
        for (index, candidate) in candidates.enumerated() where firstCatalogIndices[candidate] == nil {
            firstCatalogIndices[candidate] = index
        }
        for candidate in genericRangeCandidates where firstCatalogIndices[candidate] == nil {
            firstCatalogIndices[candidate] = catalog.count
            catalog.append(candidate)
        }

        var words: [UInt64] = [
            adjustment,
            adjustment == 0 && ReceiverClassifier(
                sema: request.sema,
                interner: request.interner
            ).isMutableMapType(lookupReceiverType) ? 1 : 0,
            UInt64(floatingRangeArguments.count),
            UInt64(candidates.count),
            UInt64(genericRangeCandidates.count),
            UInt64(catalog.count),
        ]
        words.append(contentsOf: floatingRangeArguments.map { $0 ? 1 : 0 })
        words.append(contentsOf: candidates.map { UInt64(firstCatalogIndices[$0]!) })
        words.append(contentsOf: genericRangeCandidates.map { UInt64(firstCatalogIndices[$0]!) })

        for candidate in catalog {
            let symbols = request.sema.symbols
            let symbol = symbols.symbol(candidate)
            let signature = symbols.functionSignature(for: candidate)
            let hasMutableMapReceiver: Bool
            if let receiver = signature?.receiverType,
               let receiverSymbol = driver.helpers.nominalSymbol(of: receiver, types: request.sema.types),
               let receiverDeclaration = symbols.symbol(receiverSymbol)
            {
                hasMutableMapReceiver = receiverDeclaration.fqName
                    == request.knownNames.kotlinCollectionsMutableMapFQName
            } else {
                hasMutableMapReceiver = false
            }
            let hasFloatingRangeParameter: Bool
            if let signature,
               signature.typeParameterSymbols.count == 1,
               signature.parameterTypes.count == 1,
               let (_, parameterSymbol) = resolveClassTypeSymbol(
                   signature.parameterTypes[0],
                   sema: request.sema
               )
            {
                hasFloatingRangeParameter = parameterSymbol.name == request.knownNames.closedFloatingPointRange
            } else {
                hasFloatingRangeParameter = false
            }
            words.append(symbol?.kind == .function ? 1 : 0)
            words.append(symbols.isSourceBackedSymbol(candidate) ? 1 : 0)
            words.append(hasMutableMapReceiver ? 1 : 0)
            words.append(hasFloatingRangeParameter ? 1 : 0)
        }

        guard let result = LeanParser.regularMemberCandidatePlan(words: words) else {
            preconditionFailure("Lean regular member candidate planning did not return a valid result")
        }
        return result.map { index in
            guard let index = Int(exactly: index), catalog.indices.contains(index) else {
                preconditionFailure("Lean regular member candidate planning returned an invalid index")
            }
            return catalog[index]
        }
    }
}
