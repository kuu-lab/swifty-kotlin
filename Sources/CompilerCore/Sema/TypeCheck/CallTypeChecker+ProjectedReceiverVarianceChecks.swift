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
