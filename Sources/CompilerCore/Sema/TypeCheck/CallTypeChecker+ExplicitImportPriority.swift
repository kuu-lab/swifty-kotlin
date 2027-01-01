extension CallTypeChecker {
    func isTopLevelNonExtensionFunction(_ candidate: SymbolID, ctx: TypeInferenceContext) -> Bool {
        guard let symbol = ctx.sema.symbols.symbol(candidate),
              symbol.kind == .function,
              !symbol.flags.contains(.localFunction),
              let signature = ctx.sema.symbols.functionSignature(for: candidate)
        else {
            return false
        }
        if let parent = ctx.sema.symbols.parentSymbol(for: candidate),
           ctx.sema.symbols.symbol(parent)?.kind != .package
        {
            return false
        }
        return signature.receiverType == nil
    }

    func preferApplicableExplicitTopLevelImportTier(
        candidates: [SymbolID],
        args: [CallArgument],
        argTypes: [TypeID],
        range: SourceRange,
        calleeName: InternedString?,
        explicitTypeArgs: [TypeID],
        expectedType: TypeID?,
        implicitReceiverType: TypeID?,
        candidateArgumentTypes: [SymbolID: [Int: TypeID]],
        hasApplicableImplicitMembers: Bool,
        ctx: TypeInferenceContext
    ) -> [SymbolID] {
        guard let file = ctx.currentASTFile else { return candidates }

        func internedWord(_ value: InternedString) -> UInt64? {
            guard value.rawValue >= 0 else { return nil }
            return UInt64(value.rawValue)
        }

        func internedPath(_ path: [InternedString]) -> [UInt64]? {
            var words: [UInt64] = []
            words.reserveCapacity(path.count)
            for component in path {
                guard let word = internedWord(component) else { return nil }
                words.append(word)
            }
            return words
        }

        guard let packagePath = internedPath(file.packageFQName) else { return candidates }
        let calleeWord: UInt64?
        if let calleeName {
            guard let converted = internedWord(calleeName) else { return candidates }
            calleeWord = converted
        } else {
            calleeWord = nil
        }

        var importFacts: [LeanExplicitImportTierImportFact] = []
        importFacts.reserveCapacity(file.imports.count)
        for importDecl in file.imports {
            guard let path = internedPath(importDecl.path) else { return candidates }
            let aliasWord: UInt64?
            if let alias = importDecl.alias {
                guard let converted = internedWord(alias) else { return candidates }
                aliasWord = converted
            } else {
                aliasWord = nil
            }
            importFacts.append(LeanExplicitImportTierImportFact(
                path: path,
                aliasName: aliasWord,
                isWildcard: importDecl.isWildcard
            ))
        }

        var candidateFacts: [LeanExplicitImportTierCandidateFact] = []
        candidateFacts.reserveCapacity(candidates.count)
        for candidate in candidates {
            let isTopLevel = isTopLevelNonExtensionFunction(candidate, ctx: ctx)
            let fqName = ctx.sema.symbols.symbol(candidate)?.fqName ?? []
            guard let fqNameWords = internedPath(fqName) else { return candidates }
            candidateFacts.append(LeanExplicitImportTierCandidateFact(
                fqName: fqNameWords,
                isTopLevelNonExtensionFunction: isTopLevel,
                functionalLiteralFit: false,
                probeViable: false
            ))
        }

        let hasFunctionalLiteralArgs = args.contains {
            ctx.ast.arena.expr($0.expr)?.isLambdaOrCallableRef == true
        }
        let facts = LeanExplicitImportTierFacts(
            packagePath: packagePath,
            calleeName: calleeWord,
            hasApplicableImplicitMembers: hasApplicableImplicitMembers,
            hasFunctionalLiteralArgs: hasFunctionalLiteralArgs,
            imports: importFacts,
            candidates: candidateFacts
        )

        func selectedCandidates(
            _ selection: LeanExplicitImportTierSelection
        ) -> [SymbolID]? {
            guard case let .candidates(indices) = selection else { return nil }
            return indices.map { candidates[$0] }
        }

        let structuralSelection = requireLeanResult(LeanParser.explicitImportTierSelection(
            facts: facts,
            phase: .structural
        ))
        guard case let .candidates(importedIndices) = structuralSelection else {
            return candidates
        }

        var applicabilityFacts = facts
        let probedIndices: [Int]
        if hasFunctionalLiteralArgs {
            for index in importedIndices {
                applicabilityFacts.candidates[index].functionalLiteralFit =
                    functionalLiteralArgumentsFitParameters(
                        candidates[index], args: args, callRange: range, ctx: ctx
                    )
            }
            let applicabilitySelection = requireLeanResult(LeanParser.explicitImportTierSelection(
                facts: applicabilityFacts,
                phase: .applicability
            ))
            guard case let .candidates(indices) = applicabilitySelection else {
                return candidates
            }
            probedIndices = indices
        } else {
            // Lean's successful structural selection is nonempty. Without a
            // functional literal, applicabilityCandidates returns that same
            // tier unchanged; keep the authoritative structural indices.
            probedIndices = importedIndices
        }
        let probedImportedCandidates = probedIndices.map { candidates[$0] }
        guard let calleeName else { return candidates }

        let callArgs = zip(args, argTypes).map { argument, type in
            let literal = integerLiteralValues(argument.expr, ast: ctx.ast)
            return CallArg.source(
                argument,
                type: type,
                callRange: range,
                ast: ctx.ast,
                signedIntegerLiteral: literal.signed,
                unsignedIntegerLiteral: literal.unsigned
            )
        }
        let call = CallExpr(
            range: range,
            calleeName: calleeName,
            args: callArgs,
            explicitTypeArgs: explicitTypeArgs,
            dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type)
        )
        let probe = ctx.resolver.probeCall(
            candidates: probedImportedCandidates,
            call: call,
            expectedType: overloadResolutionExpectedType(from: expectedType, sema: ctx.sema),
            implicitReceiverType: implicitReceiverType,
            candidateArgumentTypes: candidateArgumentTypes,
            ctx: ctx.sema
        )

        let viableSymbols = Set(probe.viableCandidates.map(\.symbol))
        var finalFacts = applicabilityFacts
        for index in probedIndices {
            finalFacts.candidates[index].probeViable = viableSymbols.contains(candidates[index])
        }
        let finalSelection = requireLeanResult(LeanParser.explicitImportTierSelection(
            facts: finalFacts,
            phase: .finalSelection
        ))
        return selectedCandidates(finalSelection) ?? candidates
    }

    private func functionalLiteralArgumentsFitParameters(
        _ candidate: SymbolID,
        args: [CallArgument],
        callRange: SourceRange,
        ctx: TypeInferenceContext
    ) -> Bool {
        let sema = ctx.sema
        guard let signature = sema.symbols.functionSignature(for: candidate),
              let mapping = parameterMappingForCallArguments(
                  args, in: signature, callRange: callRange, ctx: ctx
              )
        else {
            return false
        }
        for (index, argument) in args.enumerated() {
            guard ctx.ast.arena.expr(argument.expr)?.isLambdaOrCallableRef == true,
                  let parameterIndex = mapping[index]
            else {
                continue
            }
            let parameterType = signature.parameterTypes[parameterIndex]
            switch sema.types.kind(of: parameterType) {
            case .functionType, .typeParam:
                continue
            default:
                if driver.helpers.samFunctionType(for: parameterType, sema: sema) != nil {
                    continue
                }
                return false
            }
        }
        return true
    }
}
