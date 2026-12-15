extension TypeCheckHelpers {
    func isAssignmentOverloadEligible(
        targetType: TypeID,
        targetSymbol: SymbolID?,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        let hasMarkedTypes = !sema.assignmentOverloadTypes.isEmpty
        guard hasMarkedTypes || !sema.assignmentOverloadProperties.isEmpty else { return false }

        func propertyID(_ symbol: SymbolID) -> UInt64 {
            UInt64(UInt32(bitPattern: symbol.rawValue))
        }

        let gateResult = requireLeanResult(LeanParser.runScan(AssignmentOverloadGateInput(
            markedProperties: sema.assignmentOverloadProperties.map(propertyID),
            targetProperty: targetSymbol.map(propertyID),
            hasMarkedTypes: hasMarkedTypes
        )))
        switch gateResult.gate {
        case .reject:
            return false
        case .eligible:
            return true
        case .needsGraph:
            break
        }

        let nominalRoots = allNominalSymbols(
            of: sema.types.makeNonNullable(targetType),
            types: sema.types,
            symbols: sema.symbols,
            interner: interner
        )
        let result = requireLeanResult(LeanParser.runScan(AssignmentOverloadEligibilityInput(
            graphWords: assignmentOverloadGraph(roots: nominalRoots, sema: sema)
        )))
        precondition(result.valid)
        return result.eligible
    }

    private func assignmentOverloadGraph(roots: [SymbolID], sema: SemaModule) -> [UInt64] {
        // Node 0 is the synthetic root and node 1 is the sink for registered types.
        let markedTypeNode: UInt64 = 1
        let firstNominalNode = markedTypeNode + 1
        var symbols: [SymbolID] = []
        var nodeIDs: [SymbolID: UInt64] = [:]
        func nodeID(_ symbol: SymbolID) -> UInt64 {
            if let node = nodeIDs[symbol] { return node }
            let node = UInt64(symbols.count) + firstNominalNode
            symbols.append(symbol)
            nodeIDs[symbol] = node
            return node
        }

        let rootNodes = roots.map(nodeID)
        var words: [UInt64] = [0, UInt64(rootNodes.count)]
        words.append(contentsOf: rootNodes)
        words.append(0)

        var index = 0
        while index < symbols.count {
            let symbol = symbols[index]
            if sema.assignmentOverloadTypes.contains(symbol) {
                words.append(contentsOf: [1, markedTypeNode])
            } else {
                let supertypes = sema.symbols.directSupertypes(for: symbol)
                words.append(UInt64(supertypes.count))
                words.append(contentsOf: supertypes.map(nodeID))
            }
            index += 1
        }
        words[0] = UInt64(symbols.count) + firstNominalNode
        return words
    }
}

extension ExprTypeChecker {
    func tryResolvePluginOverloadedAssignment(
        exprID: ExprID,
        targetType: TypeID,
        targetSymbol: SymbolID?,
        valueType: TypeID,
        range: SourceRange,
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        guard driver.helpers.isAssignmentOverloadEligible(
            targetType: targetType,
            targetSymbol: targetSymbol,
            sema: sema,
            interner: interner
        ) else {
            return nil
        }

        let assignName = interner.intern("assign")
        let nonNullTarget = sema.types.makeNonNullable(targetType)
        let memberCandidates = driver.helpers.collectMemberFunctionCandidates(
            named: assignName,
            receiverType: nonNullTarget,
            sema: sema,
            includeUnattachedPackageExtensions: false,
            interner: interner
        )
        let scopeExtensionCandidates = ctx.scope.lookup(assignName).filter { candidate in
            guard let sig = sema.symbols.functionSignature(for: candidate),
                  let recv = sig.receiverType
            else { return false }
            return sema.types.isSubtype(nonNullTarget, sema.types.makeNonNullable(recv))
                || sema.types.typeContainsAnyTypeParam(recv)
        }
        let allCandidates = Array(Set(memberCandidates + scopeExtensionCandidates))
        guard !allCandidates.isEmpty else {
            return nil
        }

        let call = CallExpr(
            range: range,
            calleeName: assignName,
            args: [CallArg(type: valueType)],
            dispatchReceiverTypes: ctx.implicitReceiverMemberLookupEntries().map(\.type),
            isOperatorCall: false
        )
        let resolved = ctx.resolver.resolveCall(
            candidates: allCandidates,
            call: call,
            expectedType: nil,
            implicitReceiverType: nonNullTarget,
            ctx: sema
        )
        guard let chosenCallee = resolved.chosenCallee,
              resolved.diagnostic == nil
        else {
            return nil
        }

        sema.pluginOverloadedAssignments[exprID] = PluginOverloadedAssignmentInfo(
            assignCallee: chosenCallee,
            targetType: nonNullTarget,
            targetSymbol: targetSymbol,
            callBinding: CallBinding(
                chosenCallee: chosenCallee,
                substitutedTypeArguments: resolved.substitutedTypeArguments
                    .sorted(by: { $0.key.rawValue < $1.key.rawValue })
                    .map(\.value),
                parameterMapping: resolved.parameterMapping
            )
        )
        sema.bindings.bindExprType(exprID, type: sema.types.unitType)
        return sema.types.unitType
    }
}
